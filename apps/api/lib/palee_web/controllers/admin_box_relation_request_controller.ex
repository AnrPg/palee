defmodule PaleeWeb.AdminBoxRelationRequestController do
  @moduledoc "ADR-871: the staff answer requests for another relation with the box (Χρήστες)."

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias Palee.Application.BoxRelations
  alias PaleeWeb.Schemas.BoxRelations, as: S
  alias OpenApiSpex.{Parameter, Schema}

  action_fallback PaleeWeb.FallbackController

  tags(["Box relations"])
  security([%{"bearerAuth" => []}])

  @id %Parameter{
    name: :id,
    in: :path,
    required: true,
    schema: %Schema{type: :string, format: :uuid}
  }
  @refused [
    not_found: {"No such request", "application/json", %Schema{type: :object}},
    conflict: {"Already answered", "application/json", %Schema{type: :object}}
  ]

  operation(:index,
    summary: "Requests for another relation waiting for an answer, oldest first",
    responses: [ok: {"Requests", "application/json", S.staff_list()}]
  )

  def index(conn, _params),
    do: json(conn, %{requests: BoxRelations.list(conn.assigns.tenant_context)})

  operation(:accept,
    summary: "Accept a request: the relation changes now, or on its start day",
    parameters: [@id],
    responses: [ok: {"Request", "application/json", S.staff_response()}] ++ @refused
  )

  def accept(conn, %{"id" => id}), do: decide(conn, id, "accept")

  operation(:decline,
    summary: "Decline a request",
    parameters: [@id],
    responses: [ok: {"Request", "application/json", S.staff_response()}] ++ @refused
  )

  def decline(conn, %{"id" => id}), do: decide(conn, id, "decline")

  defp decide(conn, id, action) do
    with {:ok, request} <- BoxRelations.decide(conn.assigns.tenant_context, id, action),
         do: json(conn, %{request: request})
  end
end
