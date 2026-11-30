defmodule Palee.Application.Undo.Workouts.Library do
  @moduledoc """
  ADR-860: undo in the workout library: folders made, renamed, moved and
  deleted (a deleted folder comes back as a new folder with its subfolders
  and WODs moved back in), the box's workout types renamed, re-familied or
  hidden, and on-demand videos (a new video is taken back by archiving it).
  Something gone since is refused (`:not_found`); something changed since,
  or a folder to go back into that is gone, is a conflict. Deleting a folder
  again (redo) refuses when what it holds changed since it came back.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]
  import Palee.Application.Undo.Workouts, only: [allowed: 2, offer: 3, offer: 4]

  alias Palee.Application.WorkoutKinds
  alias Palee.{Content, Workouts}
  alias Palee.Workouts.WorkoutKindStore

  @video_fields ~w(title description video_url duration_minutes tags)
  @kind_fields ~w(label family hidden)

  @impl true
  def reversible_keys do
    %{
      "workout_folder.create" => ~w(workout_folder.delete workout_folder.create),
      "workout_folder.update" => ~w(workout_folder.update),
      "workout_folder.delete" => ~w(workout_folder.create workout_folder.delete),
      "workout_type.update" => ~w(workout_type.update),
      "video.create" => ~w(video.archive video.restore),
      "video.archive" => ~w(video.restore video.archive),
      "video.update" => ~w(video.update),
      "video.publish" => ~w(video.publish)
    }
  end

  # ── Offers (from the routes' controller actions) ──────────────────────────

  @doc "A folder was made: taking it back deletes it while it is still empty."
  def offer_folder_created(%{system_key: key}) when is_binary(key), do: :ok

  def offer_folder_created(folder) do
    offer(
      {"workout_folder.delete", %{id: folder.id, name: folder.name, empty: true}},
      {"workout_folder.create", %{name: folder.name, parent_id: folder.parent_id}},
      folder.name,
      %{id: folder.id}
    )
  end

  @doc "A folder was renamed or moved: the name and place before come back."
  def offer_folder_updated(%{system_key: key}, _after) when is_binary(key), do: :ok

  def offer_folder_updated(before, folder) do
    was = %{name: before.name, parent_id: before.parent_id}
    now = %{name: folder.name, parent_id: folder.parent_id}

    unless was == now do
      offer(
        {"workout_folder.update", Map.merge(was, %{id: folder.id, expect: now})},
        {"workout_folder.update", Map.merge(now, %{id: folder.id, expect: was})},
        folder.name
      )
    end

    :ok
  end

  @doc "What a folder holds before it is deleted (its contents move to its parent)."
  def folder_contents(context, id), do: Workouts.folder_contents(context, id)

  @doc "A folder was deleted: it comes back with what it held."
  def offer_folder_deleted(%{system_key: key}, _contents) when is_binary(key), do: :ok

  def offer_folder_deleted(folder, contents) do
    offer(
      {"workout_folder.create",
       Map.merge(contents, %{name: folder.name, parent_id: folder.parent_id})},
      {"workout_folder.delete", %{id: nil, name: folder.name}},
      folder.name
    )
  end

  @doc "A box type as it is now, before a change."
  def kind(context, id), do: WorkoutKindStore.get_box_kind(context, id)

  @doc "A box type was renamed, re-familied, hidden or shown."
  def offer_kind_updated(before, kind) do
    was = kind_values(before)
    now = kind_values(kind)

    unless was == now do
      offer(
        {"workout_type.update", Map.merge(was, %{id: kind.id, expect: now})},
        {"workout_type.update", Map.merge(now, %{id: kind.id, expect: was})},
        kind.label
      )
    end

    :ok
  end

  def offer_video_created(video),
    do: offer({"video.archive", %{id: video.id}}, {"video.restore", %{id: video.id}}, video.title)

  def offer_video_archived(%{archived_at: nil}, video),
    do: offer({"video.restore", %{id: video.id}}, {"video.archive", %{id: video.id}}, video.title)

  def offer_video_archived(_already_archived, _video), do: :ok

  def offer_video_updated(before, video, params) do
    keys = params |> Map.keys() |> Enum.map(&to_string/1) |> Enum.filter(&(&1 in @video_fields))
    was = video_values(before, keys)
    now = video_values(video, keys)

    unless was == now do
      offer(
        {"video.update", %{id: video.id, fields: was, expect: now}},
        {"video.update", %{id: video.id, fields: now, expect: was}},
        video.title
      )
    end

    :ok
  end

  def offer_video_published(before, video) do
    was = not is_nil(before.published_at)
    now = not is_nil(video.published_at)

    unless was == now do
      offer(
        {"video.publish", %{id: video.id, published: was, expect: now}},
        {"video.publish", %{id: video.id, published: now, expect: was}},
        video.title
      )
    end

    :ok
  end

  # ── Operations ────────────────────────────────────────────────────────────

  @impl true
  def run("workout_folder.delete", %{"id" => id} = args, context) when is_binary(id) do
    with :ok <- allowed(context, [:manage_workouts]),
         %{} = folder <- folder(context, id) || {:error, :not_found},
         :ok <- expect(folder.name == args["name"]),
         :ok <- expect(args["empty"] != true or empty?(context, id)),
         :ok <- expect(holds?(context, id, args["contents"])),
         :ok <- Workouts.delete_folder(context, id),
         do: {:ok, %{}}
  end

  def run("workout_folder.create", %{"name" => name} = args, context) do
    parent = args["parent_id"]

    with :ok <- allowed(context, [:manage_workouts]),
         :ok <- expect(is_nil(parent) or not is_nil(folder(context, parent))),
         {:ok, folder} <-
           Workouts.create_folder(context, context.user_id, %{
             "name" => name,
             "parent_id" => parent
           }),
         {:ok, contents} <- move_back(context, args, parent, folder.id) do
      {:ok, %{"id" => folder.id, "contents" => contents}}
    end
  end

  def run("workout_folder.update", %{"id" => id, "expect" => expected} = args, context) do
    with :ok <- allowed(context, [:manage_workouts]),
         %{} = folder <- folder(context, id) || {:error, :not_found},
         :ok <- expect(%{"name" => folder.name, "parent_id" => folder.parent_id} == expected),
         {:ok, _folder} <-
           Workouts.update_folder(context, id, %{
             "name" => args["name"],
             "parent_id" => args["parent_id"]
           }),
         do: {:ok, %{}}
  end

  def run("workout_type.update", %{"id" => id, "expect" => expected} = args, context) do
    with %{} = kind <- WorkoutKindStore.get_box_kind(context, id) || {:error, :not_found},
         :ok <- expect(kind.status != "merged" and kind_values(kind) == expected),
         {:ok, _kind} <- WorkoutKinds.update(context, id, Map.take(args, @kind_fields)),
         do: {:ok, %{}}
  end

  def run("video.archive", %{"id" => id}, context) do
    with {:ok, video} <- video(context, id),
         :ok <- expect(is_nil(video.archived_at)),
         {:ok, _video} <- Content.archive_video(context, id),
         do: {:ok, %{}}
  end

  def run("video.restore", %{"id" => id}, context) do
    with {:ok, video} <- video(context, id),
         :ok <- expect(not is_nil(video.archived_at)),
         {:ok, _video} <- Content.restore_video(context, id),
         do: {:ok, %{}}
  end

  def run("video.update", %{"id" => id, "fields" => fields, "expect" => expected}, context) do
    keys = expected |> Map.keys() |> Enum.filter(&(&1 in @video_fields))

    with {:ok, video} <- video(context, id),
         :ok <- expect(video_values(video, keys) == Map.take(expected, keys)),
         {:ok, _video} <- Content.update_video(context, id, Map.take(fields, @video_fields)),
         do: {:ok, %{}}
  end

  def run("video.publish", %{"id" => id, "published" => published, "expect" => now}, context) do
    with {:ok, video} <- video(context, id),
         :ok <- expect(not is_nil(video.published_at) == now),
         {:ok, _video} <- Content.set_video_published(context, id, published == true),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # ── Helpers ───────────────────────────────────────────────────────────────

  defp folder(context, id), do: context |> Workouts.list_folders() |> Enum.find(&(&1.id == id))

  defp empty?(context, id),
    do: folder_contents(context, id) == %{folders: [], workouts: []}

  # No contents recorded (an offer from before contents were kept): nothing
  # to compare.
  defp holds?(_context, _id, nil), do: true

  defp holds?(context, id, %{"folders" => folders, "workouts" => workouts}) do
    now = folder_contents(context, id)

    Enum.sort(now.folders) == Enum.sort(folders) and
      Enum.sort(now.workouts) == Enum.sort(workouts)
  end

  defp holds?(_context, _id, _contents), do: false

  # What the deleted folder held moved to its parent: what is still there
  # goes back in (personal WODs too); what someone moved elsewhere stays.
  # Any move that fails fails the undo (the engine rolls all of it back).
  # Answers what went back in, for the redo to check.
  defp move_back(context, args, parent, folder_id) do
    folders = context |> Workouts.list_folders() |> Map.new(&{&1.id, &1.parent_id})
    folder_ids = for id <- args["folders"] || [], Map.get(folders, id, :gone) == parent, do: id

    workout_ids =
      for {id, %{folder_id: ^parent}} <-
            Workouts.library_places(context, args["workouts"] || []),
          do: id

    with :ok <-
           each_ok(folder_ids, &Workouts.update_folder(context, &1, %{"parent_id" => folder_id})),
         :ok <-
           each_ok(
             workout_ids,
             &Workouts.update_library_metadata(context, &1, %{folder_id: folder_id})
           ),
         do: {:ok, %{"folders" => folder_ids, "workouts" => workout_ids}}
  end

  defp each_ok(ids, fun) do
    Enum.reduce_while(ids, :ok, fn id, :ok ->
      case fun.(id) do
        {:ok, _changed} -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  defp kind_values(kind),
    do: %{"label" => kind.label, "family" => kind.family, "hidden" => kind.status == "hidden"}

  defp video(context, id) do
    with :ok <- allowed(context, [:manage_content]) do
      case Content.get_video(context, id) do
        nil -> {:error, :not_found}
        video -> {:ok, video}
      end
    end
  end

  defp video_values(video, keys),
    do: Map.new(keys, &{&1, Map.get(video, String.to_existing_atom(&1))})
end
