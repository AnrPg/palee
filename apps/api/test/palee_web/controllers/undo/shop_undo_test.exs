defmodule PaleeWeb.Undo.ShopUndoTest do
  @moduledoc """
  ADR-860, ANR pick 13: shop products are in. Creating, publishing,
  editing a product, its variants, a stock movement, a target margin and a
  promotion code are undone and redone through the console's own use
  cases; someone else's change in between refuses the undo.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.Application.Shop.ManageStock
  alias Palee.{Organizations, Repo, Shop}

  setup %{conn: conn} do
    {:ok, organization} = Organizations.ensure_legacy_organization_for_migration()
    Repo.query!("SELECT set_config($1, $2, false)", ["app.organization_id", organization.id])

    owner = admin_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(owner, :owner)
    other = user_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(other, :admin)
    member = user_fixture()
    {:ok, _} = Organizations.ensure_legacy_membership_for_migration(member, :member)
    {:ok, context} = Organizations.resolve_tenant_context(owner, organization.slug)

    %{
      owner: put_bearer_token(conn, owner),
      other: put_bearer_token(conn, other),
      member: member,
      context: context,
      other_context: elem(Organizations.resolve_tenant_context(other, organization.slug), 1),
      shop: "/api/org/#{organization.slug}/staff/shop",
      staff: "/api/org/#{organization.slug}/staff",
      admin: "/api/org/#{organization.slug}/admin"
    }
  end

  defp send_json(conn, method, path, body \\ %{}) do
    conn
    |> recycle()
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp offered(conn) do
    [value] = get_resp_header(conn, "x-palee-undo")
    value |> URI.decode() |> Jason.decode!()
  end

  defp undo(ctx, status \\ 200),
    do: ctx.owner |> send_json(:post, "#{ctx.staff}/undo") |> json_response(status)

  defp redo(ctx, status \\ 200),
    do: ctx.owner |> send_json(:post, "#{ctx.staff}/redo") |> json_response(status)

  defp product(ctx, id),
    do:
      ctx.owner
      |> recycle()
      |> get("#{ctx.shop}/products/#{id}")
      |> json_response(200)
      |> Map.fetch!("product")

  defp variant(ctx, product_id, sku),
    do: ctx |> product(product_id) |> Map.fetch!("variants") |> Enum.find(&(&1["sku"] == sku))

  defp create_tee(ctx, quantity \\ 3) do
    conn =
      send_json(ctx.owner, :post, "#{ctx.shop}/products", %{
        title: "Box tee",
        category: "apparel",
        options: [%{name: "Size", values: ["S", "M", "L"]}],
        variants: [
          %{
            option_values: %{"Size" => "S"},
            sku: "TEE-S-#{System.unique_integer([:positive])}",
            price_cents: 2_500,
            initial_quantity: quantity
          }
        ]
      })

    %{"product" => product} = json_response(conn, 201)
    {product, conn}
  end

  test "a new product is archived by the undo and comes back by the redo", ctx do
    {product, conn} = create_tee(ctx)
    assert %{"action" => "shop.product_create", "label" => "Box tee"} = offered(conn)

    assert %{"done" => %{"action" => "shop.product_create"}} = undo(ctx)
    assert product(ctx, product["id"])["status"] == "archived"

    redo(ctx)
    assert product(ctx, product["id"])["status"] == "draft"
  end

  test "publishing is undone back to draft; someone else's archive refuses it", ctx do
    {product, _conn} = create_tee(ctx)
    path = "#{ctx.shop}/products/#{product["id"]}/status"

    conn = send_json(ctx.owner, :put, path, %{status: "published"})
    assert %{"action" => "shop.product_status"} = offered(conn)

    undo(ctx)
    assert product(ctx, product["id"])["status"] == "draft"
    redo(ctx)
    assert product(ctx, product["id"])["status"] == "published"

    # Archived and published again: the undo goes back through draft.
    send_json(ctx.owner, :put, path, %{status: "archived"}) |> json_response(200)
    undo(ctx)
    assert product(ctx, product["id"])["status"] == "published"

    send_json(ctx.owner, :put, path, %{status: "draft"}) |> json_response(200)
    send_json(ctx.other, :put, path, %{status: "archived"}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
  end

  test "an edit comes back as it was: details, prices and the variants it added", ctx do
    {product, _conn} = create_tee(ctx)
    [small] = product["variants"]

    conn =
      send_json(ctx.owner, :patch, "#{ctx.shop}/products/#{product["id"]}", %{
        title: "Club tee",
        variants: [
          %{id: small["id"], option_values: %{"Size" => "S"}, price_cents: 2_900},
          %{option_values: %{"Size" => "M"}, sku: "TEE-M-#{small["id"]}", price_cents: 2_900}
        ]
      })

    assert %{"product" => %{"title" => "Club tee"}} = json_response(conn, 200)
    assert %{"action" => "shop.product_update", "label" => "Club tee"} = offered(conn)

    undo(ctx)
    restored = product(ctx, product["id"])
    assert restored["title"] == "Box tee"
    assert [%{"id" => id, "price_cents" => 2_500}] = live(restored)
    assert id == small["id"]

    redo(ctx)
    again = product(ctx, product["id"])
    assert again["title"] == "Club tee"
    assert again |> live() |> Enum.map(& &1["price_cents"]) == [2_900, 2_900]

    # Someone else renames it meanwhile: refused.
    send_json(ctx.owner, :patch, "#{ctx.shop}/products/#{product["id"]}", %{title: "Tee 3"})
    |> json_response(200)

    send_json(ctx.other, :patch, "#{ctx.shop}/products/#{product["id"]}", %{title: "Tee 4"})
    |> json_response(200)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert product(ctx, product["id"])["title"] == "Tee 4"
  end

  defp live(product) do
    product["variants"]
    |> Enum.filter(&is_nil(&1["archived_at"]))
    |> Enum.sort_by(& &1["position"])
  end

  test "a variant added, edited and archived is undone and redone", ctx do
    {product, _conn} = create_tee(ctx)
    base = "#{ctx.shop}/products/#{product["id"]}/variants"
    sku = "TEE-L-#{product["id"]}"

    conn =
      send_json(ctx.owner, :post, base, %{
        option_values: %{"Size" => "L"},
        sku: sku,
        price_cents: 3_000
      })

    assert %{"variant" => %{"id" => id}} = json_response(conn, 201)
    assert %{"action" => "shop.variant_create", "label" => "Box tee · L"} = offered(conn)

    undo(ctx)
    assert variant(ctx, product["id"], sku)["archived_at"]
    redo(ctx)
    refute variant(ctx, product["id"], sku)["archived_at"]

    conn = send_json(ctx.owner, :patch, "#{base}/#{id}", %{price_cents: 3_500})
    assert %{"action" => "shop.variant_update"} = offered(conn)
    undo(ctx)
    assert variant(ctx, product["id"], sku)["price_cents"] == 3_000
    redo(ctx)
    assert variant(ctx, product["id"], sku)["price_cents"] == 3_500

    conn = send_json(ctx.owner, :post, "#{base}/#{id}/archive")
    assert %{"action" => "shop.variant_archive"} = offered(conn)
    undo(ctx)
    refute variant(ctx, product["id"], sku)["archived_at"]
    redo(ctx)
    assert variant(ctx, product["id"], sku)["archived_at"]

    # A price changed by someone else meanwhile is never overwritten.
    send_json(ctx.owner, :post, "#{base}/#{id}/archive") |> json_response(200)
    undo(ctx)
    send_json(ctx.owner, :patch, "#{base}/#{id}", %{price_cents: 3_700}) |> json_response(200)
    send_json(ctx.other, :patch, "#{base}/#{id}", %{price_cents: 3_900}) |> json_response(200)
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert variant(ctx, product["id"], sku)["price_cents"] == 3_900
  end

  test "a delivery is taken back by the opposite adjustment, unless it was sold since", ctx do
    {product, _conn} = create_tee(ctx, 0)
    [small] = product["variants"]
    path = "#{ctx.shop}/variants/#{small["id"]}/movements"

    conn = send_json(ctx.owner, :post, path, %{kind: "receive", quantity: 5})
    assert %{"variant" => %{"stock" => %{"on_hand" => 5}}} = json_response(conn, 201)
    assert %{"action" => "shop.stock_movement"} = offered(conn)

    undo(ctx)
    assert variant(ctx, product["id"], small["sku"])["stock"]["on_hand"] == 0
    redo(ctx)
    assert variant(ctx, product["id"], small["sku"])["stock"]["on_hand"] == 5

    # A recount: back to the level before it.
    conn = send_json(ctx.owner, :post, path, %{kind: "recount", counted: 2})
    assert json_response(conn, 201)
    undo(ctx)
    assert variant(ctx, product["id"], small["sku"])["stock"]["on_hand"] == 5

    # Lost meanwhile: the delivery cannot be taken back any more.
    send_json(ctx.owner, :post, path, %{kind: "receive", quantity: 1}) |> json_response(201)

    send_json(ctx.other, :post, path, %{kind: "adjustment", quantity: -6, reason: "loss"})
    |> json_response(201)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
  end

  test "a recount after a delivery refuses the delivery's undo; the undo reads as a correction",
       ctx do
    {product, _conn} = create_tee(ctx, 0)
    [small] = product["variants"]
    path = "#{ctx.shop}/variants/#{small["id"]}/movements"

    send_json(ctx.owner, :post, path, %{kind: "receive", quantity: 5}) |> json_response(201)
    undo(ctx)

    assert [%{kind: :adjustment, reason: :correction, quantity: -5} | _] =
             Shop.list_movements(ctx.context, %{variant_ids: [small["id"]]})

    redo(ctx)

    # Someone recounts 5 as 6: taking the 5 back now would leave the count wrong.
    send_json(ctx.other, :post, path, %{kind: "recount", counted: 6}) |> json_response(201)
    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
    assert variant(ctx, product["id"], small["sku"])["stock"]["on_hand"] == 6
  end

  test "a back-dated movement recorded after a delivery refuses its undo, on a busy variant too",
       ctx do
    {product, _conn} = create_tee(ctx, 0)
    [small] = product["variants"]
    now = DateTime.utc_now()

    # 600 earlier deliveries dated now: a back-dated row sorts after all of them.
    {:ok, _} =
      Shop.apply_movements(
        ctx.context,
        for(
          _ <- 1..600,
          do: %{variant_id: small["id"], kind: :receive, quantity: 1, occurred_at: now}
        )
      )

    ctx.owner
    |> send_json(:post, "#{ctx.shop}/variants/#{small["id"]}/movements", %{
      kind: "receive",
      quantity: 5
    })
    |> json_response(201)

    {:ok, _} =
      ManageStock.record(ctx.other_context, small["id"], %{
        kind: "adjustment",
        quantity: -1,
        reason: "damage",
        occurred_at: DateTime.add(now, -365, :day)
      })

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
  end

  test "a delivery that told members it is back in stock offers no undo", ctx do
    {product, _conn} = create_tee(ctx, 0)
    [small] = product["variants"]

    {product_id, variant_id} = {product["id"], small["id"]}

    ctx.owner
    |> send_json(:put, "#{ctx.shop}/products/#{product_id}/status", %{status: "published"})
    |> json_response(200)

    {:ok, _alert} = Shop.subscribe_stock_alert(ctx.context, variant_id, ctx.member.id)

    conn =
      send_json(ctx.owner, :post, "#{ctx.shop}/variants/#{variant_id}/movements", %{
        kind: "receive",
        quantity: 2
      })

    assert json_response(conn, 201)
    assert get_resp_header(conn, "x-palee-undo") == []
  end

  test "a target margin comes back to what it was", ctx do
    conn =
      send_json(ctx.owner, :put, "#{ctx.admin}/shop/pricing-targets", %{
        category: "apparel",
        target_margin_bp: 4_000
      })

    assert json_response(conn, 200)
    assert %{"action" => "shop.pricing_target", "label" => "apparel"} = offered(conn)

    undo(ctx)
    assert target(ctx, "apparel") == nil
    redo(ctx)
    assert target(ctx, "apparel") == 4_000

    send_json(ctx.other, :put, "#{ctx.admin}/shop/pricing-targets", %{
      category: "apparel",
      target_margin_bp: 3_000
    })
    |> json_response(200)

    assert %{"code" => "undo_conflict"} = undo(ctx, 409)
  end

  defp target(ctx, category) do
    Map.get(Shop.ShopReportStore.pricing_targets(ctx.context), category)
  end

  test "a promotion code's discount comes back", ctx do
    {product, _conn} = create_tee(ctx)

    {:ok, code} =
      Shop.save_promotion_code(ctx.context, nil, %{
        product_id: product["id"],
        code: "SUMMER#{System.unique_integer([:positive])}",
        discount_percent: 10
      })

    conn =
      send_json(ctx.owner, :patch, "#{ctx.shop}/promotion-codes/#{code.id}", %{
        discount_percent: 25
      })

    assert json_response(conn, 200)
    assert %{"action" => "shop.promotion_code_update"} = offered(conn)

    undo(ctx)
    assert Shop.get_promotion_code(ctx.context, code.id, by: :id).discount_percent == 10
    redo(ctx)
    assert Shop.get_promotion_code(ctx.context, code.id, by: :id).discount_percent == 25
  end
end
