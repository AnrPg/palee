defmodule Palee.Application.Undo.Area do
  @moduledoc """
  ADR-860: one area's undo operations (e.g. classes, spaces). Each area
  module lists the activity keys it makes reversible with the operations
  their offers use, and runs those operations through the area's own
  application services.

  `run/3` answers `{:ok, produced}` (merged into the opposite operation's
  arguments, e.g. a re-created id), `{:error, :conflict}` (the thing changed
  since: never undone; `{:error, {:conflict, details}}` adds what stood in
  the way to the answer), or `{:error, reason}` (refused as a screen would
  be).
  """

  @doc "activity key => the operation names its offers use"
  @callback reversible_keys() :: %{String.t() => [String.t()]}
  @callback run(name :: String.t(), args :: map(), context :: map()) ::
              {:ok, map()} | {:error, term()}

  @doc "The operation names of an area."
  def operations(module),
    do: module.reversible_keys() |> Map.values() |> List.flatten() |> Enum.uniq()

  @doc "`:ok` when `true`, a conflict otherwise: a precondition of an undo."
  def expect(true), do: :ok
  def expect(false), do: {:error, :conflict}
end
