defmodule Palee.Application.PlaceMachine do
  @moduledoc """
  Where a machine stands (ADR-202): how many of it are in which space, and
  (ADR-290) optionally a pin per item on the space's floor plan.
  Every space must be a usable space the caller works at, of the machine's
  own branch (a space without a branch fits any machine); the quantities
  placed never exceed the quantity owned (`placement_exceeds_quantity`).
  """

  alias Palee.Application.SpaceDirectory
  alias Palee.Application.Undo.Values
  alias Palee.{Inventory, Organizations, Spaces}

  def call(context, machine_id, placements) when is_list(placements) do
    with %{} = machine <- Inventory.get_machine(context, machine_id) || {:error, :not_found},
         :ok <- Organizations.authorize_location(context, machine.location_id),
         {:ok, rows} <- Inventory.normalize_placement(placements, machine.quantity),
         :ok <- check_spaces(context, rows, machine.location_id),
         before = rows(Inventory.list_placements(context, %{machine_ids: [machine.id]})),
         {:ok, placed} <- Inventory.place_machine(context, machine.id, rows) do
      offer_undo(machine, before, rows(placed))

      {:ok,
       %{
         machine_id: machine.id,
         placements: Enum.map(placed, &Map.take(&1, [:space_id, :quantity, :positions])),
         unassigned: Inventory.unassigned(machine.quantity, placed)
       }}
    end
  end

  def call(_context, _machine_id, _placements), do: {:error, :invalid_placement}

  @doc "Where a machine stands now, as its undo compares it."
  def current(context, machine_id),
    do: rows(Inventory.list_placements(context, %{machine_ids: [machine_id]}))

  defp rows(placements) do
    placements
    |> Enum.map(&(&1 |> Map.take([:space_id, :quantity, :positions]) |> Values.json()))
    |> Enum.sort_by(& &1["space_id"])
  end

  # ADR-860: the machine goes back where it stood.
  defp offer_undo(machine, before, placed) do
    args = %{"id" => machine.id}

    Palee.Undo.offer(%{
      undo:
        {"inventory.machine_place",
         Map.merge(args, %{"placements" => before, "expect" => placed})},
      redo:
        {"inventory.machine_place",
         Map.merge(args, %{"placements" => placed, "expect" => before})},
      label: machine.name
    })
  end

  # ADR-290: pins are drawn on the space's floor plan.
  defp on_plan(_space, %{positions: []}), do: :ok
  defp on_plan(%{floor_plan_id: plan_id}, _row) when is_binary(plan_id), do: :ok
  defp on_plan(_space, _row), do: {:error, :space_not_on_plan}

  defp check_spaces(context, rows, location_id) do
    Enum.reduce_while(rows, :ok, fn %{space_id: id} = row, :ok ->
      with {:ok, space} <- SpaceDirectory.fetch(context, id),
           :ok <- Spaces.usable(space),
           :ok <- Spaces.same_branch(space, location_id),
           :ok <- on_plan(space, row) do
        {:cont, :ok}
      else
        error -> {:halt, error}
      end
    end)
  end
end
