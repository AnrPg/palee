defmodule Palee.Application.Undo.Shop.Variants do
  @moduledoc """
  ADR-860: undo of variants and stock movements, through `ManageCatalog`
  and `ManageStock` (branches, the price history and the ledger's rules
  hold as on the console).

    * A variant added is archived (it may already be on an order), and
      brought back by the redo; an archived one comes back while it still
      fits the product's options; an edit restores its previous values.
    * A stock movement is never erased: the ledger is append-only. It is
      taken back by the opposite movement, recorded now: a delivery, an
      adjustment or a recount by an adjustment of the other sign whose
      reason is `correction` (never read as a loss), a transfer by the
      transfer back. Anything recorded on the variant at those branches
      after the action is a conflict: a sale, a recount, another delivery,
      and also any reservation or release (a member's order reserving
      stock, or a reservation expiring), even though those leave on hand
      as it was. So is what the ledger refuses. A recount that changed
      nothing offers nothing.

  A change that told members a variant is back in stock offers nothing:
  their push cannot be taken back.
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.Shop.{ManageCatalog, ManageStock}
  alias Palee.Application.Undo.Shop, as: UndoShop
  alias Palee.Shop
  alias Palee.Shop.Variant

  @movement_keys ~w(kind quantity counted reason note unit_cost_cents location_id to_location_id)a

  def reversible_keys do
    %{
      "shop.variant_create" => ~w(shop.variant_archive shop.variant_restore),
      "shop.variant_update" => ~w(shop.variant_set),
      "shop.variant_archive" => ~w(shop.variant_restore shop.variant_archive),
      "shop.stock_movement" => ~w(shop.stock_move)
    }
  end

  # ── Offers ───────────────────────────────────────────────────────────────

  def offer_create(product, variant) do
    Palee.Undo.offer(%{
      undo:
        {"shop.variant_archive",
         %{product_id: product.id, id: variant.id, expect: fields(variant)}},
      redo: {"shop.variant_restore", %{product_id: product.id, id: variant.id}},
      label: label(product, variant)
    })
  end

  @doc "`waiting`: `UndoShop.waiting/2` of the variant before the edit."
  def offer_update(context, product, before, saved, waiting) do
    {from, to} = {fields(before), fields(saved)}

    if from != to and UndoShop.waiting(context, [before.id]) >= waiting do
      Palee.Undo.offer(%{
        undo:
          {"shop.variant_set", %{product_id: product.id, id: before.id, to: from, expect: to}},
        redo:
          {"shop.variant_set", %{product_id: product.id, id: before.id, to: to, expect: from}},
        label: label(product, saved)
      })
    end

    :ok
  end

  def offer_archive(product, variant) do
    Palee.Undo.offer(%{
      undo: {"shop.variant_restore", %{product_id: product.id, id: variant.id}},
      redo: {"shop.variant_archive", %{product_id: product.id, id: variant.id}},
      label: label(product, variant)
    })
  end

  @doc """
  `params`: the movement as `ManageStock` read it; `rows`: the ledger rows
  it wrote; `waiting`: `UndoShop.waiting/2` of the variant before it.
  """
  def offer_movement(context, product, variant, params, rows, waiting) do
    with %{} = opposite <- opposite(params, rows),
         true <- UndoShop.waiting(context, [variant.id]) >= waiting do
      Palee.Undo.offer(%{
        undo:
          {"shop.stock_move", %{variant_id: variant.id, movement: opposite, mark: mark(rows)}},
        redo:
          {"shop.stock_move",
           %{
             variant_id: variant.id,
             movement: params |> Map.take(@movement_keys) |> compact(),
             mark: nil
           }},
        label: label(product, variant)
      })
    end

    :ok
  end

  defp opposite(%{kind: :transfer} = params, [_ | _]) do
    %{
      kind: :transfer,
      quantity: params[:quantity],
      location_id: params[:to_location_id],
      to_location_id: params[:location_id]
    }
  end

  defp opposite(%{kind: kind}, [%{quantity: quantity} = row])
       when kind in [:receive, :adjustment, :recount] and quantity != 0,
       do: adjustment(row, -quantity, :correction)

  defp opposite(_params, _rows), do: nil

  defp adjustment(row, quantity, reason),
    do:
      compact(%{
        kind: :adjustment,
        quantity: quantity,
        reason: reason,
        location_id: row.location_id
      })

  # Rows written since an undo's mark: an hour of one variant at most.
  @mark_scan 10_000

  defp mark(rows) do
    %{
      "ids" => Enum.map(rows, & &1.id),
      "locations" => rows |> Enum.map(& &1.location_id) |> Enum.uniq(),
      "since" => rows |> Enum.map(& &1.inserted_at) |> Enum.max(DateTime)
    }
  end

  # Nothing was recorded on the variant at the mark's branches after it, by
  # when it was written (`inserted_at`), so a back-dated movement counts too.
  defp untouched?(_context, _variant_id, nil), do: true

  defp untouched?(context, variant_id, %{"ids" => ids, "locations" => locations, "since" => at}) do
    case DateTime.from_iso8601(at) do
      {:ok, since, _offset} ->
        filters = %{variant_ids: [variant_id], recorded_since: since, except_ids: ids}

        # A stock without a branch (nil) cannot be named in the query.
        filters =
          if nil in locations,
            do: Map.put(filters, :limit, @mark_scan),
            else: Map.merge(filters, %{location_ids: locations, limit: 1})

        rows = Shop.list_movements(context, filters)
        # A full page could hide one: then it counts as changed.
        length(rows) < @mark_scan and not Enum.any?(rows, &(&1.location_id in locations))

      _invalid ->
        false
    end
  end

  defp untouched?(_context, _variant_id, _mark), do: false

  defp compact(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)

  defp label(product, variant) do
    [product && product.title, variant.title]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.join(" · ")
  end

  # ── Operations ───────────────────────────────────────────────────────────

  def run("shop.variant_archive", %{"product_id" => product_id, "id" => id} = args, ctx) do
    with {:ok, variant} <- current(ctx, product_id, id),
         :ok <- expect(is_nil(variant.archived_at)),
         :ok <- expect(args["expect"] in [nil, fields(variant)]),
         {:ok, _variant} <- ManageCatalog.archive_variant(ctx, product_id, id),
         do: {:ok, %{}}
  end

  def run("shop.variant_restore", %{"product_id" => product_id, "id" => id}, ctx) do
    with {:ok, variant} <- current(ctx, product_id, id),
         :ok <- expect(not is_nil(variant.archived_at)),
         {:ok, _variant} <- ManageCatalog.restore_variant(ctx, product_id, id),
         do: {:ok, %{}}
  end

  def run("shop.variant_set", %{"product_id" => product_id, "id" => id} = args, ctx) do
    with {:ok, variant} <- current(ctx, product_id, id),
         :ok <- expect(is_nil(variant.archived_at) and fields(variant) == args["expect"]),
         params = edit_params(%{"fields" => args["to"]}, variant),
         {:ok, _variant} <- ManageCatalog.save_variant(ctx, product_id, id, params),
         do: {:ok, %{}}
  end

  # `mark`: the rows the last step wrote; anything recorded after them at
  # the same branches (a sale, a recount, another delivery) is a conflict.
  # What this step writes is the mark of the opposite one.
  def run("shop.stock_move", %{"variant_id" => id, "movement" => movement} = args, ctx) do
    with :ok <- expect(untouched?(ctx, id, args["mark"])) do
      case ManageStock.record(ctx, id, movement) do
        {:ok, %{movements: rows}} -> {:ok, %{"mark" => mark(rows)}}
        {:error, :insufficient_stock} -> {:error, :conflict}
        error -> error
      end
    end
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp current(context, product_id, id) do
    with {:ok, product} <- ManageCatalog.get(context, product_id) do
      case Enum.find(product.variants, &(&1.id == id)) do
        nil -> {:error, :conflict}
        variant -> {:ok, variant}
      end
    else
      {:error, :not_found} -> {:error, :conflict}
      error -> error
    end
  end

  # ── Snapshots ────────────────────────────────────────────────────────────

  @doc "A variant in a product's snapshot: id, whether it is live, and what staff edit."
  def variant_snapshot(variant) do
    %{
      "id" => variant.id,
      "live" => is_nil(variant.archived_at),
      "fields" => Map.take(variant, Variant.editable())
    }
  end

  defp fields(variant), do: variant |> Map.take(Variant.editable()) |> UndoShop.plain()

  @doc """
  The edit that writes a snapshot's values on `current`: the tax class
  follows the category, and the option values go only when they change (a
  change renames the variant after them).
  """
  def edit_params(%{"fields" => fields} = snapshot, current) do
    fields = Map.delete(fields, "tax_class")

    fields =
      if current && UndoShop.plain(current.option_values) == fields["option_values"],
        do: Map.delete(fields, "option_values"),
        else: fields

    case snapshot["id"] do
      nil -> fields
      id -> Map.put(fields, "id", id)
    end
  end
end
