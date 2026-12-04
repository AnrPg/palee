defmodule Palee.Application.JournalNotes do
  @moduledoc """
  Σημείωση (ADR-139 §8, ADR-140): the member's own notes, written from
  Νέα καταχώρηση. Like a check-in, a note may name the gym it was written in
  (`organization_slug`), which gives it provenance and the member's `note`
  default rung; without a gym it is personal and private. Runs in the
  owner's scope.

  ADR-1040: a note may tag people. Tags here only link (a note is private by
  default; the people hear of it once it is shared to the Feed as a post).
  """

  alias Palee.Application.{BroadcastUserSync, Mentions}
  alias Palee.{Journal, Organizations}

  def create(%{user_id: user_id, account: account} = context, params, now \\ DateTime.utc_now()) do
    with {:ok, organization_id} <- provenance(account, params),
         {:ok, plan} <-
           Mentions.prepare(mention_scope(context), "journal_note", nil, body(params)) do
      context
      |> Journal.with_context(fn -> Journal.write_note(user_id, organization_id, params, now) end)
      |> commit_mentions(context, plan)
      |> broadcast(user_id, "note_written")
    end
  end

  def update(%{user_id: user_id} = context, id, params) do
    with {:ok, plan} <- prepare_edit(context, id, params) do
      context
      |> Journal.with_context(fn ->
        Journal.update_note(id, user_id, params, param(params, "lock_version"))
      end)
      |> commit_mentions(context, plan)
      |> broadcast(user_id, "note_updated")
    end
  end

  def delete(%{user_id: user_id} = context, id) do
    context
    |> Journal.with_context(fn -> Journal.delete_note(id, user_id) end)
    |> broadcast(user_id, "note_deleted")
    |> case do
      {:ok, note} -> Mentions.forget(mention_scope(context), "journal_note", note.id)
      error -> error
    end
  end

  @doc "A note as the app shows it: with what each @token in its body stands for."
  def with_mentions(notes) when is_list(notes) do
    mentions = Mentions.present("journal_note", notes)
    Enum.map(notes, &Map.put(&1, :mentions, Map.get(mentions, &1.id, [])))
  end

  # A note's tags are the person's own (no box), whatever gym it names.
  defp mention_scope(%{user_id: user_id}), do: %{user_id: user_id}

  defp prepare_edit(context, id, params) do
    case body(params) do
      nil ->
        {:ok, nil}

      body ->
        with {:ok, id} <- Ecto.UUID.cast(id) |> ok_or_not_found(),
             do: Mentions.prepare(mention_scope(context), "journal_note", id, body)
    end
  end

  defp ok_or_not_found(:error), do: {:error, :not_found}
  defp ok_or_not_found(ok), do: ok

  defp commit_mentions({:ok, note}, context, plan) do
    if plan, do: :ok = Mentions.commit(mention_scope(context), plan, note.id)
    [note] = with_mentions([note])
    {:ok, note}
  end

  defp commit_mentions(error, _context, _plan), do: error

  defp body(params), do: param(params, "body")

  defp provenance(account, params) do
    case param(params, "organization_slug") do
      slug when is_binary(slug) and slug != "" ->
        case Organizations.resolve_tenant_context(account, slug) do
          {:ok, tenant} -> {:ok, tenant.organization_id}
          {:error, _reason} -> {:error, :note_organization_unavailable}
        end

      _personal ->
        {:ok, nil}
    end
  end

  defp broadcast({:ok, note} = ok, user_id, reason) do
    BroadcastUserSync.for_user(user_id, ["my_journal"],
      reason: reason,
      payload: %{note_id: note.id}
    )

    ok
  end

  defp broadcast(error, _user_id, _reason), do: error

  defp param(params, key), do: Map.get(params, key, Map.get(params, String.to_existing_atom(key)))
end
