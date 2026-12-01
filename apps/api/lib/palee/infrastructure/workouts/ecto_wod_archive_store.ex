defmodule Palee.Infrastructure.Workouts.EctoWodArchiveStore do
  @moduledoc """
  ADR-920: the person's arrangement of their «Αρχείο WOD» in Postgres.
  Runs inside the person's own session; row security admits only their rows.
  """

  @behaviour Palee.Workouts.Ports.WodArchiveStore

  import Ecto.Query

  alias Palee.Repo
  alias Palee.Workouts.WodArchive.{Folder, HiddenItem, Placement}

  @impl true
  def arrangement(user_id) do
    %{
      folders:
        Folder
        |> where([folder], folder.user_id == ^user_id)
        |> order_by([folder], asc: folder.position, asc: folder.inserted_at)
        |> Repo.all()
        |> Enum.map(&folder/1),
      placements:
        Placement
        |> where([placement], placement.user_id == ^user_id)
        |> select([placement], %{item_key: placement.item_key, folder_id: placement.folder_id})
        |> Repo.all(),
      hidden:
        HiddenItem
        |> where([hidden], hidden.user_id == ^user_id)
        |> select([hidden], %{item_key: hidden.item_key, hidden_at: hidden.hidden_at})
        |> Repo.all()
    }
  end

  @impl true
  def create_folder(user_id, attrs) do
    with :ok <- own_parent(user_id, attrs[:parent_id]),
         {:ok, row} <-
           attrs
           |> Map.put(:user_id, user_id)
           |> Folder.changeset()
           |> Repo.insert(),
         do: {:ok, folder(row)}
  end

  @impl true
  def update_folder(user_id, id, attrs) do
    with %Folder{} = row <- Repo.get_by(Folder, id: id, user_id: user_id),
         :ok <- own_parent(user_id, attrs[:parent_id]),
         :ok <- not_inside_itself(user_id, id, attrs[:parent_id]),
         {:ok, row} <- row |> Folder.changeset(attrs) |> Repo.update() do
      {:ok, folder(row)}
    else
      nil -> {:error, :not_found}
      error -> error
    end
  end

  @impl true
  def delete_folder(user_id, id) do
    case Folder |> where([f], f.id == ^id and f.user_id == ^user_id) |> Repo.delete_all() do
      {1, _rows} -> :ok
      _none -> {:error, :not_found}
    end
  end

  @impl true
  def place(_user_id, [], _folder_id, _mode), do: :ok

  def place(user_id, keys, folder_id, mode) do
    with :ok <- own_folder(user_id, folder_id) do
      Repo.transaction(fn ->
        if mode == :move do
          Placement
          |> where([p], p.user_id == ^user_id and p.item_key in ^keys)
          |> Repo.delete_all()
        else
          # A copy keeps the item where it was: in its automatic folder
          # when it had no place yet.
          kept =
            Placement
            |> where([p], p.user_id == ^user_id and p.item_key in ^keys)
            |> select([p], p.item_key)
            |> Repo.all()
            |> MapSet.new()

          insert_placements(user_id, Enum.reject(keys, &MapSet.member?(kept, &1)), nil)
        end

        insert_placements(user_id, keys, folder_id)
      end)

      :ok
    end
  end

  @impl true
  def unplace(user_id, keys, folder_id) do
    Placement
    |> where([p], p.user_id == ^user_id and p.item_key in ^keys and p.folder_id == ^folder_id)
    |> Repo.delete_all()

    :ok
  end

  @impl true
  def set_hidden(_user_id, [], _hidden?), do: :ok

  def set_hidden(user_id, keys, true) do
    now = DateTime.utc_now()
    rows = Enum.map(keys, &%{user_id: user_id, item_key: &1, hidden_at: now})
    Repo.insert_all(HiddenItem, rows, on_conflict: :nothing)
    :ok
  end

  def set_hidden(user_id, keys, false) do
    HiddenItem
    |> where([h], h.user_id == ^user_id and h.item_key in ^keys)
    |> Repo.delete_all()

    :ok
  end

  defp insert_placements(_user_id, [], _folder_id), do: :ok

  defp insert_placements(user_id, keys, folder_id) do
    now = DateTime.utc_now()

    rows =
      Enum.map(keys, &%{user_id: user_id, item_key: &1, folder_id: folder_id, inserted_at: now})

    Repo.insert_all(Placement, rows, on_conflict: :nothing)
    :ok
  end

  defp own_folder(_user_id, nil), do: :ok

  defp own_folder(user_id, id) do
    if Repo.exists?(from(f in Folder, where: f.id == ^id and f.user_id == ^user_id)),
      do: :ok,
      else: {:error, :not_found}
  end

  defp own_parent(user_id, parent_id), do: own_folder(user_id, parent_id)

  # A folder cannot move into itself or into one of its own folders.
  defp not_inside_itself(_user_id, _id, nil), do: :ok

  defp not_inside_itself(user_id, id, parent_id) do
    parents =
      Folder
      |> where([f], f.user_id == ^user_id)
      |> select([f], {f.id, f.parent_id})
      |> Repo.all()
      |> Map.new()

    if ancestor?(parents, parent_id, id, 0), do: {:error, :not_found}, else: :ok
  end

  defp ancestor?(_parents, nil, _id, _depth), do: false
  defp ancestor?(_parents, _current, _id, depth) when depth > 64, do: true
  defp ancestor?(_parents, id, id, _depth), do: true

  defp ancestor?(parents, current, id, depth),
    do: ancestor?(parents, Map.get(parents, current), id, depth + 1)

  defp folder(%Folder{} = row),
    do: Map.take(row, [:id, :parent_id, :name, :icon, :position, :inserted_at])
end
