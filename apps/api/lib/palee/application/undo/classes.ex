defmodule Palee.Application.Undo.Classes do
  @moduledoc """
  ADR-860: undo in classes: «Ήρθε» recorded and taken back.

  A «Ήρθε» over another mark (a no-show, a cancellation) is undone by
  putting that mark back (`attendance.restore`), not by removing the
  record. A «Ήρθε» that started (or put up for review) a package is not
  taken back (a conflict; the package is finance's); automations it set off
  stay, as with the class page's own undo (ADR-155).
  """

  @behaviour Palee.Application.Undo.Area

  alias Palee.Application.{AdminRecordAttendance, AdminRemoveAttendance}
  alias Palee.Application.Finance.PackageStarts
  alias Palee.Scheduling

  @impl true
  def reversible_keys do
    %{
      "attendance.record" => ~w(attendance.remove attendance.record attendance.restore),
      "attendance.remove" => ~w(attendance.record attendance.remove)
    }
  end

  # Takes back the «Ήρθε» the action recorded; any other record (no-show,
  # someone else's «Ήρθε» after it) is a change since.
  @impl true
  def run("attendance.remove", %{"slot_id" => slot_id, "user_id" => user_id} = args, context) do
    case Scheduling.get_attendance_for_user_class(context, user_id, slot_id) do
      %{status: "attended"} = attendance ->
        if args["attendance_id"] in [nil, attendance.id] do
          with :ok <- no_package_start(context, user_id, slot_id),
               {:ok, _removed} <-
                 AdminRemoveAttendance.call(context, slot_id, user_id, context.user_id),
               do: {:ok, %{}}
        else
          {:error, :conflict}
        end

      _none_or_other ->
        {:error, :conflict}
    end
  end

  # Puts back the mark the «Ήρθε» replaced, while that «Ήρθε» still stands.
  def run(
        "attendance.restore",
        %{"slot_id" => slot_id, "user_id" => user_id, "status" => status} = args,
        context
      )
      when status in ~w(missed cancelled late_cancel no_show) do
    expected_id = args["attendance_id"]

    case Scheduling.get_attendance_for_user_class(context, user_id, slot_id) do
      %{status: "attended", id: id} when is_nil(expected_id) or expected_id == id ->
        with :ok <- no_package_start(context, user_id, slot_id),
             {:ok, _attendance} <-
               AdminRecordAttendance.call(context, slot_id, user_id, context.user_id, %{
                 "status" => status
               }),
             do: {:ok, %{}}

      _other ->
        {:error, :conflict}
    end
  end

  # «Ήρθε» again: over no mark, or over the mark the undo put back.
  def run("attendance.record", %{"slot_id" => slot_id, "user_id" => user_id} = args, context) do
    current = Scheduling.get_attendance_for_user_class(context, user_id, slot_id)

    if unchanged?(current, args["from_status"]) do
      with {:ok, _attendance} <-
             AdminRecordAttendance.call(context, slot_id, user_id, context.user_id, %{
               "status" => "attended"
             }),
           %{id: id} <- Scheduling.get_attendance_for_user_class(context, user_id, slot_id),
           do: {:ok, %{"attendance_id" => id}}
    else
      {:error, :conflict}
    end
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # ADR-860: a «Ήρθε» that started (or put up for review) a package is
  # never taken back here; the package is finance's.
  defp no_package_start(context, user_id, slot_id) do
    if PackageStarts.started_by_class?(context, user_id, slot_id),
      do: {:error, :conflict},
      else: :ok
  end

  defp unchanged?(nil, nil), do: true
  defp unchanged?(%{status: status}, status) when is_binary(status), do: true
  defp unchanged?(_current, _from_status), do: false
end
