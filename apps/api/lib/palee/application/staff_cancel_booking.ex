defmodule Palee.Application.StaffCancelBooking do
  @moduledoc """
  ADR-904 (ANR, 2026-12-01): staff cancel a member's seat from the class
  page («Ακύρωση κράτησης» on the roster row), for the member.

  The same withdrawal the member's own cancel runs (`WithdrawBooking`),
  never charged: the visit always goes back to the package (a visit not yet
  used is simply not taken). The member's cancellation cutoff still speaks:
  past it, staff must say they override it (`override_deadline: true`),
  else the answer is `{:error, {:cancellation_deadline_passed, window}}`
  so the screen can ask «Θέλεις να παρακάμψεις τον κανόνα;». An override is
  recorded as its own action in the «Αρχείο ενεργειών»
  (`booking.cancel_deadline_override`) and named in the visit's ledger.

  Who: the staff who may put the member in that class
  (`ClassPlacementAccess`: those who book for clients or manage the
  schedule, at their branches; a coach in the classes they run). A seat
  whose attendance is recorded is refused (`booking_has_attendance`): take
  back «Ήρθε» first. The member hears of it (`booking_cancelled_by_staff`),
  the waitlist moves up and the rest of the app is told as for any cancel.
  """

  alias Palee.Application.{ClassPlacementAccess, WithdrawBooking}
  alias Palee.{Notifications, Scheduling}

  @withdrawn_reason "Cancelled by staff"
  @override_reason "Cancelled by staff past the cancellation cutoff"

  @type window :: %{
          late: boolean(),
          cutoff_minutes: integer() | nil,
          deadline: DateTime.t() | nil
        }

  @doc "What cancelling the seat now means: its cancellation window, for the confirm."
  @spec preview(map(), String.t()) ::
          {:ok, %{booking: map(), window: window()}} | {:error, term()}
  def preview(context, booking_id) do
    with {:ok, booking} <- authorized_booking(context, booking_id) do
      {:ok, %{booking: booking, window: WithdrawBooking.cancellation_window(context, booking)}}
    end
  end

  @doc """
  Cancels the seat. Returns `{:ok, %{booking, window, overridden}}`;
  `overridden` is true when the cutoff had passed and staff overrode it.
  """
  def call(context, booking_id, opts \\ []) do
    override? = Keyword.get(opts, :override_deadline, false) == true

    with {:ok, booking} <- authorized_booking(context, booking_id),
         window = WithdrawBooking.cancellation_window(context, booking),
         :ok <- deadline(window, override?),
         {:ok, booking, withdrawn, late?} <-
           WithdrawBooking.write(context, booking.user_id, booking.id,
             late_cancellation: false,
             reason: if(window.late, do: @override_reason, else: @withdrawn_reason)
           ),
         {:ok, withdrawn} <- WithdrawBooking.announce(context, booking, withdrawn, late?, :staff) do
      notify_member(context, booking)
      {:ok, %{booking: withdrawn, window: window, overridden: window.late}}
    end
  end

  defp authorized_booking(context, booking_id) do
    with %{user_id: user_id} = booking when is_binary(user_id) <-
           Scheduling.get_booking(context, booking_id) || {:error, :not_found},
         :ok <- ClassPlacementAccess.authorize(context, user_id, booking.scheduled_class_id) do
      {:ok, booking}
    else
      {:error, _reason} = error -> error
      _no_member -> {:error, :not_found}
    end
  end

  defp deadline(%{late: true} = window, false),
    do: {:error, {:cancellation_deadline_passed, window}}

  defp deadline(_window, _override?), do: :ok

  # The member's own notice; a guest seat's host and a trial hear through
  # their own flows (the invite email, the trial), so only a member's seat.
  defp notify_member(context, %{guest_name: nil} = booking) do
    if booking.kind == "member" do
      slot = booking.scheduled_class

      Notifications.process_event("booking_cancelled_by_staff", %{
        user_id: booking.user_id,
        organization_id: context.organization_id,
        booking_id: booking.id,
        scheduled_class_id: booking.scheduled_class_id,
        class_name: slot && slot.name,
        class_starts_at: slot && slot.scheduled_at,
        waitlisted: booking.status == :waitlisted
      })
    end

    :ok
  end

  defp notify_member(_context, _booking), do: :ok
end
