defmodule Palee.Application.Undo.Workouts.Wods do
  @moduledoc """
  ADR-860: undo of a WOD's library changes: its folder (moved), its icon
  and its benchmark tag (`workout.update`), and a WOD made new, duplicated
  or copied, taken back by deleting it while it is still as the action left
  it and no class, member or athlete uses it (nobody is told, since nobody
  had it). Doing it again makes a new WOD (a new id).
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]
  import Palee.Application.Undo.Workouts, only: [allowed: 2, offer: 3]

  alias Palee.Application.{
    CreateDraftWorkout,
    DeleteWorkout,
    DuplicateWorkout,
    FileWorkoutCopy,
    SetWorkoutBenchmark,
    SetWorkoutIcon
  }

  alias Palee.{Scheduling, Workouts}

  @impl true
  def reversible_keys do
    %{
      "workout.update" => ~w(workout.place workout.icon workout.benchmark),
      "workout.create" => ~w(workout.discard workout.create),
      "workout.duplicate" => ~w(workout.discard workout.duplicate),
      "workout.copy" => ~w(workout.discard workout.copy)
    }
  end

  # ── Offers (from the routes' controller actions) ──────────────────────────

  @doc "The WOD as it is now (`nil` when unknown), before a change."
  def before(context, id) when is_binary(id), do: Workouts.get_workout_for_admin(context, id)
  def before(_context, _id), do: nil

  def offer_created(context, %{id: id}, folder_id, awaiting?) do
    offer_new(
      context,
      id,
      {"workout.create", %{folder_id: folder_id, awaiting_filing: awaiting?}}
    )
  end

  def offer_duplicated(context, %{id: id}, source_id, opts) do
    offer_new(
      context,
      id,
      {"workout.duplicate",
       %{source_id: source_id, assignment_id: opts[:assignment_id], slot_id: opts[:slot_id]}}
    )
  end

  def offer_copied(context, %{id: id}, source_id, folder_id),
    do: offer_new(context, id, {"workout.copy", %{source_id: source_id, folder_id: folder_id}})

  def offer_moved(nil, _after), do: :ok

  def offer_moved(before, %{id: id} = now) do
    was = place(before)
    is = place(now)

    unless was == is do
      offer(
        {"workout.place", Map.merge(was, %{id: id, expect: is})},
        {"workout.place", Map.merge(is, %{id: id, expect: was})},
        label(before)
      )
    end

    :ok
  end

  def offer_icon(nil, _after), do: :ok

  def offer_icon(before, now) do
    was = %{icon: before.icon, source: before.icon_source}
    is = %{icon: now.icon, source: now.icon_source}

    unless was == is do
      offer(
        {"workout.icon", Map.merge(was, %{id: before.id, expect: is})},
        {"workout.icon", Map.merge(is, %{id: before.id, expect: was})},
        label(before)
      )
    end

    :ok
  end

  def offer_benchmark(nil, _after), do: :ok

  def offer_benchmark(before, %{benchmark: benchmark}) do
    was = before.benchmark_key
    is = benchmark && benchmark.key

    unless was == is do
      offer(
        {"workout.benchmark", %{id: before.id, key: was, expect: is}},
        {"workout.benchmark", %{id: before.id, key: is, expect: was}},
        label(before)
      )
    end

    :ok
  end

  defp offer_new(context, id, redo) do
    case Workouts.get_workout_for_admin(context, id) do
      nil ->
        :ok

      workout ->
        offer(
          {"workout.discard", %{id: id, fingerprint: fingerprint(workout)}},
          redo,
          label(workout)
        )
    end
  end

  # ── Operations ────────────────────────────────────────────────────────────

  @impl true
  def run("workout.discard", %{"id" => id, "fingerprint" => fingerprint}, context)
      when is_binary(id) do
    with :ok <- allowed(context, [:manage_workouts]),
         %{} = workout <- Workouts.get_workout_for_admin(context, id) || {:error, :conflict},
         :ok <- expect(fingerprint(workout) == fingerprint and unused?(context, id)),
         :ok <- DeleteWorkout.call(context, id),
         do: {:ok, %{}}
  end

  def run("workout.create", args, context) do
    with :ok <- allowed(context, [:manage_workouts]),
         {:ok, draft} <-
           CreateDraftWorkout.call(context, %{id: context.user_id}, args["folder_id"],
             awaiting_filing: args["awaiting_filing"] == true
           ),
         do: made(context, draft)
  end

  def run("workout.duplicate", %{"source_id" => source_id} = args, context) do
    opts = [assignment_id: args["assignment_id"], slot_id: args["slot_id"]]

    with :ok <- allowed(context, [:manage_workouts]),
         {:ok, draft} <- DuplicateWorkout.call(context, source_id, opts),
         do: made(context, draft)
  end

  def run("workout.copy", %{"source_id" => source_id} = args, context) do
    with :ok <- allowed(context, [:manage_workouts]),
         {:ok, copy} <- FileWorkoutCopy.copy(context, source_id, args["folder_id"]),
         do: made(context, copy)
  end

  def run("workout.place", %{"id" => id, "expect" => expected} = args, context) do
    with {:ok, workout} <- workout(context, id),
         :ok <- expect(stringified(place(workout)) == expected),
         {:ok, _metadata} <-
           Workouts.update_library_metadata(context, id, %{
             folder_id: args["folder_id"],
             awaiting_filing: args["awaiting_filing"] == true
           }),
         do: {:ok, %{}}
  end

  def run("workout.icon", %{"id" => id, "expect" => expected} = args, context) do
    icon = if args["source"] == "coach", do: args["icon"]

    with {:ok, workout} <- workout(context, id),
         :ok <- expect(icon_is?(workout, expected)),
         {:ok, _icon} <- SetWorkoutIcon.call(context, id, icon),
         do: {:ok, %{}}
  end

  def run("workout.benchmark", %{"id" => id, "expect" => expected} = args, context) do
    with {:ok, workout} <- workout(context, id),
         :ok <- expect(workout.benchmark_key == expected),
         {:ok, _benchmark} <- SetWorkoutBenchmark.call(context, id, args["key"]),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # ── Helpers ───────────────────────────────────────────────────────────────

  defp made(context, %{id: id}) do
    case Workouts.get_workout_for_admin(context, id) do
      nil -> {:ok, %{"id" => id}}
      workout -> {:ok, %{"id" => id, "fingerprint" => fingerprint(workout)}}
    end
  end

  defp workout(context, id) do
    with :ok <- allowed(context, [:manage_workouts]) do
      case before(context, id) do
        nil -> {:error, :conflict}
        workout -> {:ok, workout}
      end
    end
  end

  # What a WOD reads as: edited since, it is no longer the one the action made.
  defp fingerprint(workout) do
    [:title, :status, :draft_data, :dsl_source_revision, :free_text_body, :dsl_source]
    |> Enum.map(&Map.get(workout, &1))
    |> Jason.encode!()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  # No class, series, member or athlete has it.
  defp unused?(context, id) do
    Scheduling.list_slot_ids_for_workout(context, id) == [] and
      Workouts.list_workout_change_targets(context, id) == [] and
      Scheduling.list_workout_change_targets(context, id) == []
  end

  defp place(workout),
    do: %{folder_id: workout.folder_id, awaiting_filing: workout.awaiting_filing == true}

  # Back to automatic: any icon that is not the coach's own.
  defp icon_is?(workout, %{"source" => "coach", "icon" => icon}),
    do: workout.icon_source == "coach" and workout.icon == icon

  defp icon_is?(workout, _automatic), do: workout.icon_source != "coach"

  defp stringified(map), do: Map.new(map, fn {key, value} -> {to_string(key), value} end)

  defp label(workout), do: Map.get(workout, :title) || "WOD"
end
