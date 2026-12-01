defmodule Palee.Workouts.WodArchiveStore do
  @moduledoc """
  Facade over the configured `Workouts.Ports.WodArchiveStore` adapter
  (ADR-920). Every call runs in the person's own session.
  """

  @behaviour Palee.Workouts.Ports.WodArchiveStore

  alias Palee.Infrastructure.Tenancy.RepoContext

  defp adapter, do: Application.fetch_env!(:palee, :wod_archive_store)

  defp own(user_id, function, args),
    do:
      RepoContext.run(%{user_id: user_id}, fn ->
        apply(adapter(), function, [user_id | args])
      end)

  @impl true
  def arrangement(user_id), do: own(user_id, :arrangement, [])

  @impl true
  def create_folder(user_id, attrs), do: own(user_id, :create_folder, [attrs])

  @impl true
  def update_folder(user_id, id, attrs), do: own(user_id, :update_folder, [id, attrs])

  @impl true
  def delete_folder(user_id, id), do: own(user_id, :delete_folder, [id])

  @impl true
  def place(user_id, keys, folder_id, mode), do: own(user_id, :place, [keys, folder_id, mode])

  @impl true
  def unplace(user_id, keys, folder_id), do: own(user_id, :unplace, [keys, folder_id])

  @impl true
  def set_hidden(user_id, keys, hidden?), do: own(user_id, :set_hidden, [keys, hidden?])
end
