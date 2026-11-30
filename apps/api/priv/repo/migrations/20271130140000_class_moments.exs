defmodule Palee.Repo.Migrations.ClassMoments do
  @moduledoc """
  ADR-850: «Πριν & μετά το τμήμα».

    * `journal_notes.feel` (1 «Δύσκολα», 2 «Καλά», 3 «Τέλεια») and
      `journal_notes.scheduled_class_id`: the one-tap «Πώς πήγε;» after a
      class is a mood note of the class, at most one live per person and
      class.
    * Notification types `class_starting_soon` (5′ before, check-in),
      `class_how_did_it_go` (15′ after the end) and `class_member_late`
      («Αργώ λίγο», to the class's coach). The constraint is rewritten from
      what the database holds.
  """

  use Ecto.Migration

  @types ~w(class_starting_soon class_how_did_it_go class_member_late)

  def up do
    alter table(:journal_notes) do
      add :feel, :smallint
      add :scheduled_class_id, :binary_id
    end

    create constraint(:journal_notes, :journal_notes_feel_check,
             check:
               "(feel IS NULL AND scheduled_class_id IS NULL) OR (feel BETWEEN 1 AND 3 AND scheduled_class_id IS NOT NULL AND topic = 'mood')"
           )

    create unique_index(:journal_notes, [:user_id, :scheduled_class_id],
             name: :journal_notes_one_class_feel_index,
             where: "scheduled_class_id IS NOT NULL AND deleted_at IS NULL"
           )

    rewrite_notification_types(&Enum.uniq(&1 ++ @types))
  end

  def down do
    execute(
      "DELETE FROM notifications WHERE type IN (#{Enum.map_join(@types, ", ", &"'#{&1}'")})"
    )

    rewrite_notification_types(&(&1 -- @types))

    drop index(:journal_notes, [:user_id, :scheduled_class_id],
           name: :journal_notes_one_class_feel_index
         )

    drop constraint(:journal_notes, :journal_notes_feel_check)

    alter table(:journal_notes) do
      remove :feel
      remove :scheduled_class_id
    end
  end

  defp rewrite_notification_types(change) do
    flush()

    %{rows: [[definition]]} =
      repo().query!("""
      SELECT pg_get_constraintdef(oid) FROM pg_constraint
      WHERE conname = 'notifications_type_check' AND conrelid = 'notifications'::regclass
      """)

    current = Regex.scan(~r/'([a-z0-9_]+)'/, definition) |> Enum.map(&List.last/1)

    execute("ALTER TABLE notifications DROP CONSTRAINT notifications_type_check")

    execute(
      "ALTER TABLE notifications ADD CONSTRAINT notifications_type_check CHECK (type IN (#{Enum.map_join(change.(current), ", ", &"'#{&1}'")}))"
    )
  end
end
