defmodule Palee.Repo.Migrations.WodArchive do
  @moduledoc """
  ADR-920: the athlete's and member's «Αρχείο WOD».

    * `class_cancel_releases` (tenant): who held a place in a class when the
      box cancelled it for everyone. Cancelling a class deletes its bookings,
      and those people keep the class's WOD (ANR pick 11B).
    * `wod_archive_folders` (account): the person's own folders, nested.
    * `wod_archive_placements` (account): where the person put an archive
      item (`item_key`). No row: the item sits in its automatic folder; a row
      with no folder: also in the automatic folder (kept by «Αντιγραφή»).
    * `wod_archive_hidden` (account): items the person hid.

  Account tables are read and written only by their owner (`app.user_id`).
  """

  use Ecto.Migration

  @me "NULLIF(current_setting('app.user_id', true), '')::uuid"
  @tenant "NULLIF(current_setting('app.organization_id', true), '')::uuid"

  def up do
    create table(:class_cancel_releases, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all),
        null: false

      add :scheduled_class_id,
          references(:scheduled_classes, type: :binary_id, on_delete: :delete_all),
          null: false

      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :released_at, :utc_datetime_usec, null: false
    end

    create unique_index(:class_cancel_releases, [:scheduled_class_id, :user_id])
    create index(:class_cancel_releases, [:organization_id, :user_id])

    execute("""
    CREATE TRIGGER class_cancel_releases_apply_tenant_context
    BEFORE INSERT OR UPDATE ON class_cancel_releases
    FOR EACH ROW EXECUTE FUNCTION palee_apply_tenant_context()
    """)

    execute("""
    CREATE POLICY class_cancel_releases_tenant_policy ON class_cancel_releases
    USING (organization_id = #{@tenant})
    WITH CHECK (organization_id = #{@tenant})
    """)

    execute("ALTER TABLE class_cancel_releases ENABLE ROW LEVEL SECURITY")
    execute("ALTER TABLE class_cancel_releases FORCE ROW LEVEL SECURITY")

    create table(:wod_archive_folders, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false

      add :parent_id,
          references(:wod_archive_folders, type: :binary_id, on_delete: :delete_all)

      add :name, :text, null: false
      add :icon, :text
      add :position, :integer, null: false, default: 0

      timestamps(type: :utc_datetime_usec)
    end

    create index(:wod_archive_folders, [:user_id, :parent_id])

    create constraint(:wod_archive_folders, :wod_archive_folders_name_check,
             check: "char_length(btrim(name)) BETWEEN 1 AND 80"
           )

    create constraint(:wod_archive_folders, :wod_archive_folders_icon_check,
             check: "icon IS NULL OR char_length(icon) BETWEEN 1 AND 16"
           )

    create table(:wod_archive_placements, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :item_key, :text, null: false

      add :folder_id,
          references(:wod_archive_folders, type: :binary_id, on_delete: :delete_all)

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    execute("""
    CREATE UNIQUE INDEX wod_archive_placements_once_index
    ON wod_archive_placements (user_id, item_key, folder_id) NULLS NOT DISTINCT
    """)

    create index(:wod_archive_placements, [:folder_id])

    create constraint(:wod_archive_placements, :wod_archive_placements_key_check,
             check: "char_length(item_key) BETWEEN 3 AND 200"
           )

    create table(:wod_archive_hidden, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false
      add :item_key, :text, null: false
      add :hidden_at, :utc_datetime_usec, null: false
    end

    create unique_index(:wod_archive_hidden, [:user_id, :item_key])

    create constraint(:wod_archive_hidden, :wod_archive_hidden_key_check,
             check: "char_length(item_key) BETWEEN 3 AND 200"
           )

    for table <- ~w(wod_archive_folders wod_archive_placements wod_archive_hidden) do
      execute("""
      CREATE POLICY #{table}_owner_policy ON #{table}
      USING (user_id = #{@me})
      WITH CHECK (user_id = #{@me})
      """)

      execute("ALTER TABLE #{table} ENABLE ROW LEVEL SECURITY")
      execute("ALTER TABLE #{table} FORCE ROW LEVEL SECURITY")
    end

    # A placement's folder, and a folder's parent, must be the same person's.
    execute("""
    CREATE OR REPLACE FUNCTION palee_wod_archive_placement_owner()
    RETURNS trigger
    LANGUAGE plpgsql
    AS $$
    BEGIN
      IF NEW.folder_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM wod_archive_folders f WHERE f.id = NEW.folder_id AND f.user_id = NEW.user_id
      ) THEN
        RAISE EXCEPTION 'wod archive folder of another person' USING ERRCODE = '23503';
      END IF;

      RETURN NEW;
    END
    $$
    """)

    execute("""
    CREATE OR REPLACE FUNCTION palee_wod_archive_folder_owner()
    RETURNS trigger
    LANGUAGE plpgsql
    AS $$
    BEGIN
      IF NEW.parent_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM wod_archive_folders f WHERE f.id = NEW.parent_id AND f.user_id = NEW.user_id
      ) THEN
        RAISE EXCEPTION 'wod archive folder of another person' USING ERRCODE = '23503';
      END IF;

      RETURN NEW;
    END
    $$
    """)

    execute("""
    CREATE TRIGGER wod_archive_placements_same_owner
    BEFORE INSERT OR UPDATE ON wod_archive_placements
    FOR EACH ROW EXECUTE FUNCTION palee_wod_archive_placement_owner()
    """)

    execute("""
    CREATE TRIGGER wod_archive_folders_same_owner
    BEFORE INSERT OR UPDATE ON wod_archive_folders
    FOR EACH ROW EXECUTE FUNCTION palee_wod_archive_folder_owner()
    """)
  end

  def down do
    drop table(:wod_archive_hidden)
    drop table(:wod_archive_placements)
    drop table(:wod_archive_folders)
    execute("DROP FUNCTION IF EXISTS palee_wod_archive_placement_owner()")
    execute("DROP FUNCTION IF EXISTS palee_wod_archive_folder_owner()")
    drop table(:class_cancel_releases)
  end
end
