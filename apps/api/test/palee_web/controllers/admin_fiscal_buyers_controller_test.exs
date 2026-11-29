defmodule PaleeWeb.AdminFiscalBuyersControllerTest do
  @moduledoc """
  ADR-830: which documents the box issues, the billing details of the people
  it invoices, the document of a desk payment and «Μετατροπή σε τιμολόγιο».
  """
  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{Finance, Fiscal, Organizations}
  alias Palee.Application.CorporateInvoicing

  @identity %{
    legal_name: "CrossFit Αθήνα ΙΚΕ",
    country_code: "GR",
    tax_id: "090000045",
    tax_office: "Α' Αθηνών",
    street: "Ερμού",
    postal_code: "10563",
    city: "Αθήνα"
  }

  @buyer %{
    "name" => "Acme ΑΕ",
    "tax_id" => "094014201",
    "tax_office" => "ΦΑΕ Αθηνών",
    "street" => "Πανεπιστημίου",
    "building_number" => "1",
    "postal_code" => "10564",
    "city" => "Αθήνα"
  }

  setup %{conn: conn} do
    admin = admin_fixture()
    member = user_fixture(%{role: :member})
    {organization, context} = tenant_fixture(admin, "Invoicing Box")
    add_tenant_member(organization, member, :member)

    {:ok, membership} =
      Finance.upsert_membership(context, member.id, %{
        user_type_snapshot: "member",
        status: "active",
        signup_source: "admin_created"
      })

    %{
      admin: admin,
      member: member,
      membership: membership,
      organization: organization,
      context: context,
      conn: conn,
      base: "/api/org/#{organization.slug}"
    }
  end

  defp identity(ctx, issuance) do
    {:ok, _identity} =
      Fiscal.save_identity(
        ctx.context,
        Map.put(@identity, :document_issuance, issuance),
        ctx.admin.id,
        DateTime.utc_now()
      )
  end

  defp as(conn, user),
    do:
      conn
      |> recycle()
      |> put_bearer_token(user)
      |> put_req_header("content-type", "application/json")

  defp desk_pay(ctx, extra \\ %{}) do
    ctx.conn
    |> as(ctx.admin)
    |> post(
      "#{ctx.base}/admin/finance/members/#{ctx.member.id}/payments/receive",
      Jason.encode!(
        Map.merge(
          %{
            amount_cents: 2_000,
            payment_method: "cash",
            description: "Drop-in",
            idempotency_key: Ecto.UUID.generate()
          },
          extra
        )
      )
    )
  end

  defp documents(ctx), do: Fiscal.list_documents(ctx.context).documents

  test "the box's choice is saved on its identity and new boxes have none (ζ)", ctx do
    {:ok, _identity} =
      Fiscal.save_identity(ctx.context, @identity, ctx.admin.id, DateTime.utc_now())

    assert %{"identity" => %{"document_issuance" => nil}} =
             ctx.conn
             |> as(ctx.admin)
             |> get("#{ctx.base}/admin/fiscal/identity")
             |> json_response(200)

    # Nothing chosen: a desk payment leaves no fiscal document.
    assert desk_pay(ctx) |> json_response(201)
    assert documents(ctx) == []

    assert %{"identity" => %{"document_issuance" => "receipts_and_invoices"}} =
             ctx.conn
             |> as(ctx.admin)
             |> put(
               "#{ctx.base}/admin/fiscal/identity",
               Jason.encode!(%{document_issuance: "receipts_and_invoices"})
             )
             |> json_response(200)

    assert ctx.conn
           |> as(ctx.admin)
           |> put(
             "#{ctx.base}/admin/fiscal/identity",
             Jason.encode!(%{document_issuance: "sometimes"})
           )
           |> json_response(422)
  end

  test "receipts and invoices: a receipt by default, an invoice once billing details are kept (1A)",
       ctx do
    identity(ctx, "receipts_and_invoices")
    path = "#{ctx.base}/admin/fiscal/buyers/users/#{ctx.member.id}"

    assert %{"document_issuance" => "receipts_and_invoices", "profile" => nil} =
             ctx.conn |> as(ctx.admin) |> get(path) |> json_response(200)

    assert desk_pay(ctx) |> json_response(201)
    assert [%{kind: "receipt"}] = documents(ctx)

    assert %{"profile" => %{"tax_id" => "094014201", "country_code" => "GR"}} =
             ctx.conn |> as(ctx.admin) |> put(path, Jason.encode!(@buyer)) |> json_response(200)

    assert desk_pay(ctx) |> json_response(201)
    assert %{kind: "invoice", buyer: buyer} = Enum.find(documents(ctx), &(&1.kind == "invoice"))
    assert (buyer[:tax_id] || buyer["tax_id"]) == "094014201"

    # «Απόδειξη αυτή τη φορά».
    assert desk_pay(ctx, %{fiscal_document: %{kind: "receipt"}}) |> json_response(201)
    assert Enum.count(documents(ctx), &(&1.kind == "receipt")) == 2

    assert %{"profile" => nil} = ctx.conn |> as(ctx.admin) |> delete(path) |> json_response(200)
  end

  test "details typed at the desk make this payment an invoice and can be kept", ctx do
    identity(ctx, "receipts_and_invoices")

    assert desk_pay(ctx, %{fiscal_document: %{kind: "invoice", buyer: @buyer, remember: true}})
           |> json_response(201)

    assert [%{kind: "invoice"}] = documents(ctx)
    assert %{} = Fiscal.buyer_profile(ctx.context, {:user, ctx.member.id})

    assert %{"code" => "validation_failed", "errors" => %{"city" => _}} =
             desk_pay(ctx, %{
               fiscal_document: %{kind: "invoice", buyer: Map.delete(@buyer, "city")}
             })
             |> json_response(422)
  end

  test "invoices only: no money is taken without billing details (β)", ctx do
    identity(ctx, "invoices")

    assert %{"code" => "billing_details_required"} = desk_pay(ctx) |> json_response(409)

    assert %{"code" => "receipts_not_issued"} =
             desk_pay(ctx, %{fiscal_document: %{kind: "receipt"}}) |> json_response(409)

    assert documents(ctx) == []

    assert desk_pay(ctx, %{fiscal_document: %{kind: "invoice", buyer: @buyer}})
           |> json_response(201)

    assert [%{kind: "invoice"}] = documents(ctx)
  end

  test "receipts only: billing details cannot be kept or asked for", ctx do
    identity(ctx, "receipts")

    assert %{"code" => "invoices_not_issued"} =
             ctx.conn
             |> as(ctx.admin)
             |> put(
               "#{ctx.base}/admin/fiscal/buyers/users/#{ctx.member.id}",
               Jason.encode!(@buyer)
             )
             |> json_response(409)

    assert %{"code" => "invoices_not_issued"} =
             desk_pay(ctx, %{fiscal_document: %{kind: "invoice", buyer: @buyer}})
             |> json_response(409)

    assert %{"code" => "invoices_not_issued"} =
             ctx.conn
             |> as(ctx.member)
             |> put("#{ctx.base}/me/billing-details", Jason.encode!(@buyer))
             |> json_response(409)
  end

  test "a member keeps their own billing details at the box", ctx do
    identity(ctx, "receipts_and_invoices")
    path = "#{ctx.base}/me/billing-details"

    assert %{"profile" => nil, "lookup" => false} =
             ctx.conn |> as(ctx.member) |> get(path) |> json_response(200)

    assert %{"profile" => %{"name" => "Acme ΑΕ"}} =
             ctx.conn |> as(ctx.member) |> put(path, Jason.encode!(@buyer)) |> json_response(200)

    assert %{"errors" => %{"tax_id" => _}} =
             ctx.conn
             |> as(ctx.member)
             |> put(path, Jason.encode!(%{@buyer | "tax_id" => "123456789"}))
             |> json_response(422)

    assert %{"profile" => nil} = ctx.conn |> as(ctx.member) |> delete(path) |> json_response(200)
  end

  test "«Μετατροπή σε τιμολόγιο»: credit note and invoice in one step, once (γ)", ctx do
    identity(ctx, "receipts_and_invoices")
    assert desk_pay(ctx) |> json_response(201)
    [receipt] = documents(ctx)

    detail = fn id ->
      ctx.conn
      |> as(ctx.admin)
      |> get("#{ctx.base}/admin/fiscal/documents/#{id}")
      |> json_response(200)
    end

    assert %{"document" => %{"convertible" => true, "replaced_by" => nil}} = detail.(receipt.id)

    convert = fn ->
      ctx.conn
      |> as(ctx.admin)
      |> post(
        "#{ctx.base}/admin/fiscal/documents/#{receipt.id}/invoice",
        Jason.encode!(%{buyer: @buyer})
      )
      |> json_response(201)
    end

    assert %{"credit_note" => credit, "invoice" => invoice} = convert.()
    assert credit["kind"] == "credit_note"
    assert credit["credit_reason"] == "invoice_requested"
    assert invoice["kind"] == "invoice"
    assert invoice["gross_cents"] == 2_000

    # Repeating it returns the same pair.
    assert %{"credit_note" => %{"id" => credit_id}, "invoice" => %{"id" => invoice_id}} =
             convert.()

    assert credit_id == credit["id"] and invoice_id == invoice["id"]

    assert %{"document" => %{"convertible" => false, "replaced_by" => %{"id" => ^invoice_id}}} =
             detail.(receipt.id)

    assert %{"code" => "not_a_receipt"} =
             ctx.conn
             |> as(ctx.admin)
             |> post(
               "#{ctx.base}/admin/fiscal/documents/#{invoice_id}/invoice",
               Jason.encode!(%{buyer: @buyer})
             )
             |> json_response(409)
  end

  test "a corporate client's period invoice is a legal invoice once its details are kept (δ)",
       ctx do
    identity(ctx, "receipts_and_invoices")

    {:ok, package} =
      Finance.create_package(ctx.context, %{
        name: "Acme seats",
        package_type: "corporate",
        base_price_cents: 3_000,
        fields: %{
          "terms.seats" => 2,
          "terms.seat_billing" => "agreed",
          "terms.enrollment" => "invite_code"
        }
      })

    {:ok, client} =
      Finance.create_corporate_client(ctx.context, %{
        membership_package_id: package.id,
        company_name: "Acme",
        billing_email: "billing@acme.test"
      })

    path = "#{ctx.base}/admin/fiscal/buyers/corporate-clients/#{client.id}"
    assert %{"profile" => nil} = ctx.conn |> as(ctx.admin) |> get(path) |> json_response(200)

    assert %{"profile" => %{"name" => "Acme ΑΕ"}} =
             ctx.conn |> as(ctx.admin) |> put(path, Jason.encode!(@buyer)) |> json_response(200)

    today = Date.utc_today()

    assert {:ok, invoice} =
             CorporateInvoicing.generate(ctx.context, client.id, today, ctx.admin.id)

    assert [%{kind: "invoice", source_type: "corporate_invoice", payment_method: nil} = legal] =
             documents(ctx)

    assert legal.source_id == invoice.id
    assert legal.gross_cents == invoice.total_cents

    assert {:ok, %{status: "void"}} =
             CorporateInvoicing.set_status(ctx.context, invoice.id, "void", ctx.admin.id)

    assert [%{kind: "credit_note", credit_reason: "billing_error"}] =
             Fiscal.credit_notes(ctx.context, legal.id)
  end

  defp tenant_fixture(user, name) do
    {:ok, organization} =
      Organizations.create_organization(%{name: "#{name} #{System.unique_integer([:positive])}"})

    add_tenant_member(organization, user, :owner)
    {:ok, context} = Organizations.resolve_tenant_context(user, organization.slug)
    {organization, context}
  end

  defp add_tenant_member(organization, user, role) do
    {:ok, membership} =
      Organizations.add_membership(%{
        organization_id: organization.id,
        user_id: user.id,
        role: role,
        status: :active,
        joined_at: DateTime.utc_now()
      })

    membership
  end
end
