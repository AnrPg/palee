defmodule Palee.Repo.Migrations.ShowMemberCount do
  @moduledoc """
  ADR-890: a business chooses whether visitors see how many clients it has.

  * `organization_settings.show_member_count`: off by default, so no count
    is public until the owner or an admin turns it on.
  * `palee_public_member_counts/1`: the one way a count leaves the database
    for visitors. It answers only for published, live businesses that turned
    the setting on, so a count can never leak through a caller that forgot
    to check it. A box counts its box members; an independent coach counts
    every client (box members and online athletes). Mock people of a demo
    business are never counted.
  """

  use Ecto.Migration

  def up do
    alter table(:organization_settings) do
      add :show_member_count, :boolean, null: false, default: false
    end

    execute("""
    CREATE FUNCTION palee_public_member_counts(org_ids uuid[])
     RETURNS TABLE(organization_id uuid, member_count bigint)
     LANGUAGE sql
     STABLE SECURITY DEFINER
     SET search_path TO 'public', 'pg_temp'
    AS $function$
      SELECT o.id,
             (SELECT count(*)
              FROM public.organization_memberships om
              JOIN public.users u ON u.id = om.user_id
              WHERE om.organization_id = o.id
                AND om.status = 'active'
                AND u.demo_organization_id IS NULL
                AND om.roles::text[] &&
                    CASE o.provider_kind
                      WHEN 'coach' THEN ARRAY['member', 'athlete']
                      ELSE ARRAY['member']
                    END)
      FROM public.organizations o
      JOIN public.organization_public_profiles p ON p.organization_id = o.id
      JOIN public.organization_settings s ON s.organization_id = o.id
      WHERE o.id = ANY (org_ids)
        AND o.status = 'active' AND o.activation = 'active'
        AND p.published_at IS NOT NULL
        AND s.show_member_count
    $function$
    """)
  end

  def down do
    execute("DROP FUNCTION IF EXISTS palee_public_member_counts(uuid[])")

    alter table(:organization_settings) do
      remove :show_member_count
    end
  end
end
