defmodule Palee.Catalog.Cache do
  @moduledoc """
  ADR-560: loads the reference catalog copy at boot and polls the stored
  revision every `:reference_catalog_poll_ms` (off when `nil`), so a change
  made on one pod reaches every pod without clustering.

  Whenever it loads a copy (at boot, or a newer revision), the catalog's
  exercise-name documents are pushed to the search index in the background,
  so a catalog change made by a migration (a renamed exercise, a new alias)
  reaches the suggestions without a manual reindex. The push is an idempotent
  upsert and best-effort (a failure is logged; the next load repeats it).
  """

  use GenServer

  require Logger

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    Palee.Catalog.refresh()
    sync_search()
    schedule()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:poll, state) do
    case Palee.Catalog.refresh_if_stale() do
      {:error, reason} ->
        Logger.warning("reference catalog: revision check failed: #{inspect(reason)}")

      :refreshed ->
        sync_search()

      :unchanged ->
        :ok
    end

    schedule()
    {:noreply, state}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp sync_search do
    if Application.get_env(:palee, :reference_catalog_sync_search, true) do
      Task.start(fn ->
        Palee.Application.ExerciseNameIndex.refresh_catalog(
          Palee.Workouts.exercise_catalog_documents()
        )
      end)
    end

    :ok
  end

  defp schedule do
    case Application.get_env(:palee, :reference_catalog_poll_ms) do
      ms when is_integer(ms) and ms > 0 -> Process.send_after(self(), :poll, ms)
      _off -> :ok
    end
  end
end
