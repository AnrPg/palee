defmodule PaleeWeb.BoxRelationController do
  @moduledoc """
  ADR-871: the person's relation with each of their boxes (Εγώ › «Τα box και
  τα clubs μου»), and changing it.
  """

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias Palee.Application.BoxRelations
  alias PaleeWeb.Schemas.BoxRelations, as: S
  alias OpenApiSpex.{Parameter, Schema}

  action_fallback PaleeWeb.FallbackController

  tags(["Box relations"])
  security([%{"bearerAuth" => []}])

  plug OpenApiSpex.Plug.CastAndValidate, json_render_error_v2: true

  @slug %Parameter{
    name: :slug,
    in: :path,
    required: true,
    description: "The slug of one of your boxes",
    schema: %Schema{type: :string, maxLength: 120}
  }
  @refused [
    not_found:
      {"Not one of your boxes, or no open request", "application/json", %Schema{type: :object}},
    conflict:
      {"A request is already open, or was answered", "application/json", %Schema{type: :object}},
    unprocessable_entity: {"Refused", "application/json", %Schema{type: :object}}
  ]

  operation(:index,
    summary: "Your relation with each box you are a client of",
    responses: [ok: {"Boxes", "application/json", S.mine_list()}]
  )

  def index(conn, _params), do: json(conn, %{boxes: BoxRelations.mine(account(conn))})

  operation(:change,
    summary: "Change your relation with a box",
    description:
      "Applies at once when your active packages already cover it; otherwise the box's staff answer a request.",
    parameters: [@slug],
    request_body: {"Change", "application/json", S.change_body(), required: true},
    responses: [ok: {"Result", "application/json", S.change_response()}] ++ @refused
  )

  def change(conn, %{slug: slug}) do
    body = conn.body_params

    with {:ok, result} <-
           BoxRelations.change(account(conn), slug, Map.get(body, :relation),
             after_bookings: Map.get(body, :after_bookings) == true
           ),
         do: json(conn, result)
  end

  operation(:cancel,
    summary: "Withdraw your open request for another relation",
    parameters: [@slug],
    responses: [ok: {"Box", "application/json", S.cancel_response()}] ++ @refused
  )

  def cancel(conn, %{slug: slug}) do
    with {:ok, result} <- BoxRelations.cancel(account(conn), slug), do: json(conn, result)
  end

  defp account(conn), do: conn.assigns.user_context.account
end
