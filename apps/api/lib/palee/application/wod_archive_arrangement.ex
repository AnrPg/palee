defmodule Palee.Application.WodArchiveArrangement do
  @moduledoc """
  ADR-920: the person arranges their own «Αρχείο WOD»: folders (new,
  rename, icon, move, delete), moving or copying items into a folder
  (picks 4: «Μετακίνηση» and «Αντιγραφή σε φάκελο»), taking a copy out
  of a folder, and hiding items or bringing them back (pick 5). The WODs
  stay the coach's; only the person's view of them changes.
  """

  alias Palee.Workouts.Domain.WodArchiveItem
  alias Palee.Workouts.WodArchiveStore

  def create_folder(%{user_id: user_id}, params) do
    with {:ok, attrs} <- folder_attrs(params, true),
         do: WodArchiveStore.create_folder(user_id, attrs)
  end

  def update_folder(%{user_id: user_id}, id, params) do
    with {:ok, id} <- uuid(id),
         {:ok, attrs} <- folder_attrs(params, false),
         do: WodArchiveStore.update_folder(user_id, id, attrs)
  end

  def delete_folder(%{user_id: user_id}, id) do
    with {:ok, id} <- uuid(id), do: WodArchiveStore.delete_folder(user_id, id)
  end

  @doc "`mode`: `move` (the default) or `copy`; `folder_id` nil = back to its automatic folder."
  def place(%{user_id: user_id}, params) do
    with {:ok, keys} <- keys(params),
         {:ok, folder_id} <- folder_id(value(params, "folder_id")),
         {:ok, mode} <- mode(value(params, "mode")),
         :ok <- WodArchiveStore.place(user_id, keys, folder_id, mode),
         do: {:ok, WodArchiveStore.arrangement(user_id)}
  end

  def unplace(%{user_id: user_id}, params) do
    with {:ok, keys} <- keys(params),
         {:ok, folder_id} <- uuid(value(params, "folder_id")),
         :ok <- WodArchiveStore.unplace(user_id, keys, folder_id),
         do: {:ok, WodArchiveStore.arrangement(user_id)}
  end

  def set_hidden(%{user_id: user_id}, params) do
    with {:ok, keys} <- keys(params),
         hidden? when is_boolean(hidden?) <- value(params, "hidden"),
         :ok <- WodArchiveStore.set_hidden(user_id, keys, hidden?) do
      {:ok, WodArchiveStore.arrangement(user_id)}
    else
      {:error, _reason} = error -> error
      _not_boolean -> {:error, :bad_request}
    end
  end

  defp folder_attrs(params, new?) do
    attrs =
      [{"name", :name}, {"icon", :icon}, {"parent_id", :parent_id}, {"position", :position}]
      |> Enum.filter(fn {key, _field} -> Map.has_key?(params || %{}, key) end)
      |> Map.new(fn {key, field} -> {field, value(params, key)} end)

    cond do
      new? and not is_binary(attrs[:name]) ->
        {:error, :bad_request}

      Map.has_key?(attrs, :parent_id) and optional_uuid(attrs[:parent_id]) == :error ->
        {:error, :bad_request}

      true ->
        {:ok, attrs}
    end
    |> case do
      {:ok, attrs} -> {:ok, normalize_parent(attrs)}
      error -> error
    end
  end

  defp normalize_parent(%{parent_id: parent_id} = attrs) do
    {:ok, parent_id} = optional_uuid(parent_id)
    %{attrs | parent_id: parent_id}
  end

  defp normalize_parent(attrs), do: attrs

  defp keys(params) do
    case WodArchiveItem.parse_keys(value(params, "keys")) do
      {:ok, keys} -> {:ok, keys}
      :error -> {:error, :bad_request}
    end
  end

  defp mode(nil), do: {:ok, :move}
  defp mode("move"), do: {:ok, :move}
  defp mode("copy"), do: {:ok, :copy}
  defp mode(_other), do: {:error, :bad_request}

  defp uuid(value) do
    case Ecto.UUID.cast(value || "") do
      {:ok, id} -> {:ok, id}
      :error -> {:error, :bad_request}
    end
  end

  defp folder_id(value) do
    case optional_uuid(value) do
      {:ok, id} -> {:ok, id}
      :error -> {:error, :bad_request}
    end
  end

  defp optional_uuid(nil), do: {:ok, nil}
  defp optional_uuid(""), do: {:ok, nil}

  defp optional_uuid(value) do
    case uuid(value) do
      {:ok, id} -> {:ok, id}
      _error -> :error
    end
  end

  defp value(params, key) when is_map(params), do: Map.get(params, key)
  defp value(_params, _key), do: nil
end
