defmodule Palee.Infrastructure.Observability.StartupReportLog do
  @moduledoc """
  ADR-881: a failed start of the web app becomes a log line (the details) and
  a metric (`palee_web_startup_failures_total` by cause, browser and system),
  so a release that breaks a browser shows on the dashboards at once.
  """

  @behaviour Palee.Application.Ports.StartupReports

  require Logger

  alias Palee.Application.StartupReports.Report

  @impl true
  def record(%Report{} = report) do
    :telemetry.execute([:palee, :web, :startup_failure], %{count: 1}, %{
      cause: report.cause,
      browser: report.browser || "other",
      os: report.os || "other"
    })

    Logger.warning(fn -> "web_startup_failure " <> describe(report) end)

    :ok
  end

  defp describe(report) do
    report
    |> Map.from_struct()
    |> Enum.reject(fn {_key, value} -> value in [nil, []] end)
    |> Enum.map_join(" ", fn {key, value} -> "#{key}=#{inspect(value)}" end)
  end
end
