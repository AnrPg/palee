defmodule Palee.Application.Undo.Facility.CheckIn do
  @moduledoc """
  ADR-860: undo at the check-in desk and in its settings.

    * A person checked in from the desk (`check_in.member`, `check_in.record`)
      is taken back through the scan's own undo (`CheckInActions.undo/6`,
      ADR-155), here within the hour of staff undo (ANR pick 10: existing
      undos join the system), at the desk's own branches. Staff undo never
      touches entitlements or package starts: an open-gym check-in holding a
      package visit (also one a redo made) and a class check-in that started
      or put up for review a package are a conflict (`DeskCheckIn.undoable?/4`),
      and are not offered in the first place.
    * The door poster and NFC tag switched on or off, and the check-in rules
      (`UpdateCheckInRules`; a change of code mode that revokes codes is
      never offered).
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.{CheckInActions, DeskCheckIn, DoorDisplay, UpdateCheckInRules}
  alias Palee.Application.Undo.Values
  alias Palee.{Facility, Organizations, Scheduling}
  alias Palee.Undo.Domain.Stack

  @door_rights [:manage_settings, :manage_locations]

  @impl true
  def reversible_keys do
    %{
      "check_in.member" => ~w(check_in.undo check_in.member),
      "check_in.record" => ~w(check_in.undo check_in.record),
      "check_in.poster_update" => ~w(check_in.poster),
      "check_in.nfc_update" => ~w(check_in.nfc),
      "check_in.settings_update" => ~w(check_in.settings)
    }
  end

  @impl true
  def run("check_in.undo", %{"kind" => kind, "id" => id, "user_id" => user_id} = args, context) do
    opts = [trial_was: args["trial_was"], within: Stack.window_seconds()]

    with :ok <- Values.allow(context, :check_in),
         :ok <- in_scope(context, kind, id),
         :ok <- expect(DeskCheckIn.undoable?(context, user_id, kind, id)) do
      case CheckInActions.undo(context, kind, id, user_id, DateTime.utc_now(), opts) do
        {:ok, _undone} -> {:ok, %{}}
        {:error, :not_found} -> {:error, :conflict}
        error -> error
      end
    end
  end

  def run("check_in.member", %{"user_id" => user_id} = args, context) do
    params = Map.take(args, ~w(method booking_id location_id override))

    with :ok <- Values.allow(context, :check_in),
         {:ok, result} <- DeskCheckIn.check_in_member(context, actor(context), user_id, params) do
      case result do
        %{checked_in: %{id: id, kind: kind}} -> {:ok, %{"id" => id, "kind" => kind}}
        _already_in -> {:error, :conflict}
      end
    end
  end

  def run("check_in.record", %{"user_id" => user_id} = args, context) do
    with :ok <- Values.allow(context, :check_in),
         {:ok, check_in} <-
           DeskCheckIn.record_open_gym(context, actor(context), user_id, args["location_id"]) do
      if check_in.already_checked_in,
        do: {:error, :conflict},
        else: {:ok, %{"id" => check_in.id, "kind" => "open_gym"}}
    end
  end

  def run("check_in.poster", %{"location_id" => id, "enabled" => on, "expect" => now}, context) do
    with :ok <- Values.allow(context, @door_rights),
         {:ok, poster} <- DoorDisplay.poster(context, id),
         :ok <- expect(poster.enabled == now),
         {:ok, _poster} <- DoorDisplay.set_poster(context, id, on),
         do: {:ok, %{}}
  end

  def run("check_in.nfc", %{"location_id" => id, "enabled" => on, "expect" => now}, context) do
    with :ok <- Values.allow(context, @door_rights),
         {:ok, tag} <- DoorDisplay.nfc_tag(context, id),
         :ok <- expect(tag.enabled == now),
         {:ok, _tag} <- DoorDisplay.set_nfc_tag(context, id, on),
         do: {:ok, %{}}
  end

  def run("check_in.settings", %{"values" => values, "expect" => expected}, context) do
    with :ok <- Values.allow(context, :manage_settings),
         :ok <- expect(Values.still?(Facility.check_in_rules(context), expected)),
         {:ok, _rules} <- UpdateCheckInRules.call(context, values),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # The desk takes back check-ins only at its own branches (ADR-186). A
  # check-in that is gone is left to `undoable?/4` (a conflict).
  defp in_scope(context, "open_gym", id) do
    case Facility.get_check_in_by_id(context, id) do
      %{location_id: location_id} -> Organizations.authorize_location(context, location_id)
      nil -> :ok
    end
  end

  defp in_scope(context, "class", id) do
    with %{scheduled_class_id: class_id} <- Scheduling.get_attendance(context, id),
         %{} = slot <- Scheduling.get_slot(context, class_id) do
      Organizations.authorize_location(context, Map.get(slot, :location_id))
    else
      _gone -> :ok
    end
  end

  defp in_scope(_context, _kind, _id), do: {:error, :invalid_undo_arguments}

  # The desk's check-ins are recorded as made by the person undoing.
  defp actor(context), do: %{id: context.user_id}
end
