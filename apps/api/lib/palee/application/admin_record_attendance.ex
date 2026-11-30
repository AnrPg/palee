defmodule Palee.Application.AdminRecordAttendance do
  alias Palee.Application.{
    BookingEntitlement,
    BookingTerms,
    ScheduleRealtime,
    TrackAnalyticsEvent
  }

  alias Palee.Scheduling.Domain.AttendancePolicy
  alias Palee.Scheduling

  def call(context, slot_id, user_id, admin_id, params) do
    with :ok <- authorize_class(context, slot_id),
         {:ok, approved_booking} <- approved_booking(context, slot_id, user_id),
         :ok <- AttendancePolicy.can_record_admin_attendance?(approved_booking) do
      attendance_params =
        params
        |> string_key_map()
        |> Map.merge(%{
          "scheduled_class_id" => slot_id,
          "booking_id" => approved_booking.id,
          "user_id" => user_id,
          "marked_by_id" => admin_id,
          "status" => params["status"] || params[:status] || "attended"
        })

      allowance = BookingEntitlement.allowance(approved_booking)
      waived? = no_show_waived?(context, approved_booking)
      previous = Scheduling.get_attendance_for_user_class(context, user_id, slot_id)

      with {:ok, attendance} <- Scheduling.record_attendance(context, attendance_params),
           {:ok, _transition} <- reconcile_visit(context, attendance, allowance, waived?) do
        TrackAnalyticsEvent.call("class_attendance_recorded", context, attendance, %{
          metadata: %{member_id: user_id}
        })

        announce_attendance(attendance)
        offer_undo(context, attendance, restorable(previous, waived?))

        {:ok, attendance}
      end
    end
  end

  def call(%{organization_id: _} = context, slot_id, user_id, admin_id),
    do: call(context, slot_id, user_id, admin_id, %{})

  def call(_slot_id, _user_id, _admin_id, _params),
    do: {:error, :organization_context_required}

  def call(_slot_id, _user_id, _admin_id), do: {:error, :organization_context_required}

  # TD-092: every ledger transition runs in the tenant's scope - unscoped, RLS
  # hid the reservation and the visit was silently never finalized/returned.
  defp reconcile_visit(context, %{status: "cancelled"} = attendance, allowance, _waived?) do
    BookingEntitlement.release(
      context,
      attendance.user_id,
      attendance.scheduled_class_id,
      allowance,
      %{
        reason: "Attendance cancelled",
        idempotency_key: "attendance-cancelled:#{attendance.id}"
      }
    )
  end

  # ADR-097: packages that waive the no-show penalty return the visit.
  defp reconcile_visit(context, %{status: "no_show"} = attendance, allowance, true) do
    BookingEntitlement.release(
      context,
      attendance.user_id,
      attendance.scheduled_class_id,
      allowance,
      %{
        reason: "No-show penalty waived by package",
        idempotency_key: "attendance-no-show-waived:#{attendance.id}"
      }
    )
  end

  defp reconcile_visit(context, attendance, allowance, _waived?) do
    BookingEntitlement.finalize(
      context,
      attendance.user_id,
      attendance.scheduled_class_id,
      allowance,
      %{
        reason: "Attendance recorded as #{attendance.status}",
        idempotency_key: "attendance-finalized:#{attendance.id}"
      }
    )
  end

  # ADR-860: a «Ήρθε» by staff can be taken back. Over no mark it is
  # removed; over another mark (a no-show, a cancellation) that mark comes
  # back. The record is an upsert, so its id is read back from the store.
  # Other marks are not taken back by the class page, so none is offered.
  defp offer_undo(context, %{status: "attended"} = attendance, previous) do
    stored =
      Scheduling.get_attendance_for_user_class(
        context,
        attendance.user_id,
        attendance.scheduled_class_id
      ) || attendance

    target = %{slot_id: stored.scheduled_class_id, user_id: stored.user_id}
    label = Palee.Application.UndoOperations.person_label(stored.user_id)

    # A «Ήρθε» that started (or put up for review) a package is not offered.
    started? =
      Palee.Application.Finance.PackageStarts.started_by_class?(
        context,
        stored.user_id,
        stored.scheduled_class_id
      )

    case if(started?, do: :package_started, else: previous) do
      :package_started ->
        :ok

      nil ->
        Palee.Undo.offer(%{
          action: "attendance.record",
          undo: {"attendance.remove", Map.put(target, :attendance_id, stored.id)},
          redo: {"attendance.record", target},
          label: label
        })

      %{status: "attended"} ->
        :ok

      :not_restorable ->
        :ok

      %{status: status} ->
        Palee.Undo.offer(%{
          action: "attendance.record",
          undo:
            {"attendance.restore", Map.merge(target, %{status: status, attendance_id: stored.id})},
          redo: {"attendance.record", Map.put(target, :from_status, status)},
          label: label
        })
    end
  end

  defp offer_undo(_context, _attendance, _previous), do: :ok

  # ADR-860: only a mark whose visit stays used can be put back. A
  # cancellation or a waived no-show gave the visit back under a key that is
  # spent already, so putting it back would keep the visit used: no undo.
  defp restorable(nil, _waived?), do: nil
  defp restorable(%{status: "cancelled"}, _waived?), do: :not_restorable
  defp restorable(%{status: "no_show"}, true), do: :not_restorable
  defp restorable(previous, _waived?), do: previous

  defp no_show_waived?(context, %{scheduled_class: %{scheduled_at: _} = slot, user_id: user_id}),
    do: BookingTerms.for_slot(context, user_id, slot).no_show_penalty_waived

  defp no_show_waived?(_context, _booking), do: false

  defp string_key_map(params) when is_map(params) do
    Map.new(params, fn {key, value} -> {to_string(key), value} end)
  end

  # ADR-186: attendance of classes at the staff member's own branches.
  defp authorize_class(nil, _slot_id), do: :ok

  defp authorize_class(context, slot_id),
    do: Palee.Application.ClassLocation.authorize_class(context, slot_id)

  defp approved_booking(nil, _slot_id, _user_id), do: {:error, :organization_context_required}

  defp approved_booking(context, slot_id, user_id) do
    case Scheduling.get_approved_booking_for_class(context, user_id, slot_id) do
      nil -> {:error, :attendance_requires_approved_booking}
      booking -> {:ok, booking}
    end
  end

  @doc """
  Every way attendance is recorded (staff, the member's own check-in, a QR
  scan) ends here: the domain event, and a refresh hint on the schedule
  topic so an open class page shows «Ήρθε» at once. The hint names only the
  class, never the person, since members listen on the same topic.
  """
  def announce_attendance(attendance) do
    ScheduleRealtime.broadcast("attendance_recorded", %{
      organization_id: attendance.organization_id,
      slot_id: attendance.scheduled_class_id
    })

    Palee.DomainEvents.publish(:attendance_recorded, %{
      organization_id: attendance.organization_id,
      scheduled_class_id: attendance.scheduled_class_id,
      user_id: attendance.user_id,
      booking_id: Map.get(attendance, :booking_id),
      status: attendance.status,
      at: DateTime.utc_now()
    })
  end
end
