defmodule Palee.Repo.Migrations.CreateMentions do
  @moduledoc """
  ADR-1040: @mentions.

    * `mentions`: one row per token in a text (a person, a box or coach, or a
      group tag). A box's texts (club posts and comments, events, group
      chats, staff notes) keep the box's `organization_id` and its tenant
      policy; a person's texts (profile posts and comments, bio, Journal
      notes) have none and belong to their author. The tagged person reads
      their own rows wherever they are and removes them («Αφαίρεση tag»)
      through `palee_untag_me(id)`, which changes nothing else.
    * `palee_removed_mention_tokens(kind, ids)`: which tokens of these texts
      their person removed, for anyone who reads the texts (the token then
      shows as plain text). Says nothing else about the rows.
    * `palee_mention_admitting(ids)`: which of these people admit a tag from
      the session's person (not blocked either way, and their «Ποιος μπορεί
      να με κάνει tag» lets them through).
    * `mention_platform_settings`: the Palee team's limits (tags per text,
      `@all` per person per day, tag notifications per person per hour).
    * `community_social_settings.mention_policy`: «Ποιος μπορεί να με κάνει
      tag» (`everyone`, `following`, `nobody`).
    * `community_clubs.guest_mentions`: whether people outside the club may
      be tagged in it (on by default).
    * `community_profile_cards.bio` holds up to 900 characters: «Λίγα
      λόγια» stays 150 as read, but each @mention token is stored as ~41.
    * Notification type `mentioned`.
  """

  use Ecto.Migration

  @me "NULLIF(current_setting('app.user_id', true), '')::uuid"
  @org "NULLIF(current_setting('app.organization_id', true), '')::uuid"
  @types ~w(mentioned)

  def up do
    alter table(:community_social_settings) do
      add :mention_policy, :text, null: false, default: "everyone"
    end

    create constraint(:community_social_settings, :community_social_settings_mention_policy_check,
             check: "mention_policy IN ('everyone', 'following', 'nobody')"
           )

    create table(:mentions, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :source_kind, :text, null: false
      add :source_id, :binary_id, null: false
      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all)
      # The author (`user_id`, as every personal table names its owner).
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      # The token as written in the text, e.g. `@[u:<id>]`.
      add :tag, :text, null: false
      add :target_kind, :text, null: false
      add :target_id, :binary_id
      add :special, :text
      add :class_id, :binary_id
      add :removed_at, :utc_datetime_usec
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create constraint(:mentions, :mentions_source_kind_check,
             check:
               "source_kind IN ('club_post', 'club_comment', 'profile_post', 'profile_comment', 'event', 'bio', 'journal_note', 'group_message', 'staff_message', 'staff_note')"
           )

    create constraint(:mentions, :mentions_target_check,
             check: """
             (target_kind IN ('user', 'organization') AND target_id IS NOT NULL AND special IS NULL)
             OR (target_kind = 'special' AND target_id IS NULL
                 AND special IN ('all', 'coaches', 'staff', 'class')
                 AND (special = 'class') = (class_id IS NOT NULL))
             """
           )

    create constraint(:mentions, :mentions_tag_length_check,
             check: "char_length(tag) BETWEEN 3 AND 64"
           )

    create unique_index(:mentions, [:source_kind, :source_id, :tag])
    create index(:mentions, [:target_id, :inserted_at], where: "target_id IS NOT NULL")
    create index(:mentions, [:user_id, :special, :inserted_at])
    create index(:mentions, [:organization_id])

    execute("""
    CREATE POLICY mentions_org_policy ON mentions
    FOR ALL USING (organization_id IS NOT NULL AND organization_id = #{@org})
    WITH CHECK (organization_id IS NOT NULL AND organization_id = #{@org})
    """)

    execute("""
    CREATE POLICY mentions_author_policy ON mentions
    FOR ALL USING (user_id = #{@me})
    WITH CHECK (user_id = #{@me} AND (organization_id IS NULL OR organization_id = #{@org}))
    """)

    execute("""
    CREATE POLICY mentions_target_read_policy ON mentions
    FOR SELECT USING (target_id = #{@me})
    """)

    execute("ALTER TABLE mentions ENABLE ROW LEVEL SECURITY")
    execute("ALTER TABLE mentions FORCE ROW LEVEL SECURITY")

    execute("""
    CREATE FUNCTION palee_removed_mention_tokens(p_source_kind text, p_source_ids uuid[])
    RETURNS TABLE (source_id uuid, tag text)
    LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp
    AS $$
      SELECT m.source_id, m.tag FROM public.mentions m
      WHERE m.source_kind = p_source_kind
        AND m.source_id = ANY(p_source_ids)
        AND m.removed_at IS NOT NULL
    $$
    """)

    # «Αφαίρεση tag»: the tagged person marks only `removed_at` of their own
    # row, wherever the text is; nothing else of the row changes.
    execute("""
    CREATE FUNCTION palee_untag_me(p_mention_id uuid)
    RETURNS TABLE (source_kind text, source_id uuid, organization_id uuid)
    LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = public, pg_temp
    AS $$
      UPDATE public.mentions m SET removed_at = COALESCE(m.removed_at, now())
      WHERE m.id = p_mention_id AND m.target_id = #{@me}
      RETURNING m.source_kind, m.source_id, m.organization_id
    $$
    """)

    # Of these people, those who admit a tag from the session's person
    # («Ποιος μπορεί να με κάνει tag»), never someone blocked either way.
    # Answers only yes or no per person; no setting or follow is read out.
    execute("""
    CREATE FUNCTION palee_mention_admitting(p_targets uuid[])
    RETURNS SETOF uuid
    LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp
    AS $$
      WITH me AS (SELECT #{@me} AS id)
      SELECT t.id FROM unnest(p_targets) AS t(id), me
      WHERE me.id IS NOT NULL
        AND NOT EXISTS (
          SELECT 1 FROM community_user_blocks b
          WHERE (b.user_id = me.id AND b.blocked_user_id = t.id)
             OR (b.user_id = t.id AND b.blocked_user_id = me.id))
        AND (
          t.id = me.id
          OR COALESCE((SELECT s.mention_policy FROM community_social_settings s
                       WHERE s.user_id = t.id), 'everyone') = 'everyone'
          OR (COALESCE((SELECT s.mention_policy FROM community_social_settings s
                        WHERE s.user_id = t.id), 'everyone') = 'following'
              AND EXISTS (
                SELECT 1 FROM community_follows f
                WHERE f.user_id = t.id AND f.target_type = 'user'
                  AND f.target_id = me.id AND f.status = 'active')))
    $$
    """)

    create table(:mention_platform_settings, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :singleton, :boolean, null: false, default: true
      add :max_per_text, :integer, null: false, default: 10
      add :all_daily_limit, :integer, null: false, default: 3
      add :hourly_notifications, :integer, null: false, default: 30
      add :updated_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:mention_platform_settings, [:singleton])

    create constraint(:mention_platform_settings, :mention_platform_settings_singleton_check,
             check: "singleton"
           )

    create constraint(:mention_platform_settings, :mention_platform_settings_limits_check,
             check:
               "max_per_text BETWEEN 1 AND 100 AND all_daily_limit BETWEEN 0 AND 50 AND hourly_notifications BETWEEN 1 AND 1000"
           )

    alter table(:community_clubs) do
      add :guest_mentions, :boolean, null: false, default: true
    end

    alter table(:community_profile_cards) do
      modify :bio, :string, size: 900, from: {:string, size: 150}
    end

    rewrite_notification_types(&Enum.uniq(&1 ++ @types))
  end

  def down do
    execute(
      "DELETE FROM notifications WHERE type IN (#{Enum.map_join(@types, ", ", &"'#{&1}'")})"
    )

    rewrite_notification_types(&(&1 -- @types))

    execute(
      "UPDATE community_profile_cards SET bio = left(bio, 150) WHERE char_length(bio) > 150"
    )

    alter table(:community_profile_cards) do
      modify :bio, :string, size: 150, from: {:string, size: 900}
    end

    alter table(:community_clubs) do
      remove :guest_mentions
    end

    drop constraint(:community_social_settings, :community_social_settings_mention_policy_check)

    alter table(:community_social_settings) do
      remove :mention_policy
    end

    drop table(:mention_platform_settings)
    execute("DROP FUNCTION IF EXISTS palee_mention_admitting(uuid[])")
    execute("DROP FUNCTION IF EXISTS palee_untag_me(uuid)")
    execute("DROP FUNCTION IF EXISTS palee_removed_mention_tokens(text, uuid[])")
    drop table(:mentions)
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
