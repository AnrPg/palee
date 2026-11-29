defmodule PaleeWeb.ShopFiscalDocumentsTest do
  @moduledoc """
  ADR-831: a paid shop order issues its receipt or invoice the way the box
  chose (ADR-830), a refund credits it, a box that issues only invoices
  needs the buyer's billing details first, and the hourly sweep issues what
  a payment left missing.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{Fiscal, Organizations, Repo}
  alias Palee.Application.Shop.OrderDocuments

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
    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    owner = admin_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(owner, :owner)
    desk = user_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(desk, :front_desk)
    member = user_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(member, :member)

    %{
      organization: organization,
      context: %{organization_id: organization.id, user_id: owner.id},
      owner: owner,
      member: member,
      owner_conn: put_bearer_token(conn, owner),
      desk_conn: put_bearer_token(conn, desk),
      staff: "/api/org/#{organization.slug}/staff/shop",
      admin: "/api/org/#{organization.slug}/admin",
      member_conn: put_bearer_token(conn, member),
      me: "/api/org/#{organization.slug}/me/shop"
    }
  end

  defp identity(ctx, issuance) do
    {:ok, _status} =
      Fiscal.save_identity(
        ctx.context,
        Map.put(@identity, :document_issuance, issuance),
        ctx.owner.id,
        DateTime.utc_now()
      )
  end

  defp send_json(conn, method, path, body) do
    conn
    |> recycle()
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp key, do: "key-" <> Ecto.UUID.generate()

  defp tee(ctx) do
    %{"product" => %{"id" => id, "variants" => [variant]}} =
      ctx.owner_conn
      |> send_json(:post, "#{ctx.staff}/products", %{
        title: "Box tee",
        category: "apparel",
        member_discount_applies: false,
        variants: [%{sku: "TEE", price_cents: 2_500, initial_quantity: 10}]
      })
      |> json_response(201)

    ctx.owner_conn
    |> send_json(:put, "#{ctx.staff}/products/#{id}/status", %{status: "published"})
    |> json_response(200)

    variant
  end

  defp sale(ctx, variant, extra) do
    ctx.desk_conn
    |> send_json(
      :post,
      "#{ctx.staff}/desk-sales",
      Map.merge(
        %{
          lines: [%{variant_id: variant["id"], quantity: 2}],
          payment_method: "cash",
          idempotency_key: key()
        },
        extra
      )
    )
  end

  defp document(ctx, order_id), do: Fiscal.document_by_key(ctx.context, "shop-order:" <> order_id)

  test "receipts: a desk sale issues its receipt, linked on the order and Finance; a refund credits it",
       ctx do
    identity(ctx, "receipts")
    variant = tee(ctx)

    %{"order" => %{"id" => order_id, "fiscal_receipt_ref" => ref} = order} =
      ctx |> sale(variant, %{user_id: ctx.member.id}) |> json_response(201)

    receipt = document(ctx, order_id)

    assert %{kind: "receipt", gross_cents: 5_000, source_type: "shop_order", source_id: ^order_id} =
             receipt

    assert receipt.payment_method == "cash"
    assert [%{quantity: 2, source_type: "shop_order_line"}] = receipt.lines
    assert ref == OrderDocuments.reference(receipt)

    assert [[^ref]] =
             Repo.query!(
               "SELECT i.fiscal_receipt_ref FROM finance_invoices i JOIN shop_orders o ON o.finance_invoice_id = i.id WHERE o.id = $1::uuid",
               [Ecto.UUID.dump!(order_id)]
             ).rows

    # A replayed desk request issues nothing more.
    assert {:ok, %{credit_notes: 0}} = OrderDocuments.sync(ctx.context, order_id)

    refund_key = key()

    refund = fn ->
      ctx.owner_conn
      |> send_json(:post, "#{ctx.staff}/orders/#{order_id}/refund", %{
        lines: [%{order_line_id: hd(order["lines"])["id"], quantity: 1, restock: true}],
        reason: "wrong size",
        idempotency_key: refund_key
      })
      |> json_response(200)
    end

    %{"refund" => %{"id" => reversal_id}} = refund.()

    assert %{
             kind: "credit_note",
             gross_cents: 2_500,
             credit_reason: "product_return",
             id: note_id
           } =
             Fiscal.document_by_key(ctx.context, "shop-refund:" <> reversal_id)

    # A retried refund credits once.
    refund.()
    assert [^note_id] = ctx.context |> Fiscal.credit_notes(receipt.id) |> Enum.map(& &1.id)
  end

  test "receipts and invoices: the desk asks for an invoice and keeps the details; the next sale follows them",
       ctx do
    identity(ctx, "receipts_and_invoices")
    variant = tee(ctx)

    %{"order" => %{"id" => first}} =
      ctx
      |> sale(variant, %{
        user_id: ctx.member.id,
        fiscal_document: %{kind: "invoice", buyer: @buyer, remember: true}
      })
      |> json_response(201)

    assert %{kind: "invoice", buyer: %{"tax_id" => "094014201", "name" => "Acme ΑΕ"}} =
             document(ctx, first)

    assert %{tax_id: "094014201"} = Fiscal.invoice_buyer(ctx.context, {:user, ctx.member.id})

    %{"order" => %{"id" => second}} =
      ctx |> sale(variant, %{user_id: ctx.member.id}) |> json_response(201)

    assert %{kind: "invoice"} = document(ctx, second)

    # «Απόδειξη αυτή τη φορά».
    %{"order" => %{"id" => third}} =
      ctx
      |> sale(variant, %{user_id: ctx.member.id, fiscal_document: %{kind: "receipt"}})
      |> json_response(201)

    assert %{kind: "receipt"} = document(ctx, third)
  end

  test "invoices only: no money is taken without billing details; a walk-in still gets a receipt",
       ctx do
    identity(ctx, "invoices")
    variant = tee(ctx)

    assert %{"code" => "billing_details_required"} =
             ctx |> sale(variant, %{user_id: ctx.member.id}) |> json_response(409)

    assert [[0]] = Repo.query!("SELECT count(*)::int FROM shop_orders WHERE channel = 'pos'").rows

    %{"order" => %{"id" => walk_in}} =
      ctx |> sale(variant, %{customer_name: "Walk-in"}) |> json_response(201)

    assert %{kind: "receipt"} = document(ctx, walk_in)

    %{"order" => %{"id" => invoiced}} =
      ctx
      |> sale(variant, %{
        user_id: ctx.member.id,
        fiscal_document: %{kind: "invoice", buyer: @buyer}
      })
      |> json_response(201)

    assert %{kind: "invoice"} = document(ctx, invoiced)
    # Not kept: the next sale asks again.
    assert Fiscal.invoice_buyer(ctx.context, {:user, ctx.member.id}) == nil
  end

  test "online: the provider's payment issues the receipt; a box that issues only invoices asks first",
       ctx do
    identity(ctx, "receipts")
    variant = tee(ctx)

    %{"order" => %{"id" => order_id}} =
      ctx.member_conn
      |> send_json(:post, "#{ctx.me}/orders", %{
        lines: [%{variant_id: variant["id"], quantity: 1}],
        payment_mode: "online",
        payment_token: "tok_ok",
        idempotency_key: key()
      })
      |> json_response(201)

    assert %{kind: "receipt", gross_cents: 2_500, payment_method: "online"} =
             document(ctx, order_id)

    identity(ctx, "invoices")

    assert %{"code" => "billing_details_required"} =
             ctx.member_conn
             |> send_json(:post, "#{ctx.me}/orders", %{
               lines: [%{variant_id: variant["id"], quantity: 1}],
               payment_mode: "online",
               payment_token: "tok_ok",
               idempotency_key: key()
             })
             |> json_response(409)
  end

  test "«Όχι από το Palee»: nothing is issued and the staff's own reference stays", ctx do
    identity(ctx, "none")
    variant = tee(ctx)

    %{"order" => %{"id" => order_id, "fiscal_receipt_ref" => nil}} =
      ctx |> sale(variant, %{user_id: ctx.member.id}) |> json_response(201)

    assert document(ctx, order_id) == nil
  end

  test "the desk's shop page reads what a walk-in's sale leaves", ctx do
    identity(ctx, "receipts_and_invoices")

    assert %{"document_issuance" => "receipts_and_invoices", "profile" => nil} =
             ctx.desk_conn
             |> recycle()
             |> get("#{ctx.admin}/fiscal/buyers/walk-in")
             |> json_response(200)
  end

  test "the hourly sweep issues the document a payment left missing", ctx do
    identity(ctx, "none")
    variant = tee(ctx)

    %{"order" => %{"id" => order_id}} =
      ctx |> sale(variant, %{user_id: ctx.member.id}) |> json_response(201)

    assert document(ctx, order_id) == nil

    # Palee issues for the box from before this payment (an issue that failed).
    identity(ctx, "receipts")

    Repo.query!(
      "UPDATE fiscal_business_identities SET updated_at = now() - interval '1 hour' WHERE organization_id = $1::uuid",
      [Ecto.UUID.dump!(ctx.organization.id)]
    )

    Repo.query!(
      "UPDATE shop_orders SET paid_at = now() - interval '10 minutes' WHERE id = $1::uuid",
      [Ecto.UUID.dump!(order_id)]
    )

    assert OrderDocuments.sync_recent(ctx.context, DateTime.utc_now()) >= 1
    assert %{kind: "receipt", gross_cents: 5_000} = document(ctx, order_id)

    # Already issued: looked at again, nothing new.
    OrderDocuments.sync_recent(ctx.context, DateTime.utc_now())

    assert [[1]] =
             Repo.query!(
               "SELECT count(*)::int FROM fiscal_documents WHERE source_id::text = $1",
               [order_id]
             ).rows
  end
end
