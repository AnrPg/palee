defmodule Palee.Application.Undo.Shop do
  @moduledoc """
  ADR-860: undo in the shop (ANR pick 13: products in, orders and sales
  out) and in the partner perks. Catalogue edits (products, variants,
  prices of what is sold next, stock corrections, target margins,
  promotion codes) and perk changes are reversible; orders, payments,
  desk sales and receipts are money (`PaleeWeb.RouteUndo` finance keys).

  Each part keeps its own module: `Products` (products, target margins,
  promotion codes), `Variants` (variants and stock) and `Perks`.

  A stock movement is undone only while nothing else was recorded on the
  variant at its branches since, reservations and releases included (a
  member's order, or a reservation expiring, makes it a conflict).
  """

  @behaviour Palee.Application.Undo.Area

  alias __MODULE__.{Perks, Products, Variants}
  alias Palee.Application.Undo.Area
  alias Palee.Shop

  @parts [Products, Variants, Perks]

  @impl true
  def reversible_keys,
    do: Enum.reduce(@parts, %{}, &Map.merge(&2, &1.reversible_keys()))

  @impl true
  def run(name, args, context) do
    case Enum.find(@parts, &(name in Area.operations(&1))) do
      nil -> {:error, :invalid_undo_arguments}
      part -> part.run(name, args, context)
    end
  end

  @doc """
  How many members wait for a sold-out variant to come back
  («Ειδοποίησέ με»). A change that lowered it told them: their push cannot
  be taken back, so it offers no undo.
  """
  def waiting(context, variant_ids) do
    case Enum.uniq(variant_ids) do
      [] -> 0
      ids -> context |> Shop.list_stock_alerts(%{variant_ids: ids, pending: true}) |> length()
    end
  end

  @doc "Plain JSON, so a stored copy and a fresh read compare equal."
  def plain(value), do: value |> Jason.encode!() |> Jason.decode!()
end
