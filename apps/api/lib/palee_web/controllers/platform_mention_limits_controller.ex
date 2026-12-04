defmodule PaleeWeb.PlatformMentionLimitsController do
  @moduledoc """
  ADR-1040 §2.6: the @mention limits the Palee team sets from /platform
  without a release (tags per text, `@all` per person per day, tag
  notifications per person per hour).
  """

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias OpenApiSpex.Schema
  alias Palee.Application.Mentions

  action_fallback PaleeWeb.FallbackController

  tags(["Platform"])
  security([%{"bearerAuth" => []}])

  plug OpenApiSpex.Plug.CastAndValidate, json_render_error_v2: true

  @limits %Schema{
    title: "MentionLimits",
    type: :object,
    required: [:max_per_text, :all_daily_limit, :hourly_notifications],
    properties: %{
      max_per_text: %Schema{type: :integer, minimum: 1, maximum: 100},
      all_daily_limit: %Schema{type: :integer, minimum: 0, maximum: 50},
      hourly_notifications: %Schema{type: :integer, minimum: 1, maximum: 1000}
    }
  }

  @limits_body %Schema{
    title: "MentionLimitsRequest",
    type: :object,
    properties: @limits.properties
  }

  operation(:show,
    summary: "The @mention limits in force",
    responses: [ok: {"Limits", "application/json", @limits}]
  )

  def show(conn, _params), do: json(conn, Mentions.limits())

  operation(:update,
    summary: "Change the @mention limits; limits not sent stay as they are",
    request_body: {"Limits", "application/json", @limits_body},
    responses: [ok: {"Limits", "application/json", @limits}]
  )

  def update(conn, _params) do
    with {:ok, limits} <-
           Mentions.put_limits(conn.body_params, conn.assigns.platform_context.user_id),
         do: json(conn, limits)
  end
end
