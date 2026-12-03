defmodule Palee.Workouts do
  alias Palee.Workouts.Domain.{
    ExerciseDescriptors,
    StructuredPlan,
    TimerConfig,
    WorkoutDsl,
    WorkoutFocus,
    WorkoutType
  }

  alias Palee.Workouts.Domain.WorkoutDsl.Preflight
  alias Palee.Workouts.Domain.WorkoutDsl.{Manual, Templates, Vocabulary}

  alias Palee.Workouts.Commands.{
    ArchiveAthleteAssignments,
    AssignWorkout,
    CreateDraftWorkout,
    CreateWorkout,
    DeleteAssignedWorkout,
    DeleteWorkout,
    DuplicateWorkout,
    PublishWorkout,
    ReplaceScaleLevels,
    ReopenWorkout,
    SeedDefaultScaleLevels,
    SubstituteAssignmentWorkout,
    UpdateAssignedWorkout,
    UpdateDraftWorkout
  }

  alias Palee.Workouts.Queries.{
    AnalyzeFreeText,
    GetAdminWorkout,
    ListWorkoutChangeTargets,
    GetWorkout,
    GetAthleteWeekView,
    ListAdminWorkouts,
    ListClassVariants,
    ListScaleLevels,
    MaterializeWorkout
  }

  alias Palee.Workouts.{ExerciseCatalogStore, GoalStore, WorkoutStore}

  def with_tenant_context(context, fun) when is_function(fun, 0),
    do: WorkoutStore.with_tenant_context(context, fun)

  def create_workout(admin, params), do: CreateWorkout.call(admin.id, params)

  def create_workout(context, admin, params),
    do: WorkoutStore.create_workout(context, admin.id, params)

  @doc "Proposes a canonical reading of a free-text workout. Never persists."
  def analyze_free_text(text, options), do: AnalyzeFreeText.call(text, options)

  def create_draft(admin), do: CreateDraftWorkout.call(admin.id)
  def create_draft(context, admin), do: WorkoutStore.create_draft(context, admin.id)
  defdelegate delete_workout(id), to: DeleteWorkout, as: :call
  def delete_workout(context, id), do: WorkoutStore.delete_workout(context, id)
  defdelegate assign_workout(params), to: AssignWorkout, as: :call
  def assign_workout(context, params), do: WorkoutStore.assign_workout(context, params)
  defdelegate update_assigned_workout(id, params), to: UpdateAssignedWorkout, as: :call

  def update_assigned_workout(context, id, params),
    do: WorkoutStore.update_assigned_workout(context, id, params)

  defdelegate delete_assigned_workout(id), to: DeleteAssignedWorkout, as: :call
  def delete_assigned_workout(context, id), do: WorkoutStore.delete_assigned_workout(context, id)

  @doc "ADR-167: removes an athlete from a season's programme from `from_date` on."
  def remove_season_athlete(context, season_offering_id, athlete_id, from_date),
    do: WorkoutStore.remove_season_athlete(context, season_offering_id, athlete_id, from_date)

  @doc "ADR-371: drops one athlete from the given assignments from a date on."
  def remove_athlete_from_assignments(context, assignment_ids, athlete_id, from_date),
    do:
      WorkoutStore.remove_athlete_from_assignments(context, assignment_ids, athlete_id, from_date)

  def update_draft(id, params), do: UpdateDraftWorkout.call(id, params)
  def publish_workout(id, params), do: PublishWorkout.call(id, params)
  def publish_workout(context, id, params), do: WorkoutStore.publish_workout(context, id, params)
  # Every read takes a tenant context (ADR-091, ADR-133): the store opens that
  # tenant's RepoContext session, so a read never depends on whatever session
  # the caller happened to have open.
  defdelegate get_workout(context, id), to: GetWorkout, as: :by_id
  defdelegate get_workout_for_admin(context, id), to: GetAdminWorkout, as: :by_id
  # ADR-357 (CP-D3): the content to freeze when a WOD is assigned or performed.
  defdelegate build_snapshot(workout), to: Palee.Workouts.Domain.WorkoutSnapshot, as: :build
  defdelegate snapshot_hash(content), to: Palee.Workouts.Domain.WorkoutSnapshot, as: :hash

  defdelegate snapshot_same?(snapshot, workout),
    to: Palee.Workouts.Domain.WorkoutSnapshot,
    as: :same?

  def exercise_exists?(context, id), do: WorkoutStore.exercise_exists?(context, id)

  # ADR-461: exercise names are free text with suggestions.
  defdelegate exercise_name_rows(workout),
    to: Palee.Workouts.Domain.ExerciseNames,
    as: :workout_rows

  defdelegate group_exercise_suggestions(hits, limit),
    to: Palee.Workouts.Domain.ExerciseNames,
    as: :group

  @doc "ADR-461/560: the Palee catalog for suggestions (built-in and approved exercises)."
  def exercise_catalog_documents, do: Palee.Workouts.Domain.ExerciseNames.catalog_documents()

  @doc "ADR-560: the catalog exercises (`%{id, label, category, origin, aliases, capabilities}`)."
  def exercise_catalog_entries, do: Palee.Workouts.Domain.WorkoutDsl.ExerciseCatalog.entries()

  def exercise_catalog_entry(id), do: Palee.Workouts.Domain.WorkoutDsl.ExerciseCatalog.fetch(id)

  def exercise_catalog_search_aliases(id),
    do: Palee.Workouts.Domain.WorkoutDsl.ExerciseCatalog.search_aliases(id)

  def exercise_catalog_slug?(slug, docs \\ exercise_catalog_documents()),
    do: is_binary(slug) and Enum.any?(docs, &(&1.catalog_slug == slug))

  @doc """
  ADR-461/560: the Quick Text manual. Its vocabulary reads the reference
  catalog, so the approved exercises are in it.
  """
  def dsl_manual_with_additions, do: Manual.export()

  defdelegate exercise_name_entries(rows, catalog),
    to: Palee.Workouts.Domain.ExerciseNames,
    as: :entries

  defdelegate note_exercise_name_candidates(entries, now),
    to: ExerciseCatalogStore,
    as: :note_candidates

  def list_exercise_name_candidates(status, min_owners, limit),
    do: ExerciseCatalogStore.list_candidates(status, min_owners, limit)

  defdelegate exercise_catalog_audit_events(limit), to: ExerciseCatalogStore, as: :audit_events

  @doc """
  ADR-461: the Palee team's decision on a candidate: checked against the
  current catalog, then written with its audit event in one transaction.
  """
  def decide_exercise_name_candidate(candidate_id, params, targets, actor_user_id, now) do
    with %{} = candidate <-
           ExerciseCatalogStore.get_candidate(candidate_id) || {:error, :not_found},
         {:ok, decision} <-
           Palee.Workouts.Domain.ExerciseCatalogReview.decide(
             candidate,
             params,
             exercise_catalog_documents()
           ) do
      ExerciseCatalogStore.record_decision(
        candidate.id,
        if(decision.action == "approve_entry",
          do: Map.put(decision, :targets, targets),
          else: decision
        ),
        actor_user_id,
        Map.take(params, ["decision", "label", "category", "catalog_slug", "muscles", "qualities"]),
        now
      )
    end
  end

  @doc "ADR-560: replaces a catalog exercise's muscle and quality targets (audited)."
  defdelegate replace_exercise_targets(exercise_id, targets, actor_user_id, now),
    to: ExerciseCatalogStore

  defdelegate list_assigned_workouts_for_admin(context, start_date, end_date),
    to: GetAthleteWeekView,
    as: :for_admin

  defdelegate list_workout_change_targets(context, workout_id),
    to: ListWorkoutChangeTargets,
    as: :for_workout

  @doc "Whether the workout is assigned to the athlete (`:any`, or `:personal` without class variants)."
  def workout_assigned_to?(context, workout_id, athlete_id, scope \\ :any),
    do: WorkoutStore.workout_assigned_to?(context, workout_id, athlete_id, scope)

  defdelegate list_assigned_workouts_for_athlete(context, athlete_id, start_date, end_date),
    to: GetAthleteWeekView,
    as: :for_athlete

  @doc "ADR-125: live per-member class variants for slots (one assignee or all)."
  def list_class_variants(context, slot_ids, assignee_id),
    do: ListClassVariants.call(context, slot_ids, assignee_id)

  @doc "ADR-785: changes a variant's kept hash or its set-aside time."
  def update_class_variant(context, assignment_id, attrs),
    do: Palee.Workouts.WorkoutStore.update_class_variant(context, assignment_id, attrs)

  @doc "ADR-785: removes the class's variants (one assignee's, or everyone's), except `keep_ids`."
  def delete_class_variants(context, slot_id, assignee_id, keep_ids \\ []),
    do: Palee.Workouts.WorkoutStore.delete_class_variants(context, slot_id, assignee_id, keep_ids)

  @doc "ADR-785: live variants that stand in for `workout_id` between two dates."
  def list_variants_standing_in_for(context, workout_id, from_date, to_date),
    do:
      Palee.Workouts.WorkoutStore.list_variants_standing_in_for(
        context,
        workout_id,
        from_date,
        to_date
      )

  defdelegate list_workouts(context), to: ListAdminWorkouts, as: :all

  @doc "The WOD picker: published library WODs as summaries, searched and paged."
  def search_workout_choices(context, opts),
    do: Palee.Workouts.WorkoutStore.search_workout_choices(context, opts)

  @doc """
  ADR-571: the three timer chips the text-section editor offers next to
  «Χωρίς χρόνο»: the acting coach's most used timers, topped up with the
  gym's and then the stock ones.
  """
  def frequent_timer_presets(context) do
    author_usage = Palee.Workouts.WorkoutStore.timer_preset_usage(context, context.user_id)
    gym_usage = Palee.Workouts.WorkoutStore.timer_preset_usage(context, nil)
    Palee.Workouts.Domain.FrequentTimerPresets.choose(author_usage, gym_usage)
  end

  @doc "Summaries of published library WODs, in the order of `ids`."
  def workout_choices_by_ids(context, ids),
    do: Palee.Workouts.WorkoutStore.workout_choices_by_ids(context, ids)

  @doc "ADR-920: name, type and families of any of the tenant's WODs, by id."
  def workout_summaries_by_ids(context, ids),
    do: Palee.Workouts.WorkoutStore.workout_summaries_by_ids(context, ids)

  defdelegate list_scale_levels(context), to: ListScaleLevels, as: :all
  defdelegate replace_scale_levels(context, levels), to: ReplaceScaleLevels, as: :call
  defdelegate seed_default_scale_levels(context), to: SeedDefaultScaleLevels, as: :call

  @doc "`%{workout, scales}` with every scale materialized, or nil."
  defdelegate materialize_workout(context, id), to: MaterializeWorkout, as: :by_id

  @doc "The workout materialized for one scale, or nil."
  defdelegate materialize_workout_for_scale(context, id, scale_slug),
    to: MaterializeWorkout,
    as: :for_scale

  def supported_workout_types, do: WorkoutType.values()

  @doc "The workout kinds (ADR-275), as strings."
  def workout_type_keys, do: WorkoutType.keys()
  def authoring_modes, do: Palee.Workouts.MasterWorkout.authoring_modes()
  def parse_dsl(source), do: WorkoutDsl.parse(source)
  def normalize_timer_config(config), do: TimerConfig.normalize(config)
  def format_dsl(workout, opts \\ []), do: WorkoutDsl.format(workout, opts)
  def dsl_vocabulary, do: Vocabulary.export()
  def dsl_manual, do: Manual.export()
  def dsl_templates, do: Templates.export()

  def preflight_dsl(workout, active_scale_slugs),
    do: Preflight.validate(workout, active_scale_slugs)

  @doc "`%{name, exercise_ref, category}` per exercise of a normalized workout (ADR-124)."
  def exercise_descriptors(workout), do: ExerciseDescriptors.from_workout(workout)

  @doc """
  `%{name, exercise_ref, category, weight}` per exercise of a workout, for
  WOD-goal suggestion (ADR-163): sections when it has them, else its free
  text read line by line.
  """
  def goal_exercises(workout), do: ExerciseDescriptors.weighted_from_workout(workout)

  @doc """
  The Quick Text catalog entry (`%{id, label, category}`) an exercise names:
  its `exercise_ref` when known, else its name read leniently (plurals),
  else nil (ADR-164: performed exercises of log entries, tagged videos).
  """
  def resolve_catalog_exercise(exercise_ref, name),
    do: ExerciseDescriptors.resolve_catalog_entry(exercise_ref, name)

  @doc "The saved WOD goals of a workout in the context's gym, or nil (ADR-163)."
  def get_workout_goals(context, workout_id), do: GoalStore.get_goals(context, workout_id)

  @doc """
  The WOD goals a workout uses (ADR-163): its own, else those of the nearest
  workout it was copied from (`source_workout_id`: class variants, member
  versions, filed copies), as `%{goals, inherited_from}`.
  """
  def resolve_workout_goals(context, workout_id),
    do: GoalStore.resolve_goals(context, workout_id)

  @doc "ADR-570: the box's remembered free-text exercise matches (`%{folded => exercise_ref}`)."
  def exercise_match_memories(context, folded), do: GoalStore.match_memories(context, folded)

  @doc "ADR-570: remembers confirmed matches and forgets rejected remembered ones."
  def update_exercise_match_memories(context, remember, forget, decided_by_id, now),
    do: GoalStore.update_match_memories(context, remember, forget, decided_by_id, now)

  @doc "Upserts a workout's WOD goals; attrs are already normalised (ADR-163)."
  def put_workout_goals(context, workout_id, attrs),
    do: GoalStore.put_goals(context, workout_id, attrs)

  @doc "What a workout trains, read from its movements (Πρόγραμμα «Εστίαση» filter)."
  def workout_focus(workout), do: WorkoutFocus.from_workout(workout)

  @doc """
  Descriptors of the exercises an athlete runs at `scale_slug` (TD-088): the
  tenant-fetched workout is materialized for the scale first, so excluded
  exercises drop out and substituted movements are matched by their own name.
  A blank scale means the Rx workout.
  """
  def exercise_descriptors(workout, scale_slug) when scale_slug in [nil, ""],
    do: exercise_descriptors(workout)

  def exercise_descriptors(workout, scale_slug) when is_binary(scale_slug),
    do: workout |> materialize_for_scale(scale_slug) |> exercise_descriptors()

  def reject_assignment_for_athlete(assignment_id, athlete_id),
    do: Palee.Workouts.WorkoutStore.reject_assignment_for_athlete(assignment_id, athlete_id)

  defdelegate archive_active_assignments_for_athlete(context, athlete_id),
    to: Palee.Workouts.WorkoutStore,
    as: :archive_active_assignments_for_athlete

  defdelegate archive_active_assignments_for_athlete(athlete_id),
    to: ArchiveAthleteAssignments,
    as: :call

  defdelegate reopen_workout(id), to: ReopenWorkout, as: :call

  def duplicate_workout(id, title_suffix \\ "(copy)", attrs \\ %{}),
    do: DuplicateWorkout.call(id, title_suffix, attrs)

  def duplicate_workout(context, id, title_suffix, attrs),
    do: WorkoutStore.duplicate_workout(context, id, title_suffix, attrs)

  def list_folders(context), do: WorkoutStore.list_folders(context)

  def create_folder(admin_id, params),
    do: Palee.Workouts.WorkoutStore.create_folder(admin_id, params)

  def create_folder(context, admin_id, params),
    do: WorkoutStore.create_folder(context, admin_id, params)

  def update_folder(id, params), do: Palee.Workouts.WorkoutStore.update_folder(id, params)
  def update_folder(context, id, params), do: WorkoutStore.update_folder(context, id, params)

  def set_workout_icon(context, id, icon, icon_source),
    do: WorkoutStore.set_workout_icon(context, id, icon, icon_source)

  # ADR-394: the benchmarks a coach can tag a WOD with, and the tag itself.
  defdelegate benchmarks(), to: Palee.Workouts.Domain.WorkoutBenchmarks, as: :all
  defdelegate benchmark(key), to: Palee.Workouts.Domain.WorkoutBenchmarks, as: :get

  defdelegate normalize_benchmark_key(key),
    to: Palee.Workouts.Domain.WorkoutBenchmarks,
    as: :normalize

  def set_workout_benchmark(context, id, benchmark_key),
    do: WorkoutStore.set_workout_benchmark(context, id, benchmark_key)

  def find_filed_copy(context, source_id, folder_id),
    do: WorkoutStore.find_filed_copy(context, source_id, folder_id)

  def ensure_system_folder(context, system_key, name, parent_id),
    do: WorkoutStore.ensure_system_folder(context, system_key, name, parent_id)

  def delete_folder(id), do: Palee.Workouts.WorkoutStore.delete_folder(id)
  def delete_folder(context, id), do: WorkoutStore.delete_folder(context, id)

  @doc "ADR-860: what a folder holds right inside it (folder and WOD ids)."
  def folder_contents(context, id), do: WorkoutStore.folder_contents(context, id)

  @doc "ADR-860: where WODs are in the library (folder, visibility, awaiting filing)."
  def library_places(context, ids), do: WorkoutStore.library_places(context, ids)

  @doc "Who each assignment is between: `id => %{assigned_by_user_id, athlete_ids}`."
  def assignment_people(context, ids), do: WorkoutStore.assignment_people(context, ids)

  def update_library_metadata(id, params),
    do: Palee.Workouts.WorkoutStore.update_library_metadata(id, params)

  def update_library_metadata(context, id, params),
    do: WorkoutStore.update_library_metadata(context, id, params)

  def get_assigned_workout(context, id), do: WorkoutStore.get_assigned_workout(context, id)

  @doc "`{:ok, assignment}` with its athlete links, or `{:error, :not_found}`."
  def get_assignment(context, assignment_id),
    do: WorkoutStore.get_assignment(context, assignment_id)

  def get_assignment_execution_access(context, assignment_id, athlete_id),
    do: WorkoutStore.get_assignment_execution_access(context, assignment_id, athlete_id)

  def substitute_assignment_workout(context, assignment_id, new_workout_id),
    do: WorkoutStore.substitute_assignment_workout(context, assignment_id, new_workout_id)

  defdelegate substitute_assignment_workout(assignment_id, new_workout_id),
    to: SubstituteAssignmentWorkout,
    as: :call

  def delete_superseded_drafts(context, published_id, admin_id),
    do: WorkoutStore.delete_superseded_drafts(context, published_id, admin_id)

  defdelegate delete_superseded_drafts(published_id, admin_id),
    to: Palee.Workouts.WorkoutStore

  # Materializes an already tenant-fetched workout. Scale levels come from the
  # workout's own variations, so they are always the workout's organization's
  # set (ADR-128).
  def materialize_for_scale(workout, scale_slug),
    do: Palee.Workouts.Domain.WorkoutMaterializer.materialize(workout, scale_slug)

  def update_assignment_date(id, from_date, new_date) do
    Palee.Workouts.WorkoutStore.update_assignment_date(id, from_date, new_date)
  end

  def update_assignment_date(context, id, from_date, new_date) do
    Palee.Workouts.WorkoutStore.update_assignment_date(
      context,
      id,
      from_date,
      new_date
    )
  end

  # ADR-117 reviewed tenant export/purge. This context owns its table list and
  # retention policy; the shared executor only runs what this policy declares,
  # always inside a RepoContext session for the purge's tenant.
  @doc """
  ADR-270: section id => row id => block (`-1` for interruption rows) of the
  plan sections of a workout read model; what plan actuals are checked against.
  """
  def plan_rows_by_section(sections) when is_list(sections) do
    sections
    |> Enum.flat_map(fn section ->
      case {section_value(section, :id), section_value(section, :plan)} do
        {id, %{} = plan} when is_binary(id) -> [{id, StructuredPlan.row_blocks(plan)}]
        _other -> []
      end
    end)
    |> Map.new()
  end

  defp section_value(section, key),
    do: Map.get(section, key) || Map.get(section, Atom.to_string(key))

  # ADR-542: the equipment vocabulary of the canonical exercise catalogue.
  defdelegate equipment_keys(), to: Palee.Workouts.Domain.ExerciseEquipment, as: :keys
  defdelegate equipment_key?(key), to: Palee.Workouts.Domain.ExerciseEquipment, as: :key?
  defdelegate sort_equipment(keys), to: Palee.Workouts.Domain.ExerciseEquipment, as: :sort

  @doc """
  ADR-542: the equipment one WOD needs, from its exercises (catalogue refs,
  else names read leniently): `%{equipment: [key], unknown: count}`, where
  `unknown` counts the exercises whose equipment is not known. `none` is
  dropped once another key is there. Names are matched leniently by
  `ExerciseDescriptors` (ADR-163), so the editor's free names count too.
  """
  def workout_equipment(workout) do
    results =
      workout
      |> ExerciseDescriptors.weighted_from_workout()
      |> Enum.map(&Palee.Workouts.Domain.ExerciseEquipment.for_exercise(&1[:exercise_ref]))

    keys = results |> Enum.filter(&is_list/1) |> List.flatten() |> Enum.uniq()
    keys = if keys == ["none"], do: keys, else: List.delete(keys, "none")

    %{
      equipment: Palee.Workouts.Domain.ExerciseEquipment.sort(keys),
      unknown: Enum.count(results, &(&1 == :unknown))
    }
  end

  def tenant_data_policy, do: Palee.Workouts.Domain.TenantDataPolicy.policy()

  def tenant_data_inventory(context),
    do: Palee.TenantData.TableStore.inventory(tenant_data_policy(), context)

  def export_tenant_data(context, mode \\ :full),
    do: Palee.TenantData.TableStore.export(tenant_data_policy(), context, mode)

  def purge_tenant_data(context),
    do: Palee.TenantData.TableStore.purge(tenant_data_policy(), context)
end
