defmodule PaleeWeb.StartupReportController do
  @moduledoc """
  ADR-881: the web app's start-up guard reports a start that failed (sent with
  `navigator.sendBeacon`, before the app or any sign-in exists). Public and
  rate limited per address; a report it cannot read is answered the same way,
  since the browser does not wait for the answer anyway.
  """

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias OpenApiSpex.Schema
  alias Palee.Application.StartupReports
  alias Palee.Application.StartupReports.Report

  tags(["Health"])

  operation(:create,
    summary: "Report a failed start of the web app",
    description:
      "Sent by the web app's start-up guard when the app could not start in this browser: " <>
        "the cause it found, the browser and system, and the first error. Unknown values are dropped.",
    request_body:
      {"Startup failure", "application/json",
       %Schema{
         type: :object,
         properties: %{
           cause: %Schema{type: :string, enum: Report.causes()},
           code: %Schema{
             type: :string,
             maxLength: 12,
             description: "Shown to the person, to quote"
           },
           path: %Schema{type: :string, nullable: true},
           user_agent: %Schema{type: :string, nullable: true},
           os: %Schema{type: :string, nullable: true},
           os_version: %Schema{type: :string, nullable: true},
           browser: %Schema{type: :string, nullable: true},
           browser_version: %Schema{type: :integer, nullable: true},
           online: %Schema{type: :boolean, nullable: true},
           missing: %Schema{type: :array, items: %Schema{type: :string}},
           error_kind: %Schema{type: :string, nullable: true},
           error_message: %Schema{type: :string, nullable: true},
           error_source: %Schema{type: :string, nullable: true},
           error_count: %Schema{type: :integer, nullable: true},
           locale: %Schema{type: :string, nullable: true}
         },
         required: [:cause]
       }},
    responses: [no_content: "Received"]
  )

  def create(conn, params) do
    _ = StartupReports.record(Map.drop(params, ["_format"]))
    send_resp(conn, :no_content, "")
  end
end
