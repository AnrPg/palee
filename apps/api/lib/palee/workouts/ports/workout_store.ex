defmodule Palee.Workouts.Ports.WorkoutStore do
  @callback create_workout(binary(), map()) ::
              {:ok, map()}
              | {:error, Ecto.Changeset.t()}
              | {:error, :no_sections | {:invalid_plan_sections, [map()]}}
  @callback create_draft(binary()) :: {:ok, map()} | {:error, Ecto.Changeset.t()}
  @callback update_draft(binary(), map()) ::
              {:ok, map()} | {:error, Ecto.Changeset.t()} | {:error, :not_found}
  @callback delete_workout(binary()) ::
              :ok | {:error, Ecto.Changeset.t()} | {:error, :not_found}
  @callback publish_workout(binary(), map()) ::
              {:ok, map()} | {:error, Ecto.Changeset.t()} | {:error, :not_found}
  @callback get_workout(binary()) :: map() | nil
  @callback get_workout_for_admin(binary()) :: map() | nil
  @callback exercise_exists?(binary()) :: boolean()
  @callback assign_workout(map()) :: {:ok, map()} | {:error, Ecto.Changeset.t()}
  @callback update_assigned_workout(binary(), map()) ::
              {:ok, map()} | {:error, Ecto.Changeset.t()} | {:error, :not_found}
  @callback delete_assigned_workout(binary()) ::
              :ok | {:error, Ecto.Changeset.t()} | {:error, :not_found}
  @doc "ADR-167: drops one athlete from a season's programme from a date on."
  @callback remove_season_athlete(binary(), binary(), Date.t()) ::
              {:ok, non_neg_integer()} | {:error, term()}
  @doc "ADR-371: drops one athlete from the given assignments from a date on (a refunded programme)."
  @callback remove_athlete_from_assignments([binary()], binary(), Date.t()) ::
              {:ok, non_neg_integer()} | {:error, term()}
  @callback list_assigned_workouts_for_athlete(binary(), Date.t(), Date.t()) :: [map()]
  @doc """
  Whether the workout is assigned to the athlete (an active, not archived
  link). `:personal` leaves out class variants (assignments made from a class).
  """
  @callback workout_assigned_to?(Ecto.UUID.t(), Ecto.UUID.t(), :any | :personal) :: boolean()
  @callback list_assigned_workouts_for_admin(Date.t(), Date.t()) :: [map()]
  @callback list_workout_change_targets(binary()) :: [map()]
  @callback list_class_variants([Ecto.UUID.t()], Ecto.UUID.t() | nil) :: [map()]
  @callback update_class_variant(Ecto.UUID.t(), map()) :: {:ok, map()} | {:error, term()}
  @callback delete_class_variants(Ecto.UUID.t(), Ecto.UUID.t() | nil, [Ecto.UUID.t()] | nil) ::
              {:ok, non_neg_integer()}
  @callback list_variants_standing_in_for(Ecto.UUID.t(), Date.t(), Date.t()) :: [map()]
  @callback list_workouts() :: [map()]
  @callback list_folders() :: [map()]
  @callback search_workout_choices(keyword()) :: %{workouts: [map()], has_more: boolean()}
  @callback workout_choices_by_ids([Ecto.UUID.t()]) :: [map()]
  @doc "ADR-920: the name, type and families of any of the tenant's WODs, by id."
  @callback workout_summaries_by_ids([Ecto.UUID.t()]) :: [map()]
  @doc """
  ADR-571: how often each timer preset appears in the tenant's published
  workouts (a text section's timer or a free-text workout's attached one),
  limited to one author's workouts when an author id is given.
  """
  @callback timer_preset_usage(Ecto.UUID.t() | nil) :: [
              %{preset: map(), uses: non_neg_integer(), last_used_at: NaiveDateTime.t() | nil}
            ]
  @callback create_folder(binary(), map()) :: {:ok, map()} | {:error, term()}
  @callback update_folder(binary(), map()) :: {:ok, map()} | {:error, term()}
  @callback find_filed_copy(binary(), binary()) :: binary() | nil
  @callback set_workout_icon(binary(), String.t() | nil, String.t() | nil) ::
              {:ok, map()} | {:error, term()}
  @callback set_workout_benchmark(binary(), String.t() | nil) ::
              {:ok, map()} | {:error, term()}
  @callback ensure_system_folder(String.t(), String.t(), binary() | nil) ::
              {:ok, map()} | {:error, term()}
  @callback delete_folder(binary()) :: :ok | {:error, term()}
  @doc "ADR-860: the ids of the folders and WODs (every visibility) right inside a folder."
  @callback folder_contents(binary()) :: %{folders: [binary()], workouts: [binary()]}
  @doc "ADR-860: `id => %{folder_id, library_visibility, awaiting_filing}` of the given WODs."
  @callback library_places([binary()]) :: %{binary() => map()}
  @doc """
  The people of the given assignments, for naming their training chats:
  `id => %{assigned_by_user_id, athlete_ids}` (archived athletes left out).
  """
  @callback assignment_people([binary()]) :: %{
              binary() => %{assigned_by_user_id: binary() | nil, athlete_ids: [binary()]}
            }
  @callback update_library_metadata(binary(), map()) :: {:ok, map()} | {:error, term()}
  @callback list_scale_levels() :: [map()]
  @callback replace_scale_levels([map()]) ::
              {:ok, [map()]} | {:error, Ecto.Changeset.t() | :organization_context_required}
  @callback ensure_default_scale_levels([map()]) ::
              {:ok, [map()]} | {:error, Ecto.Changeset.t() | :organization_context_required}
  @callback reject_assignment_for_athlete(binary(), binary()) ::
              {:ok, map()} | {:error, :not_found | :forbidden | :already_rejected}
  @callback workout_organization_id(binary()) :: binary() | nil
  @callback archive_active_assignments_for_athlete(map(), binary()) ::
              {:ok, [binary()]} | {:error, term()}
  @callback archive_active_assignments_for_athlete(binary()) ::
              {:ok, [Ecto.UUID.t()]} | {:error, Ecto.Changeset.t()}
  @callback reopen_workout(Ecto.UUID.t()) ::
              {:ok, map()} | {:error, :not_found | :not_published}
  @callback get_assigned_workout(Ecto.UUID.t()) :: map() | nil
  @callback get_assignment_execution_access(Ecto.UUID.t(), Ecto.UUID.t()) :: map() | nil
  @callback duplicate_workout(Ecto.UUID.t(), String.t(), map()) ::
              {:ok, map()} | {:error, :not_found}
  @callback substitute_assignment_workout(Ecto.UUID.t(), Ecto.UUID.t()) ::
              {:ok, map()} | {:error, :not_found}
  @callback get_assignment(Ecto.UUID.t()) :: {:ok, map()} | {:error, :not_found}
  @callback update_assignment_date(Ecto.UUID.t(), Ecto.UUID.t(), Date.t()) ::
              {:ok, map()} | {:error, :not_found | Ecto.Changeset.t()}
  @callback delete_superseded_drafts(String.t(), String.t()) :: :ok
end
