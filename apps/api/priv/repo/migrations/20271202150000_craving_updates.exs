defmodule Palee.Repo.Migrations.CravingUpdates do
  @moduledoc """
  ADR-970: a craving keeps how it went as a timeline, and «Ακόμα την έχω»
  asks once more.

    * `craving_entries.updates`: the member's «Δώσε ενημέρωση» answers in
      order, `[{id, at, outcome, note}]`. The row stays the one place a
      craving lives, so row security, export and erase cover the updates
      with no new policy. Cravings settled before this migration get one
      update from their `outcome_at`, so every timeline starts complete.
    * `craving_entries.follow_ups_sent`: how many «Πώς πήγε;» went out, so
      an «Ακόμα την έχω» answer re-arms the follow-up at most once.
  """

  use Ecto.Migration

  def up do
    alter table(:craving_entries) do
      add :updates, :jsonb, null: false, default: fragment("'[]'::jsonb")
      add :follow_ups_sent, :smallint, null: false, default: 0
    end

    create constraint(:craving_entries, :craving_entries_updates_check,
             check: "jsonb_typeof(updates) = 'array' AND jsonb_array_length(updates) <= 50"
           )

    create constraint(:craving_entries, :craving_entries_follow_ups_sent_check,
             check: "follow_ups_sent BETWEEN 0 AND 2"
           )

    execute("""
    UPDATE craving_entries
    SET updates = jsonb_build_array(jsonb_build_object(
          'id', gen_random_uuid(),
          'at', to_char(outcome_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
          'outcome', outcome,
          'note', NULL))
    WHERE outcome_at IS NOT NULL AND outcome <> 'ongoing'
    """)

    execute("UPDATE craving_entries SET follow_ups_sent = 1 WHERE followed_up_at IS NOT NULL")
  end

  def down do
    drop constraint(:craving_entries, :craving_entries_follow_ups_sent_check)
    drop constraint(:craving_entries, :craving_entries_updates_check)

    alter table(:craving_entries) do
      remove :follow_ups_sent
      remove :updates
    end
  end
end
