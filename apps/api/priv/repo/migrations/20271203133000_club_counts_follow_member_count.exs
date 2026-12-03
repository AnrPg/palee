defmodule Palee.Repo.Migrations.ClubCountsFollowMemberCount do
  @moduledoc """
  ADR-990: a box that hides how many clients it has (ADR-890
  `show_member_count`) no longer leaks it through its clubs.

  * `palee_open_club_member_counts/1` answers only for open clubs whose box
    shows its member count, so no caller can leak a club's size by
    forgetting a check. A shown club with nobody in it answers 0, so «hidden»
    (absent) and «empty» (0) stay apart. Staff count their own clubs inside
    their gym's scope instead.
  * `palee_member_count_shown_ids/1`: which of the given businesses show
    their member count. Read by people who are not staff of the business
    (members, open club members from other boxes), who cannot read its
    settings row.
  """

  use Ecto.Migration

  def up do
    execute("""
    CREATE OR REPLACE FUNCTION palee_open_club_member_counts(club_ids uuid[])
    RETURNS TABLE (club_id uuid, member_count bigint)
    LANGUAGE sql
    STABLE
    SECURITY DEFINER
    SET search_path = public, pg_temp
    AS $$
      SELECT c.id, count(m.user_id)
      FROM public.community_clubs c
      JOIN public.organization_settings s
        ON s.organization_id = c.organization_id AND s.show_member_count
      LEFT JOIN public.community_club_memberships m
        ON m.club_id = c.id AND m.status = 'active'
      WHERE c.id = ANY(club_ids)
        AND c.kind = 'open' AND c.archived_at IS NULL
      GROUP BY c.id
    $$
    """)

    execute("""
    CREATE FUNCTION palee_member_count_shown_ids(org_ids uuid[])
    RETURNS SETOF uuid
    LANGUAGE sql
    STABLE
    SECURITY DEFINER
    SET search_path = public, pg_temp
    AS $$
      SELECT s.organization_id
      FROM public.organization_settings s
      WHERE s.organization_id = ANY(org_ids) AND s.show_member_count
    $$
    """)
  end

  def down do
    execute("DROP FUNCTION IF EXISTS palee_member_count_shown_ids(uuid[])")

    execute("""
    CREATE OR REPLACE FUNCTION palee_open_club_member_counts(club_ids uuid[])
    RETURNS TABLE (club_id uuid, member_count bigint)
    LANGUAGE sql
    STABLE
    SECURITY DEFINER
    SET search_path = public, pg_temp
    AS $$
      SELECT m.club_id, count(*)
      FROM public.community_club_memberships m
      JOIN public.community_clubs c ON c.id = m.club_id
      WHERE m.club_id = ANY(club_ids) AND m.status = 'active'
        AND c.kind = 'open' AND c.archived_at IS NULL
      GROUP BY m.club_id
    $$
    """)
  end
end
