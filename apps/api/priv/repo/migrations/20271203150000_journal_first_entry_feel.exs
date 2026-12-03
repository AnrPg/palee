defmodule Palee.Repo.Migrations.JournalFirstEntryFeel do
  @moduledoc """
  ADR-1000: a mood note may carry `feel` (1..3) without a class, so the
  first Journal entry of the tour and the «Πώς νιώθεις σήμερα;» card can
  keep the one-tap mood. A class mood note still needs `topic = 'mood'`;
  a class without a feel stays invalid.
  """

  use Ecto.Migration

  def up do
    drop constraint(:journal_notes, :journal_notes_feel_check)

    create constraint(:journal_notes, :journal_notes_feel_check,
             check:
               "(feel IS NULL AND scheduled_class_id IS NULL) OR (feel BETWEEN 1 AND 3 AND topic = 'mood')"
           )
  end

  def down do
    execute("UPDATE journal_notes SET feel = NULL WHERE scheduled_class_id IS NULL")
    drop constraint(:journal_notes, :journal_notes_feel_check)

    create constraint(:journal_notes, :journal_notes_feel_check,
             check:
               "(feel IS NULL AND scheduled_class_id IS NULL) OR (feel BETWEEN 1 AND 3 AND scheduled_class_id IS NOT NULL AND topic = 'mood')"
           )
  end
end
