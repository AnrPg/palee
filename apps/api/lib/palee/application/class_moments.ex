defmodule Palee.Application.ClassMoments do
  @moduledoc """
  «Πριν & μετά το τμήμα» (ADR-850): the sweep that sends, every minute, the
  5′-before check-in and the 15′-after «Πώς πήγε;» each approved member seat
  is owed (`Scheduling.Domain.ClassMoments` decides who), in every active
  box.

  Each notification carries a signed token for its buttons
  (`ClassMomentActions`), so the phone can answer from the lock screen
  without a session. Whether a person gets them at all is their choice in
  Εγώ › Ρυθμίσεις › Ειδοποιήσεις (`class_before`, `class_after`), applied
  where every notification is delivered.
  """

  alias Palee.Application.ClassMomentActions
  alias Palee.{Execution, Journal, Notifications, Organizations, Scheduling}
  alias Palee.Organizations.Domain.AdminPath
  alias Palee.Organizations.OrganizationStore
  alias Palee.Scheduling.Domain.ClassMoments
  alias Palee.TimeZones.ZonedTime

  @moments [:before, :after]

  def call(now \\ DateTime.utc_now()) do
    Organizations.list_active_organizations_for_system()
    |> Enum.each(fn %{organization: organization} ->
      context = %{organization_id: organization.id}
      Enum.each(@moments, &sweep(context, &1, now))
    end)
  end

  @doc "Sends `moment` to every seat of one box that is owed it at `now`."
  def sweep(%{organization_id: organization_id} = context, moment, %DateTime{} = now)
      when moment in @moments do
    {edge, from, to} = ClassMoments.window(moment, now)

    case Scheduling.list_class_seats(context, edge, from, to) do
      [] ->
        :ok

      seats ->
        attendance =
          Scheduling.list_class_attendance(
            context,
            Enum.uniq(Enum.map(seats, & &1.scheduled_class_id))
          )

        box = box_facts(organization_id)

        Enum.each(seats, fn seat ->
          status = Map.get(attendance, {seat.scheduled_class_id, seat.user_id})

          if ClassMoments.due?(moment, seat, status, answered?(moment, context, seat), now),
            do: notify(moment, seat, status, box, now)
        end)
    end
  end

  # Only «after» asks: the person already said how it went, or logged the
  # class (a log or a finished run of its WOD).
  defp answered?(:before, _context, _seat), do: false

  defp answered?(:after, context, seat) do
    felt? =
      Journal.with_context(%{user_id: seat.user_id}, fn ->
        Journal.get_class_feel(seat.user_id, seat.scheduled_class_id)
      end) != nil

    felt? or logged?(context, seat)
  end

  defp logged?(context, seat) do
    candidate = %{source_type: "class", id: seat.scheduled_class_id, booking_id: seat.booking_id}

    Execution.with_training_log_context(context, fn ->
      Execution.loggable_training_sources(
        [candidate],
        Execution.list_logged_training_source_ids(seat.user_id, "class"),
        Execution.list_executions_for_user(seat.user_id)
      )
    end) == []
  end

  defp notify(moment, seat, status, box, now) do
    type = if moment == :before, do: :class_starting_soon, else: :class_how_did_it_go

    payload =
      %{
        user_id: seat.user_id,
        organization_id: seat.organization_id,
        scheduled_class_id: seat.scheduled_class_id,
        booking_id: seat.booking_id,
        class_name: seat.name,
        class_starts_at: seat.scheduled_at,
        class_when: ZonedTime.format(seat.scheduled_at, box.zone),
        action_token: ClassMomentActions.token(moment, seat, now),
        dedupe_key: ClassMoments.dedupe_key(moment, seat),
        url: url(moment, seat, box.slug)
      }
      |> Map.merge(moment_facts(moment, seat, status))

    Notifications.dispatch_event(type, payload)
  end

  defp moment_facts(:before, seat, _status), do: %{opening: ClassMoments.opening(seat)}
  defp moment_facts(:after, _seat, status), do: %{checked_in: ClassMoments.checked_in?(status)}

  # «5′ πριν» opens the box tab with the class's check-in; «Πώς πήγε;» the
  # class's log in the Journal (ANR pick 6B).
  defp url(:before, _seat, slug), do: AdminPath.admin_url("/box", slug)

  defp url(:after, seat, slug),
    do: AdminPath.admin_url("/journal?log_class=#{seat.scheduled_class_id}", slug)

  defp box_facts(organization_id) do
    %{
      zone: Organizations.organization_timezone(organization_id),
      slug:
        case OrganizationStore.get_organization_by_id(organization_id) do
          %{slug: slug} -> slug
          _missing -> nil
        end
    }
  end
end
