defmodule PaleeWeb.MentionController do
  @moduledoc "ADR-1040: the @mention list under the caret, and «Αφαίρεση tag»."

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias OpenApiSpex.{Parameter, Schema}
  alias Palee.Application.Mentions
  alias PaleeWeb.Schemas.Mentions, as: Schemas

  action_fallback PaleeWeb.FallbackController

  tags(["Mentions"])
  security([%{"bearerAuth" => []}])

  plug(OpenApiSpex.Plug.CastAndValidate, json_render_error_v2: true)

  operation(:suggest,
    summary: "People to tag (who admit a tag from you) and the group tags the field takes",
    parameters: [
      %Parameter{
        name: :q,
        in: :query,
        required: false,
        schema: %Schema{type: :string, maxLength: 80},
        description: "What follows the @; empty offers your Buddies"
      },
      %Parameter{
        name: :kind,
        in: :query,
        required: false,
        schema: %Schema{type: :string, enum: Palee.Mentions.source_kinds()},
        description: "The field being written (decides the group tags offered)"
      },
      %Parameter{
        name: :all,
        in: :query,
        required: false,
        schema: %Schema{type: :boolean},
        description: "The field lets you write `@all` (checked again when saving)"
      },
      %Parameter{
        name: :organization_slug,
        in: :query,
        required: false,
        schema: %Schema{type: :string, maxLength: 120},
        description: "The box the text belongs to, for `@class` (its classes you may speak to)"
      }
    ],
    responses: [ok: {"Suggestions", "application/json", Schemas.suggest_response()}]
  )

  def suggest(conn, params) do
    with {:ok, result} <-
           Mentions.suggest(conn.assigns.user_context, Map.get(params, :q),
             kind: Map.get(params, :kind),
             may_all?: Map.get(params, :all, false),
             organization_slug: Map.get(params, :organization_slug)
           ),
         do: json(conn, result)
  end

  operation(:untag,
    summary: "«Αφαίρεση tag»: take your own tag off a text",
    parameters: [
      %Parameter{
        name: :kind,
        in: :path,
        required: true,
        schema: %Schema{type: :string, enum: Palee.Mentions.source_kinds()},
        description: "The kind of text (club_post, profile_comment, …)"
      },
      %Parameter{
        name: :source_id,
        in: :path,
        required: true,
        schema: %Schema{type: :string, format: :uuid},
        description: "The post, comment, event … you are tagged in"
      }
    ],
    responses: [no_content: {"Removed", "application/json", %Schema{type: :object}}]
  )

  def untag(conn, %{kind: kind, source_id: source_id}) do
    with :ok <- Mentions.untag(conn.assigns.user_context, kind, source_id),
         do: send_resp(conn, :no_content, "")
  end
end
