defmodule PaleeWeb.JournalNudgeController do
  @moduledoc """
  ADR-1000: the Feed card (with ✕), the Journal summary («Η εβδομάδα σου»,
  streak, memories), «Υπενθυμίσεις Journal» and this week's Palee theme.
  """

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias OpenApiSpex.{MediaType, RequestBody, Schema}
  alias Palee.Application.{JournalNudges, WeeklyThemes}
  alias PaleeWeb.Schemas.JournalNudges, as: Schemas

  action_fallback PaleeWeb.FallbackController

  tags(["Journal"])
  security([%{"bearerAuth" => []}])

  plug(OpenApiSpex.Plug.CastAndValidate, json_render_error_v2: true)

  operation(:prompt,
    summary: "The Feed card to show now (one a day; null for none)",
    responses: [ok: {"Card", "application/json", Schemas.card_response()}]
  )

  def prompt(conn, _params) do
    with {:ok, card} <- JournalNudges.card(conn.assigns.user_context),
         do: json(conn, %{card: card})
  end

  operation(:dismiss_prompt,
    summary: "✕ on the Feed card: no card until tomorrow, and not this kind for 3 days",
    responses: [no_content: {"Closed", "application/json", %Schema{type: :object}}]
  )

  def dismiss_prompt(conn, _params) do
    :ok = JournalNudges.dismiss_card(conn.assigns.user_context)
    send_resp(conn, :no_content, "")
  end

  operation(:summary,
    summary: "Weekly streak with its pass, this week's numbers and memories",
    responses: [ok: {"Summary", "application/json", Schemas.summary()}]
  )

  def summary(conn, _params) do
    with {:ok, summary} <- JournalNudges.summary(conn.assigns.user_context),
         do: json(conn, summary)
  end

  operation(:reminders,
    summary: "«Υπενθυμίσεις Journal»: how often",
    responses: [ok: {"Reminders", "application/json", Schemas.reminders()}]
  )

  def reminders(conn, _params) do
    with {:ok, frequency} <- JournalNudges.frequency(conn.assigns.user_context),
         do: json(conn, %{frequency: frequency})
  end

  operation(:put_reminders,
    summary: "Set how often Journal reminders come",
    request_body: %RequestBody{
      required: true,
      content: %{"application/json" => %MediaType{schema: Schemas.reminders()}}
    },
    responses: [ok: {"Reminders", "application/json", Schemas.reminders()}]
  )

  def put_reminders(conn, _params) do
    with {:ok, frequency} <-
           JournalNudges.put_frequency(conn.assigns.user_context, conn.body_params.frequency),
         do: json(conn, %{frequency: frequency})
  end

  operation(:theme,
    summary: "This week's Palee theme (the Feed's Palee tier), in your language",
    tags: ["Community"],
    responses: [ok: {"Theme", "application/json", Schemas.theme_response()}]
  )

  def theme(conn, _params) do
    with {:ok, theme} <- WeeklyThemes.current(conn.assigns.user_context),
         do: json(conn, %{theme: theme})
  end
end
