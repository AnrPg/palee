defmodule Palee.Application.Ports.StartupReports do
  @moduledoc "ADR-881: where a browser's failed start is recorded."

  alias Palee.Application.StartupReports.Report

  @callback record(Report.t()) :: :ok
end
