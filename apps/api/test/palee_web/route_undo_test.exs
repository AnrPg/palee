defmodule PaleeWeb.RouteUndoTest do
  @moduledoc """
  ADR-860: every kind of staff change is decided for undo (reversible,
  finance, never, or pending), so a new route can never slip through.
  """

  use ExUnit.Case, async: true

  alias Palee.ActivityLog.Domain.Actions
  alias Palee.Application.UndoOperations
  alias PaleeWeb.{RouteActivity, RouteUndo}

  test "every activity key has an undo class" do
    unclassified =
      (RouteActivity.keys() ++ Actions.keys())
      |> Enum.uniq()
      |> Enum.filter(&(RouteUndo.class(&1) == :unclassified))

    assert unclassified == [],
           "classify these in PaleeWeb.RouteUndo (ADR-860): #{inspect(unclassified)}"
  end

  test "the lists name real keys, once" do
    listed = RouteUndo.never_keys() ++ RouteUndo.pending_keys()
    assert listed -- Enum.uniq(listed) == []
    assert Enum.reject(listed ++ RouteUndo.finance_keys(), &Actions.known?/1) == []
  end

  test "reversible keys use only known operations and leave the never and pending lists" do
    for key <- RouteUndo.reversible_keys() do
      assert RouteUndo.operations(key) != [], key
      assert Enum.all?(RouteUndo.operations(key), &UndoOperations.known?/1), key
      refute key in RouteUndo.pending_keys(), key
      refute key in RouteUndo.never_keys(), key
    end
  end

  test "money stays out (ANR: finance pages are out; shop orders are money)" do
    assert RouteUndo.class("payment.record") == :finance
    assert RouteUndo.class("package.assign") == :finance
    assert RouteUndo.class("shop.order_refund") == :finance
    assert RouteUndo.class("shop.product_update") != :finance
  end
end
