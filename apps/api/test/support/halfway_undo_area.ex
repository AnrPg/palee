defmodule Palee.TestSupport.HalfwayUndoArea do
  @moduledoc """
  ADR-860 tests: an undo operation of many steps that fails (or raises)
  after it already wrote, and announced, its first steps.
  """

  @behaviour Palee.Application.Undo.Area

  alias Palee.Application.SpaceDirectory

  @topic "undo_halfway_test"

  def topic, do: @topic

  @impl true
  def reversible_keys, do: %{"test.halfway" => ~w(test.halfway test.whole)}

  @impl true
  def run(name, %{"names" => names} = args, context)
      when name in ["test.halfway", "test.whole"] do
    Enum.each(names, fn space_name ->
      {:ok, _space} = SpaceDirectory.create(context, %{name: space_name})
      Palee.AfterCommit.broadcast(Palee.PubSub, @topic, {:created, space_name})
    end)

    case {name, args["end"]} do
      {"test.whole", _end} -> {:ok, %{}}
      {_name, "raise"} -> raise "halfway"
      {_name, "transient"} -> {:error, :busy}
      {_name, "conflict"} -> {:error, :conflict}
      {_name, _end} -> {:error, :space_not_found}
    end
  end
end
