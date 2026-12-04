defmodule Palee.Infrastructure.Mentions.EctoMentionStore do
  @moduledoc "Ecto adapter of `Palee.Mentions.Ports.MentionStore` (ADR-1040)."

  @behaviour Palee.Mentions.Ports.MentionStore

  import Ecto.Query

  alias Palee.Mentions.{Mention, PlatformSetting}
  alias Palee.Repo

  @impl true
  def list_for_source(source_kind, source_id) do
    Mention
    |> where([m], m.source_kind == ^source_kind and m.source_id == ^source_id)
    |> order_by([m], asc: m.inserted_at, asc: m.id)
    |> Repo.all()
  end

  @impl true
  def insert(attrs), do: attrs |> Mention.changeset() |> Repo.insert()

  @impl true
  def delete_ids([]), do: :ok

  def delete_ids(ids) do
    _ = Mention |> where([m], m.id in ^ids) |> Repo.delete_all()
    :ok
  end

  @impl true
  def delete_for_source(source_kind, source_id) do
    {_count, rows} =
      Mention
      |> where([m], m.source_kind == ^source_kind and m.source_id == ^source_id)
      |> select([m], m)
      |> Repo.delete_all()

    rows
  end

  @impl true
  def mine_in_source(user_id, source_kind, source_id) do
    Mention
    |> where([m], m.source_kind == ^source_kind and m.source_id == ^source_id)
    |> where([m], m.target_id == ^user_id and is_nil(m.removed_at))
    |> select([m], m.id)
    |> Repo.all()
  end

  @impl true
  def tags_of_since(user_id, kinds, since) do
    Mention
    |> where([m], m.target_id == ^user_id and is_nil(m.removed_at))
    |> where([m], m.source_kind in ^kinds and not is_nil(m.organization_id))
    |> where([m], m.inserted_at >= ^since)
    |> select([m], %{
      source_kind: m.source_kind,
      source_id: m.source_id,
      organization_id: m.organization_id
    })
    |> Repo.all()
  end

  @impl true
  def tagged_posts(person_id, before, limit) do
    %{rows: rows} =
      Repo.query!(
        "SELECT source_kind, source_id, tagged_at FROM palee_person_tagged_posts($1, $2, $3)",
        [Ecto.UUID.dump!(person_id), before, limit]
      )

    Enum.map(rows, fn [kind, id, at] ->
      %{source_kind: kind, source_id: Ecto.UUID.load!(id), tagged_at: at}
    end)
  end

  @impl true
  def untag(mention_id) do
    case Repo.query!("SELECT source_kind, source_id, organization_id FROM palee_untag_me($1)", [
           Ecto.UUID.dump!(mention_id)
         ]) do
      %{rows: [[kind, source_id, organization_id]]} ->
        %{
          source_kind: kind,
          source_id: Ecto.UUID.load!(source_id),
          organization_id: organization_id && Ecto.UUID.load!(organization_id)
        }

      %{rows: []} ->
        nil
    end
  end

  @impl true
  def removed_tokens(_source_kind, []), do: %{}

  def removed_tokens(source_kind, source_ids) do
    %{rows: rows} =
      Repo.query!("SELECT source_id, tag FROM palee_removed_mention_tokens($1, $2::uuid[])", [
        source_kind,
        Enum.map(source_ids, &Ecto.UUID.dump!/1)
      ])

    Enum.reduce(rows, %{}, fn [source_id, token], acc ->
      Map.update(acc, Ecto.UUID.load!(source_id), MapSet.new([token]), &MapSet.put(&1, token))
    end)
  end

  @impl true
  def admitting([]), do: []

  def admitting(ids) do
    %{rows: rows} =
      Repo.query!("SELECT palee_mention_admitting($1::uuid[])", [
        Enum.map(ids, &Ecto.UUID.dump!/1)
      ])

    Enum.map(rows, fn [id] -> Ecto.UUID.load!(id) end)
  end

  @impl true
  def all_written_since(author_id, since) do
    Mention
    |> where([m], m.author_id == ^author_id and m.special == "all" and m.inserted_at >= ^since)
    |> select([m], {count(m.id), max(m.inserted_at)})
    |> Repo.one()
    |> case do
      {count, latest} -> {count, latest}
      nil -> {0, nil}
    end
  end

  @impl true
  def mentions_of_me(user_id, source_kinds, before, limit) do
    Mention
    |> where([m], m.target_id == ^user_id and is_nil(m.removed_at))
    |> where([m], m.source_kind in ^source_kinds)
    |> then(fn query ->
      if before, do: where(query, [m], m.inserted_at < ^before), else: query
    end)
    |> order_by([m], desc: m.inserted_at, desc: m.id)
    |> limit(^limit)
    |> Repo.all()
  end

  @impl true
  def get_platform_setting, do: Repo.one(from(s in PlatformSetting, where: s.singleton))

  @impl true
  def put_platform_setting(attrs) do
    (get_platform_setting() || %PlatformSetting{})
    |> PlatformSetting.changeset(attrs)
    |> Repo.insert_or_update()
  end
end
