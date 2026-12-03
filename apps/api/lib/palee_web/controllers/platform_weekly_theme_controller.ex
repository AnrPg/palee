defmodule PaleeWeb.PlatformWeeklyThemeController do
  @moduledoc "ADR-1000: the Palee team writes the Feed's weekly themes and athlete of the week."

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias OpenApiSpex.{MediaType, Parameter, RequestBody, Schema}
  alias Palee.Application.WeeklyThemes
  alias Palee.Journal.Domain.ThemeTemplates
  alias PaleeWeb.Schemas.JournalNudges, as: Schemas

  action_fallback PaleeWeb.FallbackController

  tags(["Platform"])
  security([%{"bearerAuth" => []}])

  plug OpenApiSpex.Plug.CastAndValidate, json_render_error_v2: true

  operation(:index,
    summary: "Weekly themes from four weeks ago on",
    responses: [ok: {"Themes", "application/json", Schemas.admin_theme_list()}]
  )

  def index(conn, _params) do
    with {:ok, themes} <- WeeklyThemes.list(),
         do: json(conn, %{themes: Enum.map(themes, &Schemas.render_admin_theme/1)})
  end

  operation(:templates,
    summary: "Ready themes and athlete-story patterns to start a week from",
    responses: [ok: {"Templates", "application/json", Schemas.theme_templates()}]
  )

  def templates(conn, _params),
    do:
      json(conn, %{
        themes: ThemeTemplates.list(),
        athlete_stories: ThemeTemplates.athlete_stories()
      })

  operation(:upsert,
    summary: "Write a week's theme (the same Monday replaces it)",
    request_body: %RequestBody{
      required: true,
      content: %{"application/json" => %MediaType{schema: Schemas.admin_theme_request()}}
    },
    responses: [ok: {"Theme", "application/json", Schemas.admin_theme()}]
  )

  def upsert(conn, _params) do
    with {:ok, theme} <- WeeklyThemes.put(conn.assigns.user_context, conn.body_params),
         do: json(conn, Schemas.render_admin_theme(theme))
  end

  operation(:delete,
    summary: "Remove a week's theme",
    parameters: [
      %Parameter{
        name: :id,
        in: :path,
        required: true,
        schema: %Schema{type: :string, format: :uuid}
      }
    ],
    responses: [no_content: {"Removed", "application/json", %Schema{type: :object}}]
  )

  def delete(conn, %{id: id}) do
    with :ok <- WeeklyThemes.delete(id), do: send_resp(conn, :no_content, "")
  end
end
