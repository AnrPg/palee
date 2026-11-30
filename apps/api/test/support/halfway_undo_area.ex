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
      {_name, "deadlock"} -> raise %Postgrex.Error{postgres: %{code: :deadlock_detected}}
      {_name, "db_failed"} -> failed_statement(context)
      {_name, "inner_rollback"} -> inner_rollback(context)
      {_name, "bare_ok"} -> :ok
      {_name, _end} -> {:error, :space_not_found}
    end
  end

  # A statement the database refuses inside a store call: the transaction is
  # aborted, the store answers an error like any refusal.
  defp failed_statement(context) do
    Palee.Infrastructure.Tenancy.RepoContext.run(context, fn ->
      _failed = Ecto.Adapters.SQL.query(Palee.Repo, "SELECT 1/0", [])
      {:error, :space_not_found}
    end)
  end

  # A store that rolls back its own (nested) transaction, then more writes.
  defp inner_rollback(context) do
    _refused = Palee.Repo.transaction(fn -> Palee.Repo.rollback(:refused) end)
    {:ok, _space} = SpaceDirectory.create(context, %{name: "Half C"})
    {:ok, %{}}
  end
end
