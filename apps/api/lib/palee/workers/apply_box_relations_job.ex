defmodule Palee.Workers.ApplyBoxRelationsJob do
  @moduledoc """
  ADR-871: hourly, applies every accepted change of relation with a box whose
  day came (one that waited for the person's last booked class).
  """

  use Oban.Worker, queue: :analytics, max_attempts: 3, unique: [period: 300]

  require Logger

  alias Palee.Application.BoxRelations
  alias Palee.Organizations

  @impl Oban.Worker
  def perform(_job) do
    Organizations.list_active_organizations_for_system()
    |> Enum.each(fn %{organization: organization} -> run(%{organization_id: organization.id}) end)

    :ok
  end

  @doc "Runs the job for one organization (`context` carries its id)."
  def run(context, today \\ nil) do
    BoxRelations.apply_due(context, today)
  rescue
    error ->
      Logger.error(
        "box relation changes failed for #{context.organization_id}: #{Exception.message(error)}"
      )

      :error
  end
end
