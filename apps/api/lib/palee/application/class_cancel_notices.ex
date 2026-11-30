defmodule Palee.Application.ClassCancelNotices do
  @moduledoc """
  ADR-860 (pick 6): what a class cancel tells others waits out the undo
  hold (`Palee.Undo.hold_seconds/0`): the members' «ακυρώθηκε» notice, the
  released seats (`:booking_cancelled`: calendar invites, trials, wallets,
  integrations) and the class itself (`:class_cancelled`). After the hold
  each class is checked again: only a class still cancelled at the same
  moment is announced, so an undo inside the hold reaches nobody.

  Without a job runner (tests, scripts) everything is announced at once.
  """

  alias Palee.{Notifications, Scheduling}
  alias Palee.Workers.ClassCancelNoticeJob

  @statuses %{
    "pending" => :pending,
    "approved" => :approved,
    "waitlisted" => :waitlisted
  }

  @doc """
  Holds the announcements of the classes a cancel changed; `released` is
  `[{booking, slot}]` as `ChangeClassState` released them.
  """
  def hold(context, changed_slots, released) do
    classes =
      Enum.map(changed_slots, fn slot ->
        %{
          "slot_id" => slot.id,
          "cancelled_at" => DateTime.to_iso8601(slot.cancelled_at),
          "bookings" =>
            for({booking, %{id: slot_id}} <- released, slot_id == slot.id, do: held(booking))
        }
      end)

    if classes != [] and not ClassCancelNoticeJob.schedule(context.organization_id, classes),
      do: deliver(context, classes)

    :ok
  end

  @doc "Announces each class still cancelled as the cancel left it."
  def deliver(%{organization_id: _} = context, classes) when is_list(classes) do
    Enum.each(classes, fn held ->
      case Scheduling.get_slot(context, held["slot_id"]) do
        %{cancelled_at: %DateTime{} = at} = slot ->
          if same_moment?(at, held["cancelled_at"]), do: announce(context, slot, held)

        _restored_or_gone ->
          :ok
      end
    end)
  end

  defp announce(context, slot, held) do
    bookings = Enum.map(held["bookings"] || [], &booking/1)

    Enum.each(bookings, fn booking ->
      Palee.DomainEvents.publish(:booking_cancelled, %{
        organization_id: context.organization_id,
        scheduled_class_id: slot.id,
        booking_id: booking.id,
        user_id: booking.user_id,
        kind: booking.kind,
        by: :staff,
        previous_status: booking.status,
        guest_name: booking.guest_name,
        at: slot.cancelled_at
      })
    end)

    Palee.DomainEvents.publish(:class_cancelled, %{
      organization_id: context.organization_id,
      scheduled_class_id: slot.id,
      at: slot.cancelled_at
    })

    # Members hear once per class; a trial's person hears through the trial.
    bookings
    |> Enum.filter(&(&1.kind == "member"))
    |> Enum.uniq_by(& &1.user_id)
    |> Enum.each(fn booking ->
      Notifications.process_event("class_cancelled", %{
        user_id: booking.user_id,
        organization_id: context.organization_id,
        scheduled_class_id: slot.id,
        class_name: slot.name,
        class_starts_at: slot.scheduled_at,
        cancelled_at: slot.cancelled_at,
        reason: slot.cancel_reason
      })
    end)
  end

  defp held(booking) do
    %{
      "id" => booking.id,
      "user_id" => booking.user_id,
      "kind" => Map.get(booking, :kind) || "member",
      "status" => to_string(Map.get(booking, :status)),
      "guest_name" => Map.get(booking, :guest_name)
    }
  end

  defp booking(held) do
    %{
      id: held["id"],
      user_id: held["user_id"],
      kind: held["kind"] || "member",
      status: Map.get(@statuses, held["status"], held["status"]),
      guest_name: held["guest_name"]
    }
  end

  @doc "Whether a stored cancel moment is the class's current one."
  def same_moment?(%DateTime{} = at, iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, held, _offset} -> DateTime.compare(at, held) == :eq
      _invalid -> false
    end
  end

  def same_moment?(_at, _iso), do: false
end
