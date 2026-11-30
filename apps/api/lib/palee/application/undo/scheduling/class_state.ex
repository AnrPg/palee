defmodule Palee.Application.Undo.Scheduling.ClassState do
  @moduledoc """
  ADR-860: undo of a class paused, resumed, cancelled or brought back
  (`class.state_change`), for the classes the action changed.

    * Pause and resume are each other's undo.
    * A cancel is undone by bringing the classes back and giving the people
      it released their places again. Its notices wait out the hold
      (`ClassCancelNotices`): inside it nobody heard, so the places come
      back silently; after it each person is told they are booked again
      (the booking-approved notice is the correction).
    * Bringing a cancelled class back is undone by cancelling it again, while
      nobody booked it since.

  A cancel is offered only when it can be put back as it was: the released
  places were confirmed member places, no class was paused, no trial waits
  in it and the series was not ended. A delete is never offered here.
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.{ChangeClassState, ClassCancelNotices, SeriesScope, SubmitBooking}
  alias Palee.{Identity, Scheduling, Trials, Undo}
  alias Palee.Scheduling.Domain.ClassState, as: Rules

  require Logger

  def reversible_keys,
    do: %{"class.state_change" => ~w(class.pause class.resume class.cancel class.uncancel)}

  # ── Offering (from ChangeClassState) ───────────────────────────────────

  @doc "Offers the undo of a state change that changed classes and deleted none."
  def offer(
        context,
        %{changed: [first | _] = changed, deleted: []} = outcome,
        plans,
        resolved,
        action
      )
      when action in [:pause, :resume, :cancel, :restore] do
    if offerable?(context, outcome, plans, resolved, action) do
      {undo, redo} = ops(action, changed, plans, outcome.released)

      Undo.offer(%{
        undo: undo,
        redo: redo,
        label: label(first, changed),
        notice: action == :cancel and outcome.released != []
      })
    end

    :ok
  end

  def offer(_context, _outcome, _plans, _resolved, _action), do: :ok

  defp offerable?(context, outcome, plans, resolved, :cancel) do
    not SeriesScope.whole_series?(resolved) and
      Enum.all?(outcome.released, fn {booking, _slot} -> member_seat?(booking) end) and
      Enum.all?(changed_originals(outcome.changed, plans), &is_nil(&1.paused_at)) and
      Enum.all?(outcome.changed, &(trials(context, &1.id) == []))
  end

  defp offerable?(_context, _outcome, _plans, _resolved, _action), do: true

  defp ops(:pause, changed, _plans, _released),
    do: {{"class.resume", %{ids: ids(changed)}}, {"class.pause", %{ids: ids(changed)}}}

  defp ops(:resume, changed, _plans, _released),
    do: {{"class.pause", %{ids: ids(changed)}}, {"class.resume", %{ids: ids(changed)}}}

  defp ops(:cancel, changed, _plans, released) do
    seats = Enum.map(released, fn {booking, slot} -> seat(booking.user_id, slot.id) end)

    {{"class.uncancel", %{slots: Enum.map(changed, &cancelled/1), bookings: seats}},
     {"class.cancel", %{slots: Enum.map(changed, &reason/1), bookings: seats}}}
  end

  defp ops(:restore, changed, plans, _released) do
    originals = changed_originals(changed, plans)

    {{"class.cancel", %{slots: Enum.map(originals, &reason/1), bookings: []}},
     {"class.uncancel",
      %{slots: Enum.map(changed, &%{id: &1.id, cancelled_at: nil}), bookings: []}}}
  end

  # ── Running ─────────────────────────────────────────────────────────────

  def run("class.pause", %{"ids" => ids}, context) do
    with {:ok, slots} <- slots(context, ids),
         :ok <- expect(Enum.all?(slots, &(is_nil(&1.paused_at) and is_nil(&1.cancelled_at)))),
         :ok <- each(context, ids, %{"action" => "pause"}),
         do: {:ok, %{}}
  end

  def run("class.resume", %{"ids" => ids}, context) do
    with {:ok, slots} <- slots(context, ids),
         :ok <- expect(Enum.all?(slots, &(not is_nil(&1.paused_at)))),
         :ok <- each(context, ids, %{"action" => "resume"}),
         do: {:ok, %{}}
  end

  # Cancels again the classes, while they hold exactly the places expected.
  def run("class.cancel", %{"slots" => held} = args, context) do
    ids = Enum.map(held, & &1["id"])

    with {:ok, slots} <- slots(context, ids),
         :ok <- expect(Enum.all?(slots, &is_nil(&1.cancelled_at))),
         seats = current_seats(slots),
         :ok <- expect(same_seats?(seats, args["bookings"] || [])),
         :ok <-
           Enum.reduce_while(held, :ok, fn %{"id" => id} = item, :ok ->
             case ChangeClassState.call(context, id, %{
                    "action" => "cancel",
                    "reason" => item["reason"]
                  }) do
               {:ok, _summary} -> {:cont, :ok}
               error -> {:halt, error}
             end
           end),
         {:ok, cancelled} <- slots(context, ids) do
      {:ok, %{"slots" => Enum.map(cancelled, &cancelled/1), "bookings" => seats}}
    end
  end

  # Brings the classes back, then the places their cancel released.
  def run("class.uncancel", %{"slots" => held} = args, context) do
    ids = Enum.map(held, & &1["id"])

    with {:ok, slots} <- slots(context, ids),
         :ok <- expect(still_cancelled?(slots, held)),
         :ok <- each(context, ids, %{"action" => "restore"}) do
      reasons = Enum.map(slots, &reason/1)
      sent? = Enum.any?(slots, &notice_sent?/1)
      seats = rebook(context, args["bookings"] || [], sent?)
      {:ok, %{"slots" => reasons, "bookings" => seats}}
    end
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # ── Helpers ─────────────────────────────────────────────────────────────

  defp each(context, ids, params) do
    Enum.reduce_while(ids, :ok, fn id, :ok ->
      case ChangeClassState.call(context, id, params) do
        {:ok, _summary} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp slots(context, ids) when is_list(ids) and ids != [] do
    found = Scheduling.list_slots_by_ids(context, ids)
    if length(found) == length(Enum.uniq(ids)), do: {:ok, found}, else: {:error, :conflict}
  end

  defp slots(_context, _ids), do: {:error, :invalid_undo_arguments}

  defp still_cancelled?(slots, held) do
    moments = Map.new(held, &{&1["id"], &1["cancelled_at"]})

    Enum.all?(slots, fn slot ->
      match?(%DateTime{}, slot.cancelled_at) and
        ClassCancelNotices.same_moment?(slot.cancelled_at, moments[slot.id])
    end)
  end

  # Members heard of the cancel once the hold passed.
  defp notice_sent?(%{cancelled_at: %DateTime{} = at}),
    do: DateTime.diff(DateTime.utc_now(), at, :millisecond) >= Undo.hold_seconds() * 1_000

  defp notice_sent?(_slot), do: false

  # Each place comes back as staff place a member (no booking window, no
  # documents gate); one that cannot (the package ran out since) is logged.
  defp rebook(context, seats, sent?) do
    Enum.flat_map(seats, fn %{"user_id" => user_id, "slot_id" => slot_id} ->
      now = DateTime.utc_now()

      with %{} = user <- Identity.find_by_id(user_id),
           {:ok, slot, booking} <-
             SubmitBooking.write(context, user, slot_id,
               approved: true,
               booking_window: false,
               documents_gate: false,
               package_rule: false,
               now: now
             ) do
        if sent?, do: SubmitBooking.announce(context, slot, booking, now)
        [seat(user_id, slot_id)]
      else
        other ->
          Logger.warning("undo_class_cancel_rebook_failed user_id=#{user_id} #{inspect(other)}")
          []
      end
    end)
  end

  defp current_seats(slots) do
    for slot <- slots,
        booking <- Rules.released_bookings(slot),
        do: seat(booking.user_id, slot.id)
  end

  defp same_seats?(current, expected) do
    Enum.sort(current) == expected |> Enum.map(&seat(&1["user_id"], &1["slot_id"])) |> Enum.sort()
  end

  defp seat(user_id, slot_id), do: %{"user_id" => user_id, "slot_id" => slot_id}

  defp member_seat?(booking),
    do: (Map.get(booking, :kind) || "member") == "member" and booking.status == :approved

  defp trials(context, slot_id),
    do:
      Trials.list_requests(context, %{
        scheduled_class_id: slot_id,
        statuses: Trials.open_statuses()
      })

  defp changed_originals(changed, plans) do
    ids = MapSet.new(changed, & &1.id)
    for {slot, {:change, _fields}} <- plans, MapSet.member?(ids, slot.id), do: slot
  end

  defp ids(slots), do: Enum.map(slots, & &1.id)
  defp cancelled(slot), do: %{"id" => slot.id, "cancelled_at" => slot.cancelled_at}
  defp reason(slot), do: %{"id" => slot.id, "reason" => slot.cancel_reason}

  defp label(first, [_one]), do: first.name
  defp label(first, changed), do: "#{first.name} ×#{length(changed)}"
end
