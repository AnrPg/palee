defmodule Palee.Repo.Migrations.CoachBadges do
  @moduledoc """
  ADR-871 (ANR 2026-11-30): the coach badges shown next to a person's name
  (people search, connections, profile, person card, posts and comments).

  `palee_coach_badges(people)` answers, for each of `people` who has one:

    * `independent` – they own an active independent coach's practice
      (`provider_kind = 'coach'`): «Ανεξάρτητος coach»;
    * `coach_at` – the published boxes they coach at: «Coach στο <box>».

  Memberships are read only by their owner or their box, so a definer
  answers; it gives no more than the box's public page and the coach's own
  practice already show.
  """

  use Ecto.Migration

  def up do
    execute("""
    CREATE FUNCTION palee_coach_badges(people uuid[])
    RETURNS TABLE (user_id uuid, independent boolean, coach_at text[])
    LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp
    AS $$
      SELECT m.user_id,
             bool_or(o.provider_kind = 'coach' AND 'owner' = ANY (m.roles)),
             COALESCE(
               array_agg(DISTINCT COALESCE(NULLIF(btrim(s.brand_name), ''), o.name)::text)
                 FILTER (WHERE o.provider_kind = 'gym' AND 'coach' = ANY (m.roles)
                         AND p.published_at IS NOT NULL),
               ARRAY[]::text[]
             )
      FROM public.organization_memberships m
      JOIN public.organizations o ON o.id = m.organization_id AND o.status = 'active'
      LEFT JOIN public.organization_settings s ON s.organization_id = o.id
      LEFT JOIN public.organization_public_profiles p ON p.organization_id = o.id
      WHERE m.user_id = ANY (people)
        AND m.status = 'active'
        AND ('coach' = ANY (m.roles) OR (o.provider_kind = 'coach' AND 'owner' = ANY (m.roles)))
      GROUP BY m.user_id
    $$
    """)
  end

  def down do
    execute("DROP FUNCTION palee_coach_badges(uuid[])")
  end
end
