defmodule Palee.Application.Undo.Classes do
  @moduledoc "ADR-860: undo in classes: «Ήρθε» recorded and taken back."

  @behaviour Palee.Application.Undo.Area

  alias Palee.Application.{AdminRecordAttendance, AdminRemoveAttendance}
  alias Palee.Scheduling

  @impl true
  def reversible_keys do
    %{
      "attendance.record" => ~w(attendance.remove attendance.record),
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
          with {:ok, _removed} <-
                 AdminRemoveAttendance.call(context, slot_id, user_id, context.user_id),
               do: {:ok, %{}}
        else
          {:error, :conflict}
        end

      _none_or_other ->
        {:error, :conflict}
    end
  end

  def run("attendance.record", %{"slot_id" => slot_id, "user_id" => user_id}, context) do
    case Scheduling.get_attendance_for_user_class(context, user_id, slot_id) do
      nil ->
        with {:ok, attendance} <-
               AdminRecordAttendance.call(context, slot_id, user_id, context.user_id, %{
                 "status" => "attended"
               }),
             do: {:ok, %{"attendance_id" => attendance.id}}

      _recorded_since ->
        {:error, :conflict}
    end
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}
end
