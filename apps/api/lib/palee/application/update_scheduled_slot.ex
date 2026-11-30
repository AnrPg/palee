defmodule Palee.Application.UpdateScheduledSlot do
  @moduledoc """
  Edits a class. A class of a series can take the edit alone, or pass it on
  to every upcoming class of its series or to those in a date range
  (ADR-200, `Palee.Scheduling.Domain.SeriesEdit`): all of them or none.
  """

  alias Palee.Application.{
    ApprovePendingOnAutoApprove,
    ClassWorkouts.SetClassWorkouts,
    ClassLocation,
    ClassSpace,
    ClassWorkoutFiling,
    DayWorkouts,
    PromoteClassWaitlist,
    ScheduleRealtime,
    SeriesScope
  }

  alias Palee.Scheduling
  alias Palee.Scheduling.Domain.{BookingInviteEmail, SeriesEdit}
  alias Palee.Workouts

  @list_keys [:additional_workout_ids, "additional_workout_ids"]

  @doc "Edits only this class; see `update_in_scope/3` for a series."
  def call(context, id, params) do
    with {:ok, %{slot: slot}} <-
           update_in_scope(context, id, Map.drop(params, SeriesScope.keys())),
         do: {:ok, slot}
  end

  def call(_id, _params), do: {:error, :organization_context_required}

  @doc """
  Edits the class and, by `series_scope` and `every`, the other classes of
  its series. Returns the edited class and how many classes changed in all.
  """
  def update_in_scope(%{organization_id: _} = context, id, params) do
    master_workout_id = params[:master_workout_id] || params["master_workout_id"]
    class_type_id = params[:class_type_id] || params["class_type_id"]

    with {:ok, scope} <- SeriesScope.read(params),
         params = Map.drop(params, SeriesScope.keys()),
         {:ok, _workout} <- fetch_workout(context, master_workout_id),
         {:ok, _class_type} <- fetch_class_type(context, class_type_id),
         :ok <-
           ClassLocation.check_change(context, params, ClassLocation.class_location(context, id)),
         {:ok, resolved} <- SeriesScope.resolve(context, id, scope),
         :ok <- ClassSpace.check_edit(context, id, params, resolved),
         before = placements([resolved.current | resolved.targets]),
         as_they_were = as_they_were(context, resolved),
         {:ok, {slot, others}} <- update(context, params, resolved),
         {:ok, [slot | others]} <- inherit_day_workout(context, [slot | others]) do
      Enum.each([slot | others], &after_update(context, &1, before))
      # ADR-860: each class can get back the values it had.
      Palee.Application.Undo.Scheduling.ClassEdits.offer_update(context, resolved, as_they_were)
      {:ok, %{slot: slot, updated_count: 1 + length(others)}}
    end
  end

  defp update(context, params, %{series: nil, current: current}) do
    with {:ok, slot} <- update_one(context, current.id, params), do: {:ok, {slot, []}}
  end

  defp update(context, params, %{current: current, series: series, targets: targets} = resolved) do
    timezone = series.timezone
    now = DateTime.utc_now()
    shared = SeriesEdit.shared_changes(params)
    time = SeriesEdit.new_local_time(current.scheduled_at, value(params, :scheduled_at), timezone)

    Scheduling.transaction(context, fn ->
      with {:ok, slot} <- update_one(context, current.id, params),
           {:ok, others} <- update_targets(context, targets, shared, time, timezone, now),
           :ok <- update_template(context, resolved, shared, time) do
        {:ok, {slot, others}}
      end
    end)
  end

  defp update_targets(context, targets, shared, time, timezone, now) do
    Enum.reduce_while(targets, {:ok, []}, fn target, {:ok, acc} ->
      changes = SeriesEdit.changes_for(target, shared, time, timezone, now)

      case Scheduling.update_slot(context, target.id, changes) do
        {:ok, slot} -> {:cont, {:ok, [slot | acc]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, slots} -> {:ok, Enum.reverse(slots)}
      error -> error
    end
  end

  # Only an edit to every upcoming class becomes the series's own.
  defp update_template(context, resolved, shared, time) do
    if SeriesScope.whole_series?(resolved) do
      case Scheduling.update_class_series(
             context,
             resolved.series.id,
             SeriesEdit.template_changes(shared, time)
           ) do
        {:ok, _series} -> :ok
        error -> error
      end
    else
      :ok
    end
  end

  # ADR-847: the form's WODs after the first belong to this class only (a
  # series edit passes on the first WOD, never this class's list), saved
  # with the class in one transaction.
  defp update_one(context, id, params) do
    Scheduling.transaction(context, fn ->
      with {:ok, slot} <-
             ClassWorkoutFiling.with_filed_workout(
               context,
               Map.drop(params, @list_keys),
               &update_slot(&1, id, &2),
               current_workout_id(context, id)
             ) do
        SetClassWorkouts.apply_form_list(context, slot, params)
      end
    end)
  end

  # ADR-230: a class moved to another day or type, or whose own WOD was
  # removed, takes the WOD of the day that covers it now.
  defp inherit_day_workout(context, slots) do
    with {:ok, changed_ids} <- DayWorkouts.reconcile_classes(context, slots) do
      {:ok,
       Enum.map(slots, fn slot ->
         if slot.id in changed_ids, do: Scheduling.get_slot(context, slot.id) || slot, else: slot
       end)}
    end
  end

  defp after_update(context, slot, before) do
    broadcast_slot_updated(slot)
    # Automatic confirmation answers the requests still waiting, before the
    # waitlist, since they asked first.
    ApprovePendingOnAutoApprove.call(context, slot)
    # A larger capacity may admit waitlisted members (ADR-097).
    PromoteClassWaitlist.call(context, slot.id)
    announce_move(context, slot, Map.get(before, slot.id))
  end

  defp as_they_were(context, resolved) do
    if Palee.Undo.replaying?(),
      do: [],
      else:
        Scheduling.list_slots_by_ids(
          context,
          Enum.map([resolved.current | resolved.targets], & &1.id)
        )
  end

  # ADR-392: where and when each class was before the edit.
  defp placements(slots),
    do:
      Map.new(slots, fn slot ->
        {slot.id, Map.take(slot, [:scheduled_at, :duration_minutes, :location_id])}
      end)

  # ADR-392: the people booked hear of another start, length or branch (the
  # booking email with its updated invite).
  defp announce_move(_context, _slot, nil), do: :ok

  defp announce_move(context, slot, before) do
    if BookingInviteEmail.moved?(before, slot) do
      Palee.DomainEvents.publish(:class_moved, %{
        organization_id: context.organization_id,
        scheduled_class_id: slot.id,
        at: DateTime.utc_now()
      })
    end

    :ok
  end

  defp value(map, key), do: Map.get(map, key, Map.get(map, Atom.to_string(key)))

  defp update_slot(context, id, params), do: Scheduling.update_slot(context, id, params)

  defp current_workout_id(context, id) do
    case Scheduling.get_slot(context, id) do
      %{master_workout_id: workout_id} -> workout_id
      _missing -> nil
    end
  end

  # ADR-176: a class may be saved before its WOD exists.
  defp fetch_workout(_context, nil), do: {:ok, nil}
  defp fetch_workout(_context, ""), do: {:ok, nil}

  defp fetch_workout(context, id) do
    case Workouts.get_workout(context, id) do
      nil -> {:error, :workout_not_found}
      workout -> {:ok, workout}
    end
  end

  defp fetch_class_type(context, id) do
    case Scheduling.get_class_type(context, id) do
      nil -> {:error, :class_type_not_found}
      {:error, reason} -> {:error, reason}
      class_type -> {:ok, class_type}
    end
  end

  defp broadcast_slot_updated(slot) do
    ScheduleRealtime.broadcast("slot_updated", slot)
  end
end
