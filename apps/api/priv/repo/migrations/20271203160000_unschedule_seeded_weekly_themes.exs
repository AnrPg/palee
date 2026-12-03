defmodule Palee.Repo.Migrations.UnscheduleSeededWeeklyThemes do
  @moduledoc """
  ADR-1000: nothing reaches the Feed's Palee tier unless the Palee team
  chose it (ANR 2026-12-03: «I want to be able as Palee team to choose when
  to publish one of these themes»).

  `20271203151000_journal_nudges` seeded eight weeks ahead. Those rows are
  removed; the same themes stay available as templates
  (`GET /api/platform/weekly-themes/templates`), in every app locale, for
  the team to schedule on the Monday it chooses. A row the team wrote or
  edited has a `created_by_id` and is kept.
  """

  use Ecto.Migration

  def up, do: execute("DELETE FROM palee_weekly_themes WHERE created_by_id IS NULL")

  # The seeded rows were placeholders; the team schedules themes itself.
  def down, do: :ok
end
