defmodule Palee.Application.UndoOperations do
  @moduledoc """
  ADR-860: the operations an undo or redo may run, by name. Each area module
  (`Palee.Application.Undo.Area`) lists the activity keys it makes
  reversible and runs its operations through the same application services
  the screens use (same capabilities, branch scope, policies, realtime and
  activity log). Only names listed by an area run: a stored row can never
  call anything else.

  To make an action reversible: offer the undo in its use case
  (`Palee.Undo.offer/1`) and add the key and operations to its area module.
  """

  alias Palee.Application.CheckInActions
  alias Palee.Application.Undo
  alias Palee.Identity

  # One line per area; each area keeps its own module.
  @areas [
    Undo.Classes,
    Undo.Facility,
    Undo.FinanceSettings,
    Undo.People,
    Undo.Scheduling,
    Undo.Settings,
    Undo.Shop,
    Undo.Spaces,
    Undo.Training,
    Undo.Workouts
  ]

  # Tests add an area of their own (an operation that fails halfway); the
  # hook is compiled only where `config/test.exs` turns it on.
  if Application.compile_env(:palee, :undo_test_areas, false) do
    def areas, do: @areas ++ Application.get_env(:palee, :undo_extra_areas, [])
  else
    def areas, do: @areas
  end

  @doc "activity key => operation names, over every area."
  def reversible_keys do
    Enum.reduce(areas(), %{}, fn area, acc -> Map.merge(acc, area.reversible_keys()) end)
  end

  @doc "The names an offer may use."
  def names, do: Enum.flat_map(areas(), &Undo.Area.operations/1)

  def known?(name),
    do: is_binary(name) and Enum.any?(areas(), &(name in Undo.Area.operations(&1)))

  @spec run(String.t(), map(), map()) :: {:ok, map()} | {:error, term()}
  def run(name, args, context) when is_binary(name) and is_map(args) do
    case Enum.find(areas(), &(name in Undo.Area.operations(&1))) do
      nil -> {:error, :unknown_undo_operation}
      area -> area.run(name, args, context)
    end
  end

  @doc "The name the snackbar shows for a person."
  def person_label(user_id) when is_binary(user_id) do
    [user_id] |> Identity.list_by_ids() |> List.first() |> CheckInActions.display_name()
  end

  def person_label(_user_id), do: nil
end
