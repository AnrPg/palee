defmodule Palee.Repo.Migrations.PersonTaggedPosts do
  @moduledoc """
  ADR-1040: «Με αναφέρουν» on a profile's posts. The posts (club and
  profile) a person is tagged in and did not untag, newest tag first. Only
  ids leave the function; the app then shows each post only to a viewer who
  may already read it, so nothing new is revealed.
  """

  use Ecto.Migration

  def up do
    execute("""
    CREATE FUNCTION palee_person_tagged_posts(p_person uuid, p_before timestamptz, p_limit integer)
    RETURNS TABLE (source_kind text, source_id uuid, tagged_at timestamptz)
    LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp
    AS $$
      SELECT m.source_kind, m.source_id, max(m.inserted_at)
      FROM public.mentions m
      WHERE m.target_id = p_person
        AND m.removed_at IS NULL
        AND m.source_kind IN ('club_post', 'profile_post')
        AND (p_before IS NULL OR m.inserted_at < p_before)
      GROUP BY m.source_kind, m.source_id
      ORDER BY max(m.inserted_at) DESC
      LIMIT LEAST(GREATEST(p_limit, 1), 100)
    $$
    """)
  end

  def down do
    execute("DROP FUNCTION IF EXISTS palee_person_tagged_posts(uuid, timestamptz, integer)")
  end
end
