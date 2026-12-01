defmodule PaleeWeb.MyInterestsController do
  @moduledoc "«Τι κάνεις»: the current person's disciplines, levels and «Άλλο» (ADR-183, ADR-950)."

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias Palee.Application.MyInterests
  alias PaleeWeb.Schemas.Interests, as: S

  action_fallback PaleeWeb.FallbackController

  tags(["Interests"])
  security([%{"bearerAuth" => []}])

  operation(:show,
    summary: "Your disciplines, their levels and «Άλλο» (empty until you say)",
    responses: [ok: {"Interests", "application/json", S.response()}]
  )

  def show(conn, _params) do
    with {:ok, result} <- MyInterests.get(conn.assigns.user_context), do: json(conn, result)
  end

  operation(:update,
    summary: "Replace your disciplines, their levels and «Άλλο»",
    request_body: S.body(S.interests()),
    responses: [ok: {"Interests", "application/json", S.response()}]
  )

  def update(conn, _params) do
    with {:ok, result} <- MyInterests.put(conn.assigns.user_context, conn.body_params),
         do: json(conn, result)
  end

  operation(:catalogue,
    summary: "What «Τι κάνεις» offers: groups, the Palee team's additions, the most popular",
    responses: [ok: {"Catalogue", "application/json", S.catalogue()}]
  )

  def catalogue(conn, _params) do
    conn
    |> put_resp_header("cache-control", "private, max-age=600")
    |> json(MyInterests.catalogue())
  end
end
