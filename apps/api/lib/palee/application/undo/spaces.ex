defmodule Palee.Application.Undo.Spaces do
  @moduledoc """
  ADR-860: undo in Settings › Spaces, in three parts: the spaces themselves
  (`Spaces.Rooms`: added, edited, archived, unavailable, the settings), their
  room photos and cleaning points (`Spaces.Photos`) and the floor plans
  (`Spaces.FloorPlans`).
  """

  @behaviour Palee.Application.Undo.Area

  alias Palee.Application.Undo.Area
  alias Palee.Application.Undo.Spaces.{FloorPlans, Photos, Rooms}

  @parts [Rooms, Photos, FloorPlans]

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
