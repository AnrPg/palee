defmodule Palee.Application.Undo.Workouts.Wods do
  @moduledoc """
  ADR-860: undo of a WOD's library changes: its folder (moved), its icon
  and its benchmark tag (`workout.update`), and a WOD made new, duplicated
  or copied.

  A new WOD is taken back by taking it out of the library (it becomes a
  personal WOD, as a programme's frozen copies are, and leaves its folder),
  never by deleting it: whatever came to use it since (a class, a day's WOD,
  an assignment, a programme, a box screen, a log entry) keeps working and
  nobody is told. Doing it again puts the same WOD back in the library, in
  the folder it left (a conflict when that folder is gone). Both refuse when
  the WOD was edited since (its content, goals or the exercise links the
  coach confirmed or rejected in it).

  Every change sends the staff's library screens the same refresh a WOD's
  icon change sends (`admin_workouts`).
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]
  import Palee.Application.Undo.Workouts, only: [allowed: 2, offer: 4]

  alias Palee.Application.{BroadcastUserSync, SetWorkoutBenchmark, SetWorkoutIcon}
  alias Palee.{Organizations, Workouts}
  alias Palee.Workouts.Domain.FreeTextDocument

  @impl true
  def reversible_keys do
    %{
      "workout.update" => ~w(workout.place workout.icon workout.benchmark),
      "workout.create" => ~w(workout.hide workout.show),
      "workout.duplicate" => ~w(workout.hide workout.show),
      "workout.copy" => ~w(workout.hide workout.show)
    }
  end

  # ── Offers (from the routes' controller actions) ──────────────────────────

  @doc "The WOD as it is now (`nil` when unknown), before a change."
  def before(context, id) when is_binary(id), do: Workouts.get_workout_for_admin(context, id)
  def before(_context, _id), do: nil

  @doc "A WOD made new (created, duplicated or filed as a copy) in the library."
  def offer_new(context, %{id: id}) do
    with %{} = workout <- Workouts.get_workout_for_admin(context, id),
         %{library_visibility: "shared"} <- place_of(context, id) do
      args = %{id: id, fingerprint: fingerprint(context, workout)}

      offer({"workout.hide", args}, {"workout.show", args}, label(workout), %{id: id})
    end

    :ok
  end

  def offer_moved(nil, _after), do: :ok

  def offer_moved(before, %{id: id} = now) do
    was = place(before)
    is = place(now)

    unless was == is do
      offer(
        {"workout.place", Map.merge(was, %{id: id, expect: is})},
        {"workout.place", Map.merge(is, %{id: id, expect: was})},
        label(before),
        %{id: id}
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
        label(before),
        %{id: before.id}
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
        label(before),
        %{id: before.id}
      )
    end

    :ok
  end

  # ── Operations ────────────────────────────────────────────────────────────

  @impl true
  def run("workout.hide", args, context), do: visibility(context, args, "shared", "personal")
  def run("workout.show", args, context), do: visibility(context, args, "personal", "shared")

  def run("workout.place", %{"id" => id, "expect" => expected} = args, context) do
    folder_id = args["folder_id"]

    with {:ok, workout} <- workout(context, id),
         :ok <- expect(stringified(place(workout)) == expected),
         :ok <- expect(is_nil(folder_id) or folder?(context, folder_id)),
         {:ok, _metadata} <-
           Workouts.update_library_metadata(context, id, %{
             folder_id: folder_id,
             awaiting_filing: args["awaiting_filing"] == true
           }) do
      refresh(context, id)
      {:ok, %{}}
    end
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

  # In or out of the library, if it is still the WOD the action made. Out,
  # it also leaves its folder (an emptied folder can then be taken back too)
  # and the folder goes into the arguments of the way back in.
  defp visibility(context, %{"id" => id, "fingerprint" => fingerprint} = args, from, to) do
    with {:ok, workout} <- workout(context, id),
         %{library_visibility: ^from} = place <- place_of(context, id) || {:error, :conflict},
         :ok <- expect(fingerprint(context, workout) == fingerprint),
         {:ok, folder_id} <- folder_after(context, to, place, args),
         {:ok, _metadata} <-
           Workouts.update_library_metadata(context, id, %{
             library_visibility: to,
             folder_id: folder_id
           }) do
      refresh(context, id)
      {:ok, if(to == "personal", do: %{"folder_id" => place.folder_id}, else: %{})}
    else
      %{library_visibility: _other} -> {:error, :conflict}
      error -> error
    end
  end

  defp visibility(_context, _args, _from, _to), do: {:error, :invalid_undo_arguments}

  defp folder_after(_context, "personal", _place, _args), do: {:ok, nil}

  defp folder_after(context, "shared", _place, %{"folder_id" => folder_id})
       when is_binary(folder_id) do
    with :ok <- expect(folder?(context, folder_id)), do: {:ok, folder_id}
  end

  defp folder_after(_context, "shared", place, _args), do: {:ok, place.folder_id}

  # Other open library screens of the staff refresh, as after an icon change.
  defp refresh(%{organization_id: organization_id}, workout_id) do
    organization_id
    |> Organizations.list_staff_user_ids()
    |> BroadcastUserSync.for_users(["admin_workouts"],
      reason: "workout_library_changed",
      payload: %{workout_id: workout_id}
    )
  end

  defp workout(context, id) do
    with :ok <- allowed(context, [:manage_workouts]) do
      case before(context, id) do
        nil -> {:error, :not_found}
        workout -> {:ok, workout}
      end
    end
  end

  defp place_of(context, id), do: context |> Workouts.library_places([id]) |> Map.get(id)

  defp folder?(context, id), do: Enum.any?(Workouts.list_folders(context), &(&1.id == id))

  # What a WOD reads as, with its goals and the exercise links stored in it
  # (confirmed, or rejected: a link without an exercise): edited since, it
  # is no longer the one the action made. Only what is stored on the WOD
  # counts, never what the matcher would find now (the catalogue and the
  # box's match memory change without the WOD changing).
  defp fingerprint(context, workout) do
    content =
      Enum.map(
        [:title, :status, :draft_data, :dsl_source_revision, :free_text_body, :dsl_source],
        &Map.get(workout, &1)
      )

    [content, Workouts.get_workout_goals(context, workout.id), links(workout)]
    |> :erlang.term_to_binary([:deterministic])
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  # The published document's links; a draft's are inside `draft_data`.
  defp links(workout) do
    for line <- FreeTextDocument.lines(Map.get(workout, :free_text_document)),
        link <- line.links,
        do: Map.take(link, [:from, :to, :text, :ref, :checked])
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
