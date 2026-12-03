defmodule Palee.Infrastructure.Journal.EctoNudgeStore do
  @moduledoc """
  Postgres adapter of `Journal.Ports.NudgeStore` (ADR-1000). Personal calls
  run in the person's session (owner-only RLS); the activity and post count
  come from definer functions that read only `app.user_id`'s own rows.
  """

  @behaviour Palee.Journal.Ports.NudgeStore

  import Ecto.Query

  alias Palee.Identity.User
  alias Palee.Journal.{Note, Nudge, NudgeSetting, WeeklyTheme}
  alias Palee.Journal.Domain.NudgePolicy
  alias Palee.Repo
  alias Palee.TimeZones.ZonedTime

  @impl true
  def frequency(user_id) do
    NudgeSetting
    |> where([s], s.user_id == ^user_id)
    |> select([s], s.frequency)
    |> Repo.one()
    |> Kernel.||(NudgePolicy.default_frequency())
  end

  @impl true
  def put_frequency(user_id, frequency) do
    %NudgeSetting{}
    |> NudgeSetting.changeset(%{user_id: user_id, frequency: frequency})
    |> Repo.insert(
      on_conflict: {:replace, [:frequency, :updated_at]},
      conflict_target: :user_id
    )
    |> case do
      {:ok, setting} -> {:ok, setting.frequency}
      error -> error
    end
  end

  @impl true
  def list_nudges(user_id, %Date{} = since) do
    Nudge
    |> where([n], n.user_id == ^user_id and n.local_date >= ^since)
    |> order_by([n], desc: n.local_date, asc: n.channel)
    |> Repo.all()
    |> Enum.map(&view/1)
  end

  @impl true
  def record_push(attrs) do
    %Nudge{}
    |> Nudge.changeset(Map.put(attrs, :channel, "push"))
    |> Repo.insert()
    |> case do
      {:ok, nudge} ->
        {:ok, view(nudge)}

      {:error, %Ecto.Changeset{errors: errors} = changeset} ->
        if Keyword.has_key?(errors, :user_id) or Keyword.has_key?(errors, :local_date),
          do: {:error, :already_sent},
          else: {:error, changeset}
    end
  end

  # Today's card slot: the first card of the day inserts it; a later one
  # (a class or PR taking over) replaces its kind, unless it was closed.
  @impl true
  def put_card(user_id, %Date{} = day, kind, template) do
    %Nudge{}
    |> Nudge.changeset(%{
      user_id: user_id,
      channel: "card",
      kind: kind,
      template: template,
      local_date: day
    })
    |> Repo.insert(
      on_conflict:
        from(n in Nudge,
          where: is_nil(n.dismissed_at),
          update: [set: [kind: ^kind, template: ^template]]
        ),
      conflict_target: [:user_id, :channel, :local_date]
    )
    |> case do
      {:ok, _nudge} -> :ok
      error -> error
    end
  end

  @impl true
  def dismiss_card(user_id, %Date{} = day, %DateTime{} = now) do
    Nudge
    |> where([n], n.user_id == ^user_id and n.channel == "card" and n.local_date == ^day)
    |> where([n], is_nil(n.dismissed_at))
    |> Repo.update_all(set: [dismissed_at: now])

    :ok
  end

  @impl true
  def activity(%DateTime{} = since, limit) do
    %{rows: rows} =
      Repo.query!("SELECT at, source FROM palee_my_journal_activity($1, $2)", [since, limit])

    Enum.map(rows, fn [at, source] -> %{at: utc(at), source: source} end)
  end

  @impl true
  def post_count do
    %{rows: [[count]]} = Repo.query!("SELECT palee_my_post_count()")
    count
  end

  @impl true
  def notes_between(user_id, %DateTime{} = from, %DateTime{} = to, limit) do
    Note
    |> where([n], n.user_id == ^user_id and is_nil(n.deleted_at))
    |> where([n], n.written_at >= ^from and n.written_at < ^to)
    |> order_by([n], desc: n.written_at)
    |> limit(^limit)
    |> select([n], %{
      id: n.id,
      topic: n.topic,
      body: n.body,
      feel: n.feel,
      written_at: n.written_at
    })
    |> Repo.all()
  end

  # «Η Ελένη και ο Νίκος έγραψαν»: people the person follows who shared a
  # profile post lately (their audience lets the follower read it).
  @impl true
  def recent_poster_names(user_id, %DateTime{} = since, limit) do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT u.display_nickname, max(p.inserted_at) AS last_post
        FROM community_follows f
        JOIN community_profile_posts p
          ON p.user_id = f.target_id AND p.deleted_at IS NULL AND p.inserted_at >= $2
        JOIN users u ON u.id = f.target_id
        WHERE f.user_id = $1 AND f.target_type = 'user' AND f.status = 'active'
          AND u.display_nickname IS NOT NULL AND u.display_nickname <> ''
        GROUP BY u.display_nickname
        ORDER BY last_post DESC
        LIMIT $3
        """,
        [Ecto.UUID.dump!(user_id), since, limit]
      )

    Enum.map(rows, &hd/1)
  end

  # Members and athletes whose local hour (their zone, or the platform's)
  # is `hour` at `now`, by id, keyset-paged. Demo and box-held accounts
  # have no inbox of their own.
  @impl true
  def users_at_local_hour(hour, %DateTime{} = now, after_id, limit) do
    zone = ZonedTime.default_zone()
    at = DateTime.to_naive(now)

    User
    |> where([u], u.role in [:member, :athlete])
    |> where([u], is_nil(u.demo_organization_id) and is_nil(u.held_by_organization_id))
    |> where(
      [u],
      fragment(
        "extract(hour FROM (?::timestamp AT TIME ZONE 'UTC' AT TIME ZONE COALESCE(?, ?)))::integer",
        ^at,
        u.time_zone,
        ^zone
      ) == ^hour
    )
    |> after_id(after_id)
    |> order_by([u], asc: u.id)
    |> limit(^limit)
    |> select([u], %{
      id: u.id,
      time_zone: u.time_zone,
      inserted_at: u.inserted_at,
      locale: u.preferred_locale
    })
    |> Repo.all()
  end

  defp after_id(query, nil), do: query
  defp after_id(query, id), do: where(query, [u], u.id > ^id)

  @impl true
  def theme_for(%Date{} = day) do
    WeeklyTheme
    |> where([t], t.starts_on <= ^day and t.starts_on > ^Date.add(day, -7))
    |> order_by([t], desc: t.starts_on)
    |> limit(1)
    |> Repo.one()
  end

  @impl true
  def list_themes(%Date{} = from, limit) do
    WeeklyTheme
    |> where([t], t.starts_on >= ^from)
    |> order_by([t], asc: t.starts_on)
    |> limit(^limit)
    |> Repo.all()
  end

  @impl true
  def put_theme(attrs) do
    starts_on = attrs[:starts_on] || attrs["starts_on"]

    (starts_on && cast_date(starts_on) &&
       Repo.get_by(WeeklyTheme, starts_on: cast_date(starts_on)))
    |> Kernel.||(%WeeklyTheme{})
    |> WeeklyTheme.changeset(attrs)
    |> Repo.insert_or_update()
  end

  @impl true
  def delete_theme(id) do
    case WeeklyTheme |> where([t], t.id == ^id) |> Repo.delete_all() do
      {1, _rows} -> :ok
      _none -> {:error, :not_found}
    end
  end

  defp cast_date(%Date{} = date), do: date

  defp cast_date(value) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> date
      _invalid -> nil
    end
  end

  defp cast_date(_value), do: nil

  defp view(%Nudge{} = nudge),
    do:
      Map.take(nudge, [:id, :channel, :kind, :template, :local_date, :dismissed_at, :inserted_at])

  defp utc(%DateTime{} = at), do: at
  defp utc(%NaiveDateTime{} = at), do: DateTime.from_naive!(at, "Etc/UTC")
end
