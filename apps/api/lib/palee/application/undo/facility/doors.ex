defmodule Palee.Application.Undo.Facility.Doors do
  @moduledoc """
  ADR-860: undo of the doors' settings (`Access.DoorSettings`). A door just
  added can be taken back (not made again: its secrets and its one-time
  event URL are not kept); a change of name, controller settings, entry
  rules or status goes back. A change of secrets, a removed door and opening
  a door are never undone.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Access
  alias Palee.Application.Access.DoorSettings
  alias Palee.Application.Undo.Values

  @rights [:manage_settings, :manage_locations]

  @impl true
  def reversible_keys do
    %{
      "door.create" => ~w(door.remove),
      "door.update" => ~w(door.update)
    }
  end

  @impl true
  def run("door.remove", %{"id" => id, "expect" => expected} = args, context) do
    with :ok <- Values.allow(context, @rights),
         :ok <- still(context, id, expected, args["credentials"]),
         :ok <- DoorSettings.delete(context, id),
         do: {:ok, %{}}
  end

  def run("door.update", %{"id" => id, "values" => values, "expect" => expected} = args, context) do
    with :ok <- Values.allow(context, @rights),
         :ok <- still(context, id, expected, args["credentials"]),
         {:ok, _door} <-
           DoorSettings.update(context, id, Values.params(values, DoorSettings.door_fields())),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # The door reads as the action left it, with the same secrets.
  defp still(context, id, expected, credentials) do
    case Access.get_door(context, id) do
      {:ok, door} ->
        expect(
          Values.still?(door, expected) and
            DoorSettings.credentials_fingerprint(context, id) == credentials
        )

      {:error, :not_found} ->
        {:error, :conflict}
    end
  end
end
