defmodule Palee.Application.StartupReports do
  @moduledoc """
  ADR-881: a browser whose start of the web app failed says why (the cause
  the start-up guard found, the browser and the first error). Recorded for
  the team through the configured port; nothing is stored per person.
  """

  alias Palee.Application.StartupReports.Report

  @spec record(map()) :: :ok | {:error, :invalid_cause}
  def record(params) do
    with {:ok, report} <- Report.new(params) do
      sink().record(report)
    end
  end

  defp sink, do: Application.fetch_env!(:palee, :startup_reports)
end
