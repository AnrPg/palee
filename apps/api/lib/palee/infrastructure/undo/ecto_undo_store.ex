defmodule Palee.Infrastructure.Undo.EctoUndoStore do
  @moduledoc "ADR-860: undo rows in Postgres (RLS by tenant)."

  @behaviour Palee.Undo.Ports.UndoStore

  import Ecto.Query

  alias Palee.Repo
  alias Palee.Undo.Entry

  @impl true
  def insert(params) do
    params
    |> Entry.changeset()
    |> Repo.insert()
    |> case do
      {:ok, entry} -> {:ok, normalize(entry)}
      {:error, changeset} -> {:error, changeset}
    end
  end

  @impl true
  def record(actor_user_id, params, %DateTime{} = now) do
    Repo.transaction(fn ->
      _expired = prune(now)
      _discarded = discard_redos(actor_user_id)

      case insert(params) do
        {:ok, entry} -> entry
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @lock_timeout_ms 2_000

  @impl true
  def atomically(fun) when is_function(fun, 0) do
    Repo.transaction(fn ->
      # Another tab's run holds the row: wait a little, then answer busy.
      Repo.query!("SET LOCAL lock_timeout = '#{@lock_timeout_ms}ms'")

      case fun.() do
        {:ok, value} -> value
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @impl true
  def discard_stale(actor_user_id, %DateTime{} = before) do
    {count, _rows} =
      Entry
      |> where(
        [e],
        e.actor_user_id == ^actor_user_id and e.status in ["undoing", "redoing"] and
          e.changed_at < ^before
      )
      |> Repo.update_all(set: [status: "discarded", changed_at: DateTime.utc_now()])

    count
  end

  @impl true
  def recent(actor_user_id, %DateTime{} = since, limit) do
    Entry
    |> where([e], e.actor_user_id == ^actor_user_id and e.inserted_at > ^since)
    |> order_by([e], desc: e.inserted_at, desc: e.id)
    |> limit(^limit)
    |> Repo.all()
    |> Enum.map(&normalize/1)
  end

  @impl true
  def get(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> Entry |> Repo.get(uuid) |> normalize()
      :error -> nil
    end
  end

  # One UPDATE ... WHERE status = from: of two tabs undoing at once, one wins.
  @impl true
  def transition(actor_user_id, id, from, to, changes) when is_map(changes) do
    with {:ok, uuid} <- Ecto.UUID.cast(id) do
      sets =
        changes
        |> Map.take([:undo_args, :redo_args])
        |> Map.to_list()
        |> Keyword.merge(status: to, changed_at: DateTime.utc_now())

      Entry
      |> where([e], e.id == ^uuid and e.actor_user_id == ^actor_user_id and e.status == ^from)
      |> select([e], e)
      |> Repo.update_all(set: sets)
      |> case do
        {1, [entry]} -> normalize(entry)
        _none -> nil
      end
    else
      :error -> nil
    end
  end

  @impl true
  def discard_redos(actor_user_id) do
    {count, _rows} =
      Entry
      |> where([e], e.actor_user_id == ^actor_user_id and e.status == "undone")
      |> Repo.update_all(set: [status: "discarded", changed_at: DateTime.utc_now()])

    count
  end

  @impl true
  def prune(%DateTime{} = now) do
    {count, _rows} =
      Entry
      |> where([e], e.expires_at <= ^now)
      |> Repo.delete_all()

    count
  end

  @impl true
  def forget(organization_id, match)
      when is_binary(organization_id) and is_map(match) and map_size(match) > 0 do
    {count, _rows} =
      Entry
      |> where([e], e.organization_id == ^organization_id)
      |> where([e], fragment("? @> ?", e.subject, ^match))
      |> Repo.delete_all()

    count
  end

  defp normalize(nil), do: nil

  defp normalize(%Entry{} = entry) do
    entry
    |> Map.from_struct()
    |> Map.drop([:__meta__])
  end
end
