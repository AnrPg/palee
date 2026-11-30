defmodule Palee.Undo.Ports.UndoStore do
  @moduledoc "ADR-860: where undo rows live. Calls run in the tenant's session."

  @type entry :: map()

  @callback insert(map()) :: {:ok, entry()} | {:error, term()}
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
end
