defmodule Palee.Repo.Migrations.JournalNudges do
  @moduledoc """
  ADR-1000: Journal and Feed up front.

    * `journal_nudge_settings` (account): «Υπενθυμίσεις Journal», how often
      (`often`, `few`, `never`). No row means `few`.
    * `journal_nudges` (account): every Journal push and Feed card a person
      was given, one per channel and local day. It holds the caps (week one,
      two a week, day 7 and 14 of silence), the 14-day template rotation and
      the card's 3-day snooze after ✕.
    * `palee_weekly_themes` (platform): the Palee tier of the Feed, written
      by the Palee team: the week's theme and athlete of the week. The first
      eight weeks are seeded so the tier is never empty.
    * `palee_my_journal_activity(since, limit)`: the acting person's own Journal
      entries and posts (time and source), across every box. Club posts are
      tenant-scoped, so it is a definer function that reads only
      `app.user_id`'s rows.
    * Notification types `journal_nudge`, `journal_weekly_recap` and
      `community_first_post` (the guaranteed reply to a first post).
  """

  use Ecto.Migration

  @me "NULLIF(current_setting('app.user_id', true), '')::uuid"
  @types ~w(journal_nudge journal_weekly_recap community_first_post)

  def up do
    create table(:journal_nudge_settings, primary_key: false) do
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all),
        primary_key: true

      add :frequency, :text, null: false, default: "few"
      timestamps(type: :utc_datetime_usec)
    end

    create constraint(:journal_nudge_settings, :journal_nudge_settings_frequency_check,
             check: "frequency IN ('often', 'few', 'never')"
           )

    create table(:journal_nudges, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :channel, :text, null: false
      add :kind, :text, null: false
      add :template, :text
      add :local_date, :date, null: false
      add :dismissed_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create constraint(:journal_nudges, :journal_nudges_channel_check,
             check: "channel IN ('push', 'card')"
           )

    create unique_index(:journal_nudges, [:user_id, :channel, :local_date])

    for table <- ~w(journal_nudge_settings journal_nudges) do
      execute("""
      CREATE POLICY #{table}_owner_policy ON #{table}
      USING (user_id = #{@me})
      WITH CHECK (user_id = #{@me})
      """)

      execute("ALTER TABLE #{table} ENABLE ROW LEVEL SECURITY")
      execute("ALTER TABLE #{table} FORCE ROW LEVEL SECURITY")
    end

    create table(:palee_weekly_themes, primary_key: false) do
      add :id, :binary_id, primary_key: true
      # The Monday the theme starts.
      add :starts_on, :date, null: false
      # Text by locale, e.g. %{"el" => …, "en" => …}.
      add :title, :map, null: false
      add :prompt, :map, null: false
      add :athlete_user_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :athlete_story, :map
      add :created_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:palee_weekly_themes, [:starts_on])

    create constraint(:palee_weekly_themes, :palee_weekly_themes_monday_check,
             check: "extract(isodow FROM starts_on) = 1"
           )

    execute("""
    CREATE FUNCTION palee_my_journal_activity(p_since timestamptz, p_limit integer)
    RETURNS TABLE (at timestamptz, source text)
    LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp
    AS $$
      WITH me AS (SELECT #{@me} AS id)
      SELECT a.at, a.source FROM (
        SELECT n.inserted_at AS at, 'note' AS source FROM public.journal_notes n, me
          WHERE n.user_id = me.id AND n.deleted_at IS NULL AND n.inserted_at >= p_since
        UNION ALL
        SELECT c.inserted_at, 'check_in' FROM public.wellbeing_check_ins c, me
          WHERE c.user_id = me.id AND c.deleted_at IS NULL AND c.inserted_at >= p_since
        UNION ALL
        SELECT t.inserted_at, 'training_log' FROM public.training_log_entries t, me
          WHERE t.user_id = me.id AND t.voided_at IS NULL AND t.inserted_at >= p_since
        UNION ALL
        SELECT e.completed_at_utc, 'execution' FROM public.workout_executions e, me
          WHERE e.user_id = me.id AND e.status = 'completed' AND e.completed_at_utc >= p_since
        UNION ALL
        SELECT w.inserted_at, 'wellness' FROM public.wellness_entries w, me
          WHERE w.user_id = me.id AND w.deleted_at IS NULL AND w.inserted_at >= p_since
        UNION ALL
        SELECT g.inserted_at, 'craving' FROM public.craving_entries g, me
          WHERE g.user_id = me.id AND g.deleted_at IS NULL AND g.inserted_at >= p_since
        UNION ALL
        SELECT r.updated_at, 'pr' FROM public.user_pr_records r, me
          WHERE r.user_id = me.id AND r.updated_at >= p_since
        UNION ALL
        SELECT p.inserted_at, 'post' FROM public.community_posts p, me
          WHERE p.author_id = me.id AND p.deleted_at IS NULL AND p.inserted_at >= p_since
        UNION ALL
        SELECT q.inserted_at, 'post' FROM public.community_profile_posts q, me
          WHERE q.user_id = me.id AND q.deleted_at IS NULL AND q.inserted_at >= p_since
      ) a
      ORDER BY a.at DESC
      LIMIT p_limit
    $$
    """)

    execute("""
    CREATE FUNCTION palee_my_post_count()
    RETURNS bigint
    LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp
    AS $$
      SELECT
        (SELECT count(*) FROM public.community_posts p WHERE p.author_id = #{@me})
        + (SELECT count(*) FROM public.community_profile_posts q WHERE q.user_id = #{@me})
    $$
    """)

    seed_themes()
    rewrite_notification_types(&Enum.uniq(&1 ++ @types))
  end

  def down do
    execute(
      "DELETE FROM notifications WHERE type IN (#{Enum.map_join(@types, ", ", &"'#{&1}'")})"
    )

    rewrite_notification_types(&(&1 -- @types))
    execute("DROP FUNCTION IF EXISTS palee_my_post_count()")
    execute("DROP FUNCTION IF EXISTS palee_my_journal_activity(timestamptz, integer)")
    drop table(:palee_weekly_themes)
    drop table(:journal_nudges)
    drop table(:journal_nudge_settings)
  end

  # «Η ομάδα Palee ανεβάζει τα πρώτα θέματα» (ANR 2026-12-03): eight weeks
  # from the Monday of this week, so the Palee tier is never empty.
  @themes [
    {"Το πιο δύσκολο WOD σου", "Your hardest WOD",
     "Ποιο ήταν και τι σε βοήθησε να το τελειώσεις;",
     "Which one was it, and what got you through it?"},
    {"Η πρώτη σου φορά", "Your first time",
     "Πρώτο pull-up, πρώτο double under, πρώτο box. Πες μας την ιστορία.",
     "First pull-up, first double under, first box. Tell us the story."},
    {"Το αγαπημένο σου WOD", "Your favourite WOD", "Ποιο WOD θα έκανες ξανά και ξανά, και γιατί;",
     "Which WOD would you do again and again, and why?"},
    {"Ένα μικρό PR", "A small PR",
     "Δεν χρειάζεται να είναι ρεκόρ ζωής. Τι έκανες καλύτερα αυτή την εβδομάδα;",
     "It doesn't have to be a lifetime best. What did you do better this week?"},
    {"Ο partner σου", "Your partner",
     "Ποιος σε σπρώχνει να συνεχίσεις; Κάνε του tag και πες του ευχαριστώ.",
     "Who keeps you going? Tag them and say thanks."},
    {"Η ανάκαμψη", "Recovery",
     "Ύπνος, φαγητό, stretching. Τι σε κρατά φρέσκο για την επόμενη προπόνηση;",
     "Sleep, food, stretching. What keeps you fresh for the next session?"},
    {"Πριν και μετά", "Before and after", "Πού ήσουν πριν ένα χρόνο και πού είσαι τώρα;",
     "Where were you a year ago, and where are you now?"},
    {"Ο επόμενος στόχος", "Your next goal",
     "Γράψε τον στόχο σου εδώ. Σε έναν μήνα θα δούμε μαζί πού έφτασες.",
     "Write your goal here. In a month we'll look at how far you got."}
  ]

  defp seed_themes do
    flush()
    today = Date.utc_today()
    monday = Date.add(today, 1 - Date.day_of_week(today))
    now = DateTime.utc_now()

    rows =
      @themes
      |> Enum.with_index()
      |> Enum.map(fn {{title_el, title_en, prompt_el, prompt_en}, index} ->
        %{
          id: Ecto.UUID.bingenerate(),
          starts_on: Date.add(monday, 7 * index),
          title: %{"el" => title_el, "en" => title_en},
          prompt: %{"el" => prompt_el, "en" => prompt_en},
          inserted_at: now,
          updated_at: now
        }
      end)

    repo().insert_all("palee_weekly_themes", rows, on_conflict: :nothing)
  end

  defp rewrite_notification_types(change) do
    flush()

    %{rows: [[definition]]} =
      repo().query!("""
      SELECT pg_get_constraintdef(oid) FROM pg_constraint
      WHERE conname = 'notifications_type_check' AND conrelid = 'notifications'::regclass
      """)

    types =
      ~r/'([a-z0-9_]+)'/
      |> Regex.scan(definition)
      |> Enum.map(fn [_match, type] -> type end)
      |> change.()

    execute("ALTER TABLE notifications DROP CONSTRAINT notifications_type_check")

    execute(
      "ALTER TABLE notifications ADD CONSTRAINT notifications_type_check CHECK (type IN (#{Enum.map_join(types, ", ", &"'#{&1}'")}))"
    )
  end
end
