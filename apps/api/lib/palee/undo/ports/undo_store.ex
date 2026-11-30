defmodule Palee.Undo.Ports.UndoStore do
  @moduledoc "ADR-860: where undo rows live. Calls run in the tenant's session."

  @type entry :: map()

  @callback insert(map()) :: {:ok, entry()} | {:error, term()}
  @doc "In one transaction: drops rows expired before `now`, discards the person's redos, inserts the row."
  @callback record(Ecto.UUID.t(), map(), DateTime.t()) :: {:ok, entry()} | {:error, term()}
  @doc "Discards the person's rows left `undoing`/`redoing` since before `before` (a run that died)."
  @callback discard_stale(Ecto.UUID.t(), DateTime.t()) :: non_neg_integer()
  @doc "The person's rows newer than `since`, newest first, at most `limit`."
  @callback recent(Ecto.UUID.t(), DateTime.t(), pos_integer()) :: [entry()]
  @callback get(Ecto.UUID.t()) :: entry() | nil
  @doc "Moves the person's row from `from` to `to` (with `changes`) atomically; nil when it was not in `from`."
  @callback transition(Ecto.UUID.t(), Ecto.UUID.t(), String.t(), String.t(), map()) ::
              entry() | nil
  @doc "Marks the person's undone rows `discarded` (a newer action)."
  @callback discard_redos(Ecto.UUID.t()) :: non_neg_integer()
  @doc "Deletes rows that expired before `now`."
  @callback prune(DateTime.t()) :: non_neg_integer()
  @doc "Deletes every row of the tenant whose subject holds `match` (whoever's)."
  @callback forget(map()) :: non_neg_integer()
end
