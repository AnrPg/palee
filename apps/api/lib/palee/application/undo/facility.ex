defmodule Palee.Application.Undo.Facility do
  @moduledoc """
  ADR-860: undo of what the box has and how it runs, in parts: the
  inventory, the cleaning log's settings, the doors, the check-in desk and
  its settings, the box screens, the branches and a client's fitness card.
  """

  @behaviour Palee.Application.Undo.Area

  alias Palee.Application.Undo.Area

  alias Palee.Application.Undo.Facility.{
    BoxScreens,
    Branches,
    CheckIn,
    Cleaning,
    Doors,
    FitnessDisplay,
    Inventory
  }

  @parts [Inventory, Cleaning, Doors, CheckIn, BoxScreens, Branches, FitnessDisplay]

  @impl true
  def reversible_keys,
    do: Enum.reduce(@parts, %{}, &Map.merge(&2, &1.reversible_keys()))

  @impl true
  def run(name, args, context) do
    case Enum.find(@parts, &(name in Area.operations(&1))) do
      nil -> {:error, :invalid_undo_arguments}
      part -> part.run(name, args, context)
    end
  end
end
