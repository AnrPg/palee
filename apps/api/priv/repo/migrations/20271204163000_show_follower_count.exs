defmodule Palee.Repo.Migrations.ShowFollowerCount do
  @moduledoc """
  ADR-1011: a business chooses, apart from its member count, whether visitors
  see how many people follow it.

  * `organization_settings.show_follower_count`: null until the owner or an
    admin sets it, and then it follows `show_member_count` (a discreet box
    hides its followers too, ANR 2026-12-04). Staff see the number on their
    own screens either way.
  * `palee_follower_count_shown_ids/1` (SECURITY DEFINER): which businesses
    show it, readable by anyone, so no caller depends on who may read the
    settings row.
  """

  use Ecto.Migration

  def up do
    alter table(:organization_settings) do
      add :show_follower_count, :boolean, null: true
    end

    execute("""
    CREATE FUNCTION palee_follower_count_shown_ids(org_ids uuid[])
    RETURNS SETOF uuid
    LANGUAGE sql
    STABLE
    SECURITY DEFINER
    SET search_path = public, pg_temp
    AS $$
      SELECT s.organization_id
      FROM public.organization_settings s
      WHERE s.organization_id = ANY(org_ids)
        AND COALESCE(s.show_follower_count, s.show_member_count)
    $$
    """)
  end

  def down do
    execute("DROP FUNCTION IF EXISTS palee_follower_count_shown_ids(uuid[])")

    alter table(:organization_settings) do
      remove :show_follower_count
    end
  end
end
