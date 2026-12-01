defmodule Palee.Repo.Migrations.InterestsLevelsAndOthers do
  @moduledoc """
  ADR-950: «Τι κάνεις» with a level per discipline, no limit, and «Άλλο».

    * `account_interests.levels`: `%{discipline => level}`; the one `level`
      of ADR-183 becomes the level of each of the person's disciplines and
      the column goes. The 12-discipline limit goes too (ANR 2026-12-01).
    * `account_interest_others`: the names a person typed that the list does
      not have, with an optional group and a level. Personal rows: only the
      person reads and writes their own.
    * `workout_kind_candidates.interest_people` / `interest_group_votes`:
      how many people typed a name and which groups they chose. Counts only,
      never who (ADR-690 keeps no person in the queue).
    * `palee_interest_others_adopt(folded, target)`: once the Palee team
      decided a name as a discipline, every person's «Άλλο» with that name
      becomes the discipline. Only a decided name moves.
    * `palee_popular_disciplines(limit)`: discipline keys by how many people
      do them and how many published boxes offer them. Keys only, no counts.

  Functions pin only `search_path` (never an extension GUC: 42501 in prod).
  """

  use Ecto.Migration

  @levels ~w(beginner intermediate advanced)
  @groups ~w(strength functional gymnastics endurance mind_body combat dance aquatic outdoor recovery)
  @me "NULLIF(current_setting('app.user_id', true), '')::uuid"

  def up do
    alter table(:account_interests) do
      add :levels, :map, null: false, default: %{}
    end

    execute("""
    UPDATE account_interests i
    SET levels = COALESCE(
      (SELECT jsonb_object_agg(d, i.level) FROM unnest(i.disciplines) AS d), '{}'::jsonb)
    WHERE i.level IS NOT NULL
    """)

    create constraint(:account_interests, :account_interests_levels_check,
             check: "jsonb_typeof(levels) = 'object'"
           )

    drop constraint(:account_interests, :account_interests_disciplines_check)
    drop constraint(:account_interests, :account_interests_level_check)

    alter table(:account_interests) do
      remove :level
    end

    create table(:account_interest_others, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false

      add :position, :integer, null: false
      add :name, :text, null: false
      add :folded, :text, null: false
      add :group, :text
      add :level, :text

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:account_interest_others, [:user_id, :folded])
    create index(:account_interest_others, [:folded])

    create constraint(:account_interest_others, :account_interest_others_name_check,
             check: "char_length(name) BETWEEN 2 AND 40"
           )

    create constraint(:account_interest_others, :account_interest_others_level_check,
             check: "level IS NULL OR level IN (#{quoted(@levels)})"
           )

    create constraint(:account_interest_others, :account_interest_others_group_check,
             check: "\"group\" IS NULL OR \"group\" IN (#{quoted(@groups)})"
           )

    execute("""
    CREATE POLICY account_interest_others_owner_policy ON account_interest_others
    FOR ALL USING (user_id = #{@me}) WITH CHECK (user_id = #{@me})
    """)

    execute("ALTER TABLE account_interest_others ENABLE ROW LEVEL SECURITY")
    execute("ALTER TABLE account_interest_others FORCE ROW LEVEL SECURITY")

    alter table(:workout_kind_candidates) do
      add :interest_people, :integer, null: false, default: 0
      # %{"group" => number of people who chose it}
      add :interest_group_votes, :map, null: false, default: %{}
    end

    # The only path that writes other people's interests: a name the team
    # decided (adopted or aliased to `p_target`) becomes that discipline for
    # everyone who typed it. A discipline the person already has keeps its
    # own level.
    execute("""
    CREATE FUNCTION palee_interest_others_adopt(p_folded text, p_target text)
    RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
    DECLARE
      moved integer;
    BEGIN
      IF NOT EXISTS (
        SELECT 1 FROM workout_kind_candidates c
        WHERE c.folded = p_folded AND c.status IN ('adopted', 'aliased')
          AND c.decision ->> 'target' = p_target
      ) THEN
        RETURN 0;
      END IF;

      WITH taken AS (
        DELETE FROM account_interest_others o WHERE o.folded = p_folded
        RETURNING o.user_id, o.level
      ),
      merged AS (
        INSERT INTO account_interests AS i (user_id, disciplines, levels, inserted_at, updated_at)
        SELECT t.user_id, ARRAY[p_target]::varchar[],
          CASE WHEN t.level IS NULL THEN '{}'::jsonb ELSE jsonb_build_object(p_target, t.level) END,
          now(), now()
        FROM taken t
        ON CONFLICT (user_id) DO UPDATE SET
          disciplines = CASE WHEN p_target = ANY(i.disciplines) THEN i.disciplines
            ELSE array_append(i.disciplines, p_target::varchar) END,
          levels = EXCLUDED.levels || i.levels,
          updated_at = now()
        RETURNING 1
      )
      SELECT count(*) INTO moved FROM merged;

      RETURN moved;
    END
    $$
    """)

    execute("""
    CREATE FUNCTION palee_popular_disciplines(p_limit integer)
    RETURNS TABLE (key text)
    LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
      SELECT s.key FROM (
        SELECT d::text AS key, count(*) AS n
        FROM account_interests i, unnest(i.disciplines) AS d
        GROUP BY d
        UNION ALL
        SELECT d::text, count(*)
        FROM organization_public_profiles p, unnest(p.disciplines) AS d
        WHERE p.published_at IS NOT NULL
        GROUP BY d
      ) s
      GROUP BY s.key
      ORDER BY sum(s.n) DESC, s.key
      LIMIT LEAST(GREATEST(p_limit, 0), 50)
    $$
    """)
  end

  def down do
    execute("DROP FUNCTION IF EXISTS palee_popular_disciplines(integer)")
    execute("DROP FUNCTION IF EXISTS palee_interest_others_adopt(text, text)")

    alter table(:workout_kind_candidates) do
      remove :interest_group_votes
      remove :interest_people
    end

    drop table(:account_interest_others)

    alter table(:account_interests) do
      add :level, :string
    end

    # The most common level comes back as the one level.
    execute("""
    UPDATE account_interests i
    SET level = (SELECT v FROM jsonb_each_text(i.levels) AS e(k, v)
      GROUP BY v ORDER BY count(*) DESC, v LIMIT 1)
    """)

    execute("""
    UPDATE account_interests SET disciplines = disciplines[1:12]
    WHERE cardinality(disciplines) > 12
    """)

    drop constraint(:account_interests, :account_interests_levels_check)

    alter table(:account_interests) do
      remove :levels
    end

    create constraint(:account_interests, :account_interests_level_check,
             check: "level IS NULL OR level IN (#{quoted(@levels)})"
           )

    create constraint(:account_interests, :account_interests_disciplines_check,
             check: "cardinality(disciplines) <= 12"
           )
  end

  defp quoted(values), do: Enum.map_join(values, ", ", &"'#{&1}'")
end
