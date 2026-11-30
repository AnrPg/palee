defmodule Palee.Application.Undo.Scheduling do
  @moduledoc """
  ADR-860: undo in the schedule. Each part keeps its own module under
  `Undo.Scheduling.*`; this one lists them and runs an operation in the part
  that names it.
  """

  @behaviour Palee.Application.Undo.Area

  alias Palee.Application.Undo.Area
  alias Palee.Application.Undo.Scheduling, as: Parts

  @parts [
    Parts.ClassState,
    Parts.ClassEdits,
    Parts.ClassWorkouts,
    Parts.ClassTypes,
    Parts.DayWorkouts,
    Parts.Appointments,
    Parts.TrialPolicy
  ]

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
