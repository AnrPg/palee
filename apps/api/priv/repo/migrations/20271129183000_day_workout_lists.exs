defmodule Palee.Repo.Migrations.DayWorkoutLists do
  @moduledoc """
  ADR-847: a day WOD (ADR-230) may hold more than one WOD, like a class
  (ADR-746).

    * `day_workout_workouts`: the WODs of a day rule after its first one, in
      order (`position` 1, 2 …). The first stays in
      `day_workouts.master_workout_id`, so every reader of "the day's WOD"
      keeps working. A WOD a day uses cannot be deleted (restrict), and the
      rows go with their rule.
  """

  use Ecto.Migration

  def up do
    create table(:day_workout_workouts, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :organization_id, references(:organizations, type: :binary_id, on_delete: :delete_all),
        null: false

      add :day_workout_id, references(:day_workouts, type: :binary_id, on_delete: :delete_all),
        null: false

      add :master_workout_id,
          references(:master_workouts, type: :binary_id, on_delete: :restrict),
          null: false

      add :position, :integer, null: false

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create constraint(:day_workout_workouts, :day_workout_workouts_position_check,
             check: "position >= 1"
           )

    create unique_index(:day_workout_workouts, [:day_workout_id, :master_workout_id],
             name: :day_workout_workouts_once_index
           )

    create unique_index(:day_workout_workouts, [:day_workout_id, :position],
             name: :day_workout_workouts_position_index
           )

    create index(:day_workout_workouts, [:master_workout_id])

    execute("""
    CREATE TRIGGER day_workout_workouts_apply_tenant_context
    BEFORE INSERT OR UPDATE ON day_workout_workouts
    FOR EACH ROW EXECUTE FUNCTION palee_apply_tenant_context()
    """)

    execute("""
    CREATE POLICY day_workout_workouts_tenant_policy ON day_workout_workouts
    USING (organization_id = NULLIF(current_setting('app.organization_id', true), '')::uuid)
    WITH CHECK (organization_id = NULLIF(current_setting('app.organization_id', true), '')::uuid)
    """)

    execute("ALTER TABLE day_workout_workouts ENABLE ROW LEVEL SECURITY")
    execute("ALTER TABLE day_workout_workouts FORCE ROW LEVEL SECURITY")
  end

  def down do
    drop table(:day_workout_workouts)
  end
end
