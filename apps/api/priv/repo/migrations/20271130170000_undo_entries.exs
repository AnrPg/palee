defmodule Palee.Repo.Migrations.UndoEntries do
  @moduledoc """
  ADR-860: what a person on the staff may undo or redo, for 1 hour.

    * `undo_entries`: one row per action of `actor_user_id` (its activity key
      `action` and `label`), with the operation that undoes it and the one
      that redoes it (`undo_op`/`undo_args`, `redo_op`/`redo_args`, names of
      `Palee.Application.UndoOperations`). `kind = 'finance'` marks a money
      action, never undone here (ADR-860 pick 12). `notice` marks an action
      that told members (held 5″): undone later, it asks first and sends a
      correction (pick 6). `capabilities` are those of the original route:
      the person must still hold one to undo or redo it. `status` moves
      done → undoing → undone → redoing → done; `discarded` (a newer action,
      or a conflict) and `dismissed` (a finance row passed over) end a row.
    * Rows are short-lived working state, not a record: the
      «Αρχείο ενεργειών» keeps what happened. They go after `expires_at`
      (`Palee.Undo` prunes them), with their organization or the tenant
      purge.
  """

  use Ecto.Migration

  def up do
    create table(:undo_entries, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all),
        null: false

      add :actor_user_id, :binary_id, null: false
      add :action, :string, null: false
      add :kind, :string, null: false, default: "reversible"
      add :status, :string, null: false, default: "done"
      add :label, :text
      add :notice, :boolean, null: false, default: false
      add :subject, :map, null: false, default: %{}
      add :capabilities, {:array, :string}, null: false, default: []
      add :undo_op, :string
      add :undo_args, :map, null: false, default: %{}
      add :redo_op, :string
      add :redo_args, :map, null: false, default: %{}
      add :changed_at, :utc_datetime_usec, null: false, default: fragment("now()")
      add :expires_at, :utc_datetime_usec, null: false

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create constraint(:undo_entries, :undo_entries_kind_check,
             check: "kind IN ('reversible', 'finance')"
           )

    create constraint(:undo_entries, :undo_entries_status_check,
             check: "status IN ('done', 'undoing', 'undone', 'redoing', 'discarded', 'dismissed')"
           )

    create constraint(:undo_entries, :undo_entries_op_check,
             check: "kind = 'finance' OR undo_op IS NOT NULL"
           )

    create constraint(:undo_entries, :undo_entries_label_check,
             check: "label IS NULL OR char_length(label) <= 200"
           )

    create index(:undo_entries, [:organization_id, :actor_user_id, "inserted_at DESC"],
             name: :undo_entries_actor_index
           )

    create index(:undo_entries, [:organization_id, :expires_at], name: :undo_entries_expiry_index)

    execute("""
    CREATE TRIGGER undo_entries_apply_tenant_context
    BEFORE INSERT ON undo_entries
    FOR EACH ROW EXECUTE FUNCTION palee_apply_tenant_context()
    """)

    execute("""
    CREATE POLICY undo_entries_tenant_policy ON undo_entries
    USING (organization_id = NULLIF(current_setting('app.organization_id', true), '')::uuid)
    WITH CHECK (organization_id = NULLIF(current_setting('app.organization_id', true), '')::uuid)
    """)

    execute("ALTER TABLE undo_entries ENABLE ROW LEVEL SECURITY")
    execute("ALTER TABLE undo_entries FORCE ROW LEVEL SECURITY")
  end

  def down do
    drop table(:undo_entries)
  end
end
