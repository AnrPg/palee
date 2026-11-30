defmodule Palee.Application.Undo.Facility.BoxScreens do
  @moduledoc """
  ADR-860: undo of the box screens (`BoxScreenAdmin`). A screen just added
  can be taken back (not made again: its pairing code is shown once); a
  rename, a move or a new room goes back; a pin set or ended returns to the
  pin before (or to «αυτόματο»). A removed screen is disconnected from its
  TV and would have to be paired again, so it is not undone.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.BoxScreens.BoxScreenAdmin
  alias Palee.Application.Undo.Values
  alias Palee.BoxScreens

  @rights [:manage_settings, :manage_locations]

  @impl true
  def reversible_keys do
    %{
      "box_screen.create" => ~w(box_screen.remove),
      "box_screen.update" => ~w(box_screen.update),
      "box_screen.override_set" => ~w(box_screen.override),
      "box_screen.override_end" => ~w(box_screen.override)
    }
  end

  @impl true
  def run(name, args, context) do
    with :ok <- Values.allow(context, @rights), do: do_run(name, args, context)
  end

  # Only while no TV paired with it: a paired screen is in use.
  defp do_run("box_screen.remove", %{"id" => id, "expect" => expected}, context) do
    with :ok <- still(context, id, &(is_nil(&1.paired_at) and Values.still?(&1, expected))),
         :ok <- BoxScreenAdmin.delete(context, id),
         do: {:ok, %{}}
  end

  defp do_run("box_screen.update", %{"id" => id, "values" => values} = args, context) do
    with :ok <- still(context, id, &Values.still?(&1, args["expect"])),
         params = Values.params(values, BoxScreenAdmin.screen_fields()),
         {:ok, _screen} <- BoxScreenAdmin.update(context, id, params),
         do: {:ok, %{}}
  end

  defp do_run("box_screen.override", %{"id" => id} = args, context) do
    with :ok <- still(context, id, &(BoxScreenAdmin.override_of(&1) == args["expect"])),
         {:ok, _screen} <- pin(context, id, args["override"]),
         do: {:ok, %{}}
  end

  defp do_run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp pin(context, id, nil), do: BoxScreenAdmin.delete_override(context, id)

  defp pin(context, id, override) do
    BoxScreenAdmin.put_override(context, id, %{
      view: override["override_view"],
      slot_id: override["override_slot_id"],
      until: Values.datetime(override["override_until"]),
      workout_id: override["override_workout_id"],
      split_slot_id: override["override_split_slot_id"]
    })
  end

  defp still(context, id, check) do
    case Ecto.UUID.cast(id) do
      {:ok, id} ->
        case BoxScreens.get(context, id) do
          nil -> {:error, :conflict}
          screen -> expect(check.(screen))
        end

      :error ->
        {:error, :invalid_undo_arguments}
    end
  end
end
