defmodule Palee.Application.Undo.Shop.Products do
  @moduledoc """
  ADR-860: undo of shop products (ANR pick 13), through the same use cases
  as the console (`ManageCatalog`, `ShopReports`, `PromoteProduct`), so
  branches, the going-live check and the price history hold.

    * Created: archived (archive, never delete: order lines may point at
      it), and brought back to the status it was created with.
    * Status: the previous status comes back (archived to published goes
      through draft, as the lifecycle wants).
    * Edited: details, status and every variant come back as they were;
      variants the edit added are archived, ones it archived come back.
      A price edit only changes what is sold next: orders keep their lines.
    * Target margin and promotion code: the previous values.

  Each undo runs only while the thing still reads as the action left it;
  otherwise it is a conflict. An edit that told members a variant is back
  in stock offers nothing (their push cannot be taken back).
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.Shop.{ManageCatalog, PromoteProduct}
  alias Palee.Application.ShopReports
  alias Palee.Application.Undo.Shop, as: UndoShop
  alias Palee.Application.Undo.Shop.Variants
  alias Palee.Shop
  alias Palee.Shop.{Product, ShopReportStore}

  @code_fields ~w(discount_percent discount_cents max_redemptions starts_at ends_at active)a

  def reversible_keys do
    %{
      "shop.product_create" => ~w(shop.product_status),
      "shop.product_status" => ~w(shop.product_status),
      "shop.product_update" => ~w(shop.product_restore),
      "shop.pricing_target" => ~w(shop.pricing_target),
      "shop.promotion_code_update" => ~w(shop.promotion_code_restore)
    }
  end

  # ── Offers ───────────────────────────────────────────────────────────────

  def offer_create(product) do
    status = Atom.to_string(product.status)

    Palee.Undo.offer(%{
      undo: {"shop.product_status", %{id: product.id, status: "archived", expect: status}},
      redo: {"shop.product_status", %{id: product.id, status: status, expect: "archived"}},
      label: product.title
    })
  end

  def offer_status(%{status: same}, %{status: same}), do: :ok

  def offer_status(before, saved) do
    {from, to} = {Atom.to_string(before.status), Atom.to_string(saved.status)}

    Palee.Undo.offer(%{
      undo: {"shop.product_status", %{id: before.id, status: from, expect: to}},
      redo: {"shop.product_status", %{id: before.id, status: to, expect: from}},
      label: saved.title
    })
  end

  @doc "`waiting`: `UndoShop.waiting/2` of the product's variants before the edit."
  def offer_update(context, before, saved, waiting) do
    {from, to} = {snapshot(before), snapshot(saved)}

    if from != to and UndoShop.waiting(context, variant_ids(before)) >= waiting do
      Palee.Undo.offer(%{
        undo: {"shop.product_restore", %{id: before.id, to: from, expect: to}},
        redo: {"shop.product_restore", %{id: before.id, to: to, expect: from}},
        label: saved.title
      })
    end

    :ok
  end

  def offer_pricing_target(_category, same, same), do: :ok

  def offer_pricing_target(category, before, target_bp) do
    Palee.Undo.offer(%{
      undo: {"shop.pricing_target", %{category: category, target_bp: before, expect: target_bp}},
      redo: {"shop.pricing_target", %{category: category, target_bp: target_bp, expect: before}},
      label: category
    })
  end

  def offer_code(before, saved) do
    {from, to} = {code_fields(before), code_fields(saved)}

    if from != to do
      Palee.Undo.offer(%{
        undo: {"shop.promotion_code_restore", %{id: before.id, to: from, expect: to}},
        redo: {"shop.promotion_code_restore", %{id: before.id, to: to, expect: from}},
        label: saved.code
      })
    end

    :ok
  end

  # ── Operations ───────────────────────────────────────────────────────────

  def run("shop.product_status", %{"id" => id, "status" => status, "expect" => expected}, ctx) do
    with {:ok, product} <- current(ctx, id),
         :ok <- expect(Atom.to_string(product.status) == expected),
         {:ok, _saved} <- Shop.transaction(ctx, fn -> move_status(ctx, product, status) end),
         do: {:ok, %{}}
  end

  def run("shop.product_restore", %{"id" => id, "to" => to, "expect" => expected}, ctx) do
    with {:ok, product} <- current(ctx, id),
         :ok <- expect(snapshot(product) == expected),
         {:ok, _saved} <- Shop.transaction(ctx, fn -> restore(ctx, product, to) end),
         do: {:ok, %{}}
  end

  def run("shop.pricing_target", %{"target_bp" => target_bp, "expect" => expected} = args, ctx) do
    category = args["category"]

    with :ok <- expect(Map.get(ShopReportStore.pricing_targets(ctx), category) == expected),
         {:ok, _targets} <-
           ShopReports.put_pricing_target(ctx, %{
             "category" => category,
             "target_margin_bp" => target_bp
           }),
         do: {:ok, %{}}
  end

  def run("shop.promotion_code_restore", %{"id" => id, "to" => to, "expect" => expected}, ctx) do
    with %{} = code <- Shop.get_promotion_code(ctx, id, by: :id) || {:error, :conflict},
         :ok <- expect(code_fields(code) == expected),
         attrs = Map.new(@code_fields, &{&1, to[Atom.to_string(&1)]}),
         {:ok, _code} <- PromoteProduct.update_code(ctx, id, attrs),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp current(context, id) do
    case ManageCatalog.get(context, id) do
      {:ok, product} -> {:ok, product}
      {:error, :not_found} -> {:error, :conflict}
      error -> error
    end
  end

  # Archived goes back to published through draft.
  defp move_status(context, product, status) do
    case {Atom.to_string(product.status), status} do
      {same, same} ->
        {:ok, product}

      {"archived", "published"} ->
        with {:ok, draft} <- ManageCatalog.set_status(context, product.id, "draft"),
             do: move_status(context, draft, status)

      _step ->
        ManageCatalog.set_status(context, product.id, status)
    end
  end

  # Variants the target holds live but are archived now come back first;
  # then one edit writes the details and the live variants (any other is
  # archived by it), then the status.
  defp restore(context, product, %{"fields" => fields, "variants" => variants} = to) do
    live = Enum.filter(variants, & &1["live"])
    now = Map.new(product.variants, &{&1.id, &1})

    with :ok <- bring_back(context, product, live, now),
         params =
           Map.put(
             fields,
             "variants",
             Enum.map(sort(live), &Variants.edit_params(&1, now[&1["id"]]))
           ),
         {:ok, saved} <- ManageCatalog.update(context, product.id, params),
         do: move_status(context, saved, to["status"])
  end

  defp bring_back(context, product, live, now) do
    Enum.reduce_while(live, :ok, fn %{"id" => id}, :ok ->
      case now[id] do
        nil ->
          {:halt, {:error, :conflict}}

        %{archived_at: nil} ->
          {:cont, :ok}

        _archived ->
          case ManageCatalog.restore_variant(context, product.id, id) do
            {:ok, _variant} -> {:cont, :ok}
            error -> {:halt, error}
          end
      end
    end)
  end

  defp sort(variants), do: Enum.sort_by(variants, &get_in(&1, ["fields", "position"]))

  @doc """
  A product as staff edit it, as plain JSON: details, status and its live
  variants (an archived one is out of the catalogue; an undo may leave one
  behind).
  """
  def snapshot(product) do
    UndoShop.plain(%{
      "fields" => Map.take(product, Product.editable()),
      "status" => product.status,
      "variants" =>
        product.variants
        |> Enum.filter(&is_nil(&1.archived_at))
        |> Enum.sort_by(& &1.id)
        |> Enum.map(&Variants.variant_snapshot/1)
    })
  end

  defp variant_ids(product), do: Enum.map(product.variants, & &1.id)

  defp code_fields(code), do: code |> Map.take(@code_fields) |> UndoShop.plain()
end
