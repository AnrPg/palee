defmodule PaleeWeb.AdminFiscalBuyersController do
  @moduledoc """
  Staff › billing details of the people and companies the box invoices
  (ADR-830): a member's (read and kept at the desk), a corporate client's,
  the ΑΦΜ look-up that fills them in, and «Μετατροπή σε τιμολόγιο» of a
  receipt.
  """

  use PaleeWeb, :controller
  use PaleeWeb.ControllerSpecs

  alias Guardian.Plug, as: GuardianPlug
  alias OpenApiSpex.{Parameter, Schema}
  alias Palee.Application.Fiscal.BillingDetails
  alias PaleeWeb.Schemas.Fiscal, as: F

  action_fallback PaleeWeb.FallbackController

  tags(["Fiscal"])
  security([%{"bearerAuth" => []}])

  plug PaleeWeb.Plugs.RateLimit,
       [max: 30, interval: 60_000, bucket: "fiscal-buyer-lookup"] when action == :lookup

  plug OpenApiSpex.Plug.CastAndValidate, json_render_error_v2: true

  @id %Parameter{name: :id, in: :path, required: true, schema: F.uuid()}
  @user_id %Parameter{name: :user_id, in: :path, required: true, schema: F.uuid()}

  operation(:show_user,
    summary: "A member's billing details for invoices, and which documents the box issues",
    parameters: [@user_id],
    responses: [ok: {"Billing details", "application/json", F.billing_details()}]
  )

  def show_user(conn, %{user_id: user_id}),
    do: json(conn, BillingDetails.for_user(conn.assigns.tenant_context, user_id))

  operation(:show_walk_in,
    summary: "Which documents the box issues, for a walk-in's sale at the desk (no kept details)",
    responses: [ok: {"Billing details", "application/json", F.billing_details()}]
  )

  def show_walk_in(conn, _params),
    do: json(conn, BillingDetails.for_walk_in(conn.assigns.tenant_context))

  operation(:save_user,
    summary: "Keep a member's billing details: their next payments get invoices",
    description:
      "Only in a box that issues invoices (`invoices_not_issued`). The tax number is checked " <>
        "against its country's rules; field errors come back as `validation_failed`.",
    parameters: [@user_id],
    request_body: F.body(F.buyer_body()),
    responses: [ok: {"Billing details", "application/json", F.billing_details()}]
  )

  def save_user(conn, %{user_id: user_id}) do
    with {:ok, answer} <-
           BillingDetails.save(
             conn.assigns.tenant_context,
             {:user, user_id},
             conn.body_params,
             actor_id(conn)
           ) do
      json(conn, answer)
    end
  end

  operation(:delete_user,
    summary: "Forget a member's billing details: their next payments get receipts",
    parameters: [@user_id],
    responses: [ok: {"Billing details", "application/json", F.billing_details()}]
  )

  def delete_user(conn, %{user_id: user_id}) do
    with {:ok, answer} <- BillingDetails.delete(conn.assigns.tenant_context, {:user, user_id}) do
      json(conn, answer)
    end
  end

  operation(:show_corporate_client,
    summary: "A corporate client's billing details for its invoices",
    parameters: [@id],
    responses: [ok: {"Billing details", "application/json", F.billing_details()}]
  )

  def show_corporate_client(conn, %{id: id}),
    do: json(conn, BillingDetails.for_corporate_client(conn.assigns.tenant_context, id))

  operation(:save_corporate_client,
    summary: "Keep a corporate client's billing details: its period invoices become invoices",
    parameters: [@id],
    request_body: F.body(F.buyer_body()),
    responses: [ok: {"Billing details", "application/json", F.billing_details()}]
  )

  def save_corporate_client(conn, %{id: id}) do
    with {:ok, answer} <-
           BillingDetails.save(
             conn.assigns.tenant_context,
             {:corporate_client, id},
             conn.body_params,
             actor_id(conn)
           ) do
      json(conn, answer)
    end
  end

  operation(:delete_corporate_client,
    summary: "Forget a corporate client's billing details",
    parameters: [@id],
    responses: [ok: {"Billing details", "application/json", F.billing_details()}]
  )

  def delete_corporate_client(conn, %{id: id}) do
    with {:ok, answer} <-
           BillingDetails.delete(conn.assigns.tenant_context, {:corporate_client, id}) do
      json(conn, answer)
    end
  end

  operation(:lookup,
    summary: "Billing details of a Greek business or professional by ΑΦΜ (AADE registry)",
    description:
      "Errors: `invalid_tax_id`, `registry_not_connected`, `registry_credentials_rejected`, " <>
        "`registry_not_found`, `registry_limit_reached`, `registry_unavailable`.",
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

  operation(:convert,
    summary: "Replace a receipt with an invoice («Μετατροπή σε τιμολόγιο»)",
    description:
      "The receipt is credited in full (reason `invoice_requested`) and an invoice with the " <>
        "same lines is issued to `buyer`, both today. Repeating it returns the same pair. " <>
        "Errors: `invoices_not_issued`, `not_a_receipt`, `receipt_already_credited`.",
    parameters: [@id],
    request_body: F.body(F.convert_body()),
    responses: [created: {"Credit note and invoice", "application/json", F.conversion()}]
  )

  def convert(conn, %{id: id}) do
    with {:ok, result} <-
           BillingDetails.convert(
             conn.assigns.tenant_context,
             id,
             conn.body_params,
             actor_id(conn)
           ) do
      conn |> put_status(:created) |> json(result)
    end
  end

  defp actor_id(conn), do: GuardianPlug.current_resource(conn).id
end
