defmodule Palee.Application.AssignWorkout do
  @moduledoc """
  Assigns a published workout to athletes and - ADR-125 - members.

  Assignees are classified by their active membership role in the acting
  organization. Every assignee needs online programming or personal training
  in their package (ADR-225), checked before any write. A `source_slot_id`
  makes the assignment a class variant: one member's version of a class they
  booked. Assignees programmed through online programming then go through the
  ADR-040 coaching-touchpoint saga; personal training includes its programme.

  ADR-746 (ANR, 2026-11-23): «Ξεχωριστό WOD για άτομα» may also go to a
  member who has not booked the class (`offer_booking: true`). It does not
  book them: the WOD is in their programme that day and their notice opens
  the class, where they can book it.

  ADR-785 (ANR, 2026-11-28): a class variant is part of the class, like
  scaling. It needs no online programming or personal training, meters no
  coaching touchpoint, is made only while the class is still to come or
  running, replaces the member's earlier variant of that class, and lands in
  the bell without a push.

  ADR-805 (ANR, 2026-11-28): a member's own WOD for a day (no class) needs
  no online programming either. It follows a class booking's rules
  (`AuthorizeMemberDayWod`): a class booked that day already paid for it;
  otherwise it uses one class visit of the package for that day, reserved
  with the touchpoints and consumed once the assignment is written. Online
  programming or personal training still serve a member without classes.
  Athletes are unchanged.
  """

  alias Palee.Application.{
    AuthorizeWodDelivery,
    BroadcastUserSync,
    CoveringBranches,
    TenantAssigneeRoles,
    TenantStaffRecipients,
    TrackAnalyticsEvent,
    WorkoutSnapshots
  }

  alias Palee.{Identity, Notifications, Scheduling, Workouts}
  alias Palee.Workouts.Domain.AssignmentAudiencePolicy

  def call(%{organization_id: organization_id} = context, params)
      when is_binary(organization_id) do
    assignee_ids = athlete_ids(params)
    source_slot_id = source_slot_id(params)
    params = put_assigner(params, context)

    # ADR-186 §8: the programme is valid at the chosen branches, inside the
    # acting coach's own.
    with {:ok, target} <- CoveringBranches.for_new(context, CoveringBranches.requested(params)),
         params = CoveringBranches.put_columns(params, target),
         {:ok, roles} <- TenantAssigneeRoles.call(context, assignee_ids),
         {:ok, classified} <-
           AssignmentAudiencePolicy.classify(assignee_ids, roles, source_slot_id),
         :ok <- AssignmentAudiencePolicy.validate_class_variant(source_slot_id, classified),
         {:ok, params} <- attach_source_slot(context, params, source_slot_id, classified),
         # ADR-998: the one rule every path that gives a WOD follows.
         {:ok, grants} <-
           AuthorizeWodDelivery.grants(context, classified, source_slot_id, scheduled_for(params)) do
      do_assign(context, params, Identity.list_by_ids(assignee_ids), classified, grants)
    end
  end

  def call(_context, _params), do: {:error, :organization_context_required}

  def call(_params), do: {:error, :organization_context_required}

  defp do_assign(context, params, athletes, classified, grants) do
    athlete_ids =
      params
      |> athlete_ids()

    if valid_athletes?(context, athlete_ids, athletes) do
      delivery_id = Ecto.UUID.generate()

      charges =
        AuthorizeWodDelivery.charges(
          context,
          Enum.map(athletes, & &1.id),
          grants,
          scheduled_for(params),
          delivery_id
        )

      with {:ok, reservations} <- AuthorizeWodDelivery.reserve(context, charges),
           {:ok, assignment} <- create_assignment(context, params, reservations),
           :ok <- AuthorizeWodDelivery.finalize(context, reservations, assignment.id, delivery_id) do
        # ADR-357 (CP-D3): the WOD as it was when it was assigned.
        WorkoutSnapshots.capture_for(
          context,
          :assignment,
          assignment.id,
          Map.get(assignment, :master_workout_id) || get_in(assignment, [:workout, :id])
        )

        broadcast_assignment_refresh(context, assignment)
        dispatch_assignment_notification(context, assignment, Map.get(params, :class_offer))

        TrackAnalyticsEvent.call("workout_assignment_created", context, assignment, %{
          metadata: %{
            athlete_count: length(classified.athletes),
            member_count: length(classified.members),
            kind: Map.get(assignment, :assignment_kind, "personal")
          }
        })

        {:ok, assignment}
      end
    else
      {:error, :invalid_athletes}
    end
  end

  defp scheduled_for(params),
    do: Map.get(params, :scheduled_for, Map.get(params, "scheduled_for"))

  defp source_slot_id(params) do
    case Map.get(params, :source_slot_id, Map.get(params, "source_slot_id")) do
      value when is_binary(value) and value != "" -> value
      _ -> nil
    end
  end

  # A class variant is linked to a class the single targeted member actually
  # holds an active (pending or approved) booking for. Its date defaults to
  # the class's day.
  defp attach_source_slot(_context, params, nil, _classified),
    do: {:ok, drop_keys(params, [:source_slot_id, "source_slot_id"])}

  defp attach_source_slot(context, params, slot_id, %{members: [member_id]}) do
    with {:ok, slot_id} <- cast_uuid(slot_id),
         %{scheduled_at: %DateTime{} = scheduled_at} = slot <-
           Scheduling.get_slot(context, slot_id) || {:error, :slot_not_found},
         :ok <- class_open(slot),
         {:ok, booked?} <- booked_or_offered(context, member_id, slot_id, scheduled_at, params) do
      scheduled_for =
        Map.get(params, :scheduled_for) || Map.get(params, "scheduled_for") ||
          DateTime.to_date(scheduled_at)

      {:ok,
       params
       |> drop_keys([
         :source_slot_id,
         "source_slot_id",
         "scheduled_for",
         :offer_booking,
         "offer_booking"
       ])
       |> Map.put(:scheduled_for, scheduled_for)
       |> Map.put(:source_scheduled_class_id, slot_id)
       |> Map.put(
         :class_offer,
         if(booked?, do: nil, else: %{slot_id: slot_id, day: scheduled_for})
       )}
    end
  end

  # ADR-785 (α): from now until the class ends, never for a cancelled one.
  defp class_open(%{cancelled_at: %DateTime{}}), do: {:error, :class_variant_closed}

  defp class_open(%{scheduled_at: scheduled_at} = slot) do
    ends_at = DateTime.add(scheduled_at, (Map.get(slot, :duration_minutes) || 60) * 60)

    if DateTime.compare(ends_at, DateTime.utc_now()) == :gt,
      do: :ok,
      else: {:error, :class_variant_closed}
  end

  # ADR-746: a member who has not booked gets the version only when the
  # coach offered it from the class (`offer_booking`).
  defp booked_or_offered(context, member_id, slot_id, scheduled_at, params) do
    case booked_by_member(context, member_id, slot_id, scheduled_at) do
      :ok ->
        {:ok, true}

      error ->
        if Map.get(params, :offer_booking, Map.get(params, "offer_booking")) == true,
          do: {:ok, false},
          else: error
    end
  end

  defp booked_by_member(context, member_id, slot_id, scheduled_at) do
    context
    |> Scheduling.list_member_slots(member_id, scheduled_at, DateTime.add(scheduled_at, 1))
    |> Enum.any?(&(&1.id == slot_id))
    |> if(do: :ok, else: {:error, :slot_not_booked_by_member})
  end

  defp cast_uuid(value) do
    case Ecto.UUID.cast(value) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :slot_not_found}
    end
  end

  defp drop_keys(params, keys), do: Map.drop(params, keys)

  # Who assigned it: the training chat names the coach for the athlete.
  defp put_assigner(params, %{user_id: user_id}) when is_binary(user_id) do
    if Map.get(params, :assigned_by_user_id, Map.get(params, "assigned_by_user_id")),
      do: params,
      else: Map.put(params, :assigned_by_user_id, user_id)
  end

  defp put_assigner(params, _context), do: params

  defp athlete_ids(params) do
    params
    |> Map.get(:athlete_ids, Map.get(params, "athlete_ids", []))
    |> List.wrap()
    |> Enum.uniq()
  end

  defp create_assignment(context, params, reservations) do
    case assign_workout(context, params) do
      {:ok, assignment} ->
        {:ok, assignment}

      {:error, reason} ->
        AuthorizeWodDelivery.release(context, reservations, "Workout assignment creation failed")
        {:error, reason}
    end
  end

  defp valid_athletes?(_context, athlete_ids, athletes) do
    MapSet.new(athlete_ids) == MapSet.new(Enum.map(athletes, & &1.id))
  end

  defp broadcast_assignment_refresh(context, assignment) do
    admin_ids = TenantStaffRecipients.user_ids([context, assignment])

    BroadcastUserSync.for_users(
      (Map.get(assignment, :athlete_ids, []) || []) ++ admin_ids,
      ["assigned_workouts"],
      reason: "assignment_created",
      payload: %{assignment_id: assignment.id}
    )
  end

  defp dispatch_assignment_notification(context, assignment, class_offer) do
    workout = Map.get(assignment, :workout) || %{}

    Notifications.dispatch_event(:workout_assigned, %{
      organization_id: context.organization_id,
      assignment_id: assignment.id,
      athlete_ids: Map.get(assignment, :athlete_ids, []) || [],
      workout_title: Map.get(workout, :title) || Map.get(workout, "title"),
      scheduled_for: assignment.scheduled_for,
      notification_batch_at: DateTime.utc_now() |> DateTime.truncate(:second),
      # ADR-746: the class it is for, when the member has not booked it.
      class_offer:
        class_offer && %{slot_id: class_offer.slot_id, day: to_string(class_offer.day)},
      # ADR-785 (δ): a class variant lands in the bell without a push and
      # opens its class.
      class_variant: is_binary(Map.get(assignment, :source_slot_id)),
      class_variant_slot:
        is_binary(Map.get(assignment, :source_slot_id)) &&
          %{slot_id: assignment.source_slot_id, day: to_string(assignment.scheduled_for)}
    })

    :ok
  end

  defp assign_workout(context, params), do: Workouts.assign_workout(context, params)
end
