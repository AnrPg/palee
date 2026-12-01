defmodule Palee.Application.WithdrawBooking do
  alias Palee.Application.{
    BookingEntitlement,
    BookingTerms,
    PromoteClassWaitlist,
    TrackAnalyticsEvent
  }

  alias Palee.{Notifications, Scheduling}
  alias Palee.Scheduling.Domain.BookingPolicy

  def call(context, user_id, booking_id) do
    with {:ok, booking, withdrawn_booking, late?} <- write(context, user_id, booking_id) do
      announce(context, booking, withdrawn_booking, late?, :member)
    end
  end

  @doc """
  Withdraws the booking and settles its visit (returned, or consumed when the
  withdrawal is late), without the announcements, so a caller can run it
  inside its own transaction and `announce/5` after it commits.

  `late_cancellation: false` is for staff moving a member to another class
  (`PlaceMemberInClass`) or cancelling the seat for them
  (`StaffCancelBooking`): the member did not cancel, so the visit always
  goes back. `reason` names the ledger's release (default: withdrawn, or
  late cancellation).

  ADR-904: a seat whose attendance is recorded («Ήρθε», or a no-show) is
  not withdrawn: the visit is already settled by it, so the attendance is
  taken back first (`booking_has_attendance`).
  """
  def write(context, user_id, booking_id, opts \\ []) do
    with booking when not is_nil(booking) <- Scheduling.get_booking(context, booking_id),
         :ok <- verify_ownership(booking, user_id),
         :ok <- verify_no_attendance(context, booking),
         late? =
           Keyword.get(opts, :late_cancellation, true) and late_cancellation?(context, booking),
         reason = Keyword.get(opts, :reason),
         {:ok, withdrawn_booking} <-
           Scheduling.withdraw_booking(
             context,
             booking_id,
             reconciliation(booking, late?, reason)
           ) do
      reconcile_now(context, booking, late?, reason)
      {:ok, booking, withdrawn_booking, late?}
    else
      nil -> {:error, :not_found}
      {:error, :not_owner} -> {:error, :forbidden}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Frees the place for the waitlist and tells the rest of the app; `by` is `:member` or `:staff`."
  def announce(context, booking, withdrawn_booking, late?, by) do
    PromoteClassWaitlist.call(context, booking.scheduled_class_id)

    Palee.DomainEvents.publish(:booking_cancelled, %{
      organization_id: booking.organization_id,
      scheduled_class_id: booking.scheduled_class_id,
      booking_id: booking.id,
      user_id: booking.user_id,
      kind: Map.get(booking, :kind, "member"),
      by: by,
      # ADR-392: only a seat that was confirmed hears of its cancellation.
      previous_status: booking.status,
      guest_name: Map.get(booking, :guest_name),
      at: DateTime.utc_now()
    })

    TrackAnalyticsEvent.call("class_booking_cancelled", context, withdrawn_booking, %{
      metadata: %{
        cancelled_by: Atom.to_string(by),
        previous_status: booking.status,
        late_cancellation: late?
      }
    })

    {:ok, Map.put(withdrawn_booking, :late_cancellation, late?)}
  end

  defp verify_ownership(%{user_id: uid}, user_id) when uid == user_id, do: :ok
  defp verify_ownership(_, _), do: {:error, :not_owner}

  # A guest seat is the host's booking for someone else: the host's own
  # attendance says nothing about it. A waitlist place holds no visit.
  defp verify_no_attendance(_context, %{guest_name: guest}) when is_binary(guest), do: :ok
  defp verify_no_attendance(_context, %{status: :waitlisted}), do: :ok

  defp verify_no_attendance(context, %{user_id: user_id, scheduled_class_id: slot_id})
       when is_binary(user_id) and is_binary(slot_id) do
    if Map.has_key?(Scheduling.list_user_attendance(context, user_id, [slot_id]), slot_id),
      do: {:error, :booking_has_attendance},
      else: :ok
  end

  defp verify_no_attendance(_context, _booking), do: :ok

  # ADR-097: withdrawing an approved booking inside the cancellation cutoff
  # consumes the visit instead of returning it.
  defp late_cancellation?(context, booking), do: cancellation_window(context, booking).late

  @doc """
  ADR-904: the booking's free-cancellation window as the member's terms set
  it: `late` (withdrawing now is past the cutoff and would use the visit),
  `cutoff_minutes` (nil when the box sets none) and `deadline` (the last
  moment a withdrawal is free, nil without a cutoff). Only an approved seat
  can be late; a request or a waitlist place holds no visit to use.
  """
  def cancellation_window(
        context,
        %{scheduled_class: %{scheduled_at: %DateTime{} = scheduled_at} = slot} = booking
      ) do
    minutes = BookingTerms.for_slot(context, booking.user_id, slot).cancellation_cutoff_minutes

    %{
      late:
        BookingPolicy.late_cancellation?(
          booking.status,
          scheduled_at,
          DateTime.utc_now(),
          minutes
        ),
      cutoff_minutes: minutes,
      deadline: if(is_integer(minutes), do: DateTime.add(scheduled_at, -minutes * 60, :second))
    }
  end

  def cancellation_window(_context, _booking),
    do: %{late: false, cutoff_minutes: nil, deadline: nil}

  @doc """
  The durable release of a withdrawn booking's visit, written with the
  withdrawal (nil for a waitlist place, which holds no visit). A cancelled
  class (ADR-200) releases its bookings the same way, never as late.
  """
  def reconciliation(booking, late?, reason \\ nil)

  def reconciliation(%{status: :waitlisted}, _late?, _reason), do: nil

  def reconciliation(booking, late?, reason) do
    %{
      organization_id: booking.organization_id,
      booking_id: booking.id,
      user_id: booking.user_id,
      scheduled_class_id: booking.scheduled_class_id,
      allowance: Atom.to_string(BookingEntitlement.allowance(booking)),
      finalize: late?,
      reason: reason || reason(late?),
      idempotency_key: "booking-withdrawn:#{booking.id}",
      delete_pending_notification: true
    }
  end

  @doc "Returns (or consumes) the visit right away; the durable job is the fallback."
  def reconcile_now(context, booking, late?, reason \\ nil)

  def reconcile_now(_context, %{status: :waitlisted}, _late?, _reason), do: :ok

  # TD-092: the ledger transition runs in the tenant's scope and the staff's
  # pending-booking notifications are removed in each recipient's scope -
  # unscoped, RLS hid both and the visit was silently never returned.
  def reconcile_now(context, booking, late?, reason) do
    params = %{
      reason: reason || reason(late?),
      idempotency_key: "booking-withdrawn:#{booking.id}"
    }

    allowance = BookingEntitlement.allowance(booking)

    _result =
      if late?,
        do:
          BookingEntitlement.finalize(
            context,
            booking.user_id,
            booking.scheduled_class_id,
            allowance,
            params
          ),
        else:
          BookingEntitlement.release(
            context,
            booking.user_id,
            booking.scheduled_class_id,
            allowance,
            params
          )

    _result =
      Notifications.delete_booking_pending_notifications(booking.organization_id, booking.id)

    :ok
  end

  defp reason(true), do: "Late cancellation"
  defp reason(false), do: "Booking withdrawn"
end
