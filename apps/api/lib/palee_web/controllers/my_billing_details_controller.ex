defmodule PaleeWeb.MyBillingDetailsController do
  @moduledoc """
  Member › Ρυθμίσεις › «Στοιχεία τιμολόγησης» at one box (ADR-830): the
  billing details the member's invoices are issued to, kept by the member
  («Χρειάζομαι τιμολόγιο» at checkout keeps them too), and the ΑΦΜ look-up
  that fills them in.
  """

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias OpenApiSpex.{Parameter, Schema}
  alias Palee.Application.Fiscal.BillingDetails
  alias PaleeWeb.Schemas.Fiscal, as: F

  action_fallback PaleeWeb.FallbackController

  tags(["Member Finance"])
  security([%{"bearerAuth" => []}])

  plug PaleeWeb.Plugs.RateLimit,
       [max: 10, interval: 60_000, bucket: "my-billing-lookup"] when action == :lookup

  plug OpenApiSpex.Plug.CastAndValidate, json_render_error_v2: true

  operation(:show,
    summary: "My billing details at this box, and which documents it issues",
    responses: [ok: {"Billing details", "application/json", F.billing_details()}]
  )

  def show(conn, _params) do
    context = conn.assigns.tenant_context
    json(conn, BillingDetails.for_user(context, context.user_id))
  end

  operation(:save,
    summary: "Keep my billing details: my next payments at this box get invoices",
    description: "Only at a box that issues invoices (`invoices_not_issued`).",
    request_body: F.body(F.buyer_body()),
    responses: [ok: {"Billing details", "application/json", F.billing_details()}]
  )

  def save(conn, _params) do
    context = conn.assigns.tenant_context

    with {:ok, answer} <-
           BillingDetails.save(
             context,
             {:user, context.user_id},
             conn.body_params,
             context.user_id
           ) do
      json(conn, answer)
    end
  end

  operation(:delete,
    summary: "Remove my billing details: my next payments get receipts",
    responses: [ok: {"Billing details", "application/json", F.billing_details()}]
  )

  def delete(conn, _params) do
    context = conn.assigns.tenant_context

    with {:ok, answer} <- BillingDetails.delete(context, {:user, context.user_id}) do
      json(conn, answer)
    end
  end

  operation(:lookup,
    summary: "Fill in billing details from a Greek ΑΦΜ (AADE registry of the box)",
    parameters: [
      %Parameter{name: :tax_id, in: :path, required: true, schema: %Schema{type: :string}}
    ],
    responses: [ok: {"Billing details", "application/json", F.buyer_lookup()}]
  )

  def lookup(conn, %{tax_id: tax_id}) do
    with {:ok, answer} <- BillingDetails.lookup(conn.assigns.tenant_context, tax_id) do
      json(conn, answer)
    end
  end
end
