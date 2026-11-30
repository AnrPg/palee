defmodule Palee.Undo.Domain.StackTest do
  @moduledoc "ADR-860: what «Αναίρεση» and «Επανάληψη» reach (pure)."

  use ExUnit.Case, async: true

  alias Palee.Undo.Domain.Stack

  @now ~U[2026-11-30 12:00:00.000000Z]

  defp entry(id, minutes_ago, attrs \\ %{}) do
    at = DateTime.add(@now, -minutes_ago * 60, :second)

    Map.merge(
      %{
        id: id,
        kind: "reversible",
        status: "done",
        inserted_at: at,
        changed_at: at,
        expires_at: Stack.expires_at(at)
      },
      attrs
    )
  end

  test "undo reaches the newest done action; redo the one undone most recently" do
    undone_first =
      entry("a", 10, %{status: "undone", changed_at: DateTime.add(@now, -120, :second)})

    undone_last = entry("b", 8, %{status: "undone", changed_at: DateTime.add(@now, -60, :second)})
    done = entry("c", 12)

    assert %{undo: %{id: "c"}, redo: %{id: "b"}, finance: nil} =
             Stack.state([undone_first, done, undone_last], @now)
  end

  test "an undo without a redo ends what can be redone (no older one is reached)" do
    older =
      entry("a", 10, %{
        status: "undone",
        redo_op: "x",
        changed_at: DateTime.add(@now, -120, :second)
      })

    no_redo =
      entry("b", 8, %{
        status: "undone",
        redo_op: nil,
        changed_at: DateTime.add(@now, -60, :second)
      })

    assert %{redo: nil} = Stack.state([older, no_redo], @now)
    assert %{redo: %{id: "a"}} = Stack.state([older], @now)
  end

  test "only the last hour and the last 20 actions count" do
    old = entry("old", 61)
    assert %{undo: nil} = Stack.state([old], @now)

    many = for n <- 1..25, do: entry("e#{n}", n)
    live = Stack.live(many, @now)
    assert length(live) == 20
    assert hd(live).id == "e1"
    refute Enum.any?(live, &(&1.id == "e21"))
  end

  test "a money action on top locks undo until passed over" do
    finance = entry("f", 1, %{kind: "finance"})
    earlier = entry("r", 5)

    assert %{finance: %{id: "f"}, undo: %{id: "r"}} = Stack.state([finance, earlier], @now)
    assert %{finance: nil} = Stack.state([%{finance | status: "dismissed"}, earlier], @now)
    # A newer reversible action is on top again.
    assert %{finance: nil} = Stack.state([entry("n", 0), finance, earlier], @now)
  end

  test "claims follow the status and the expiry" do
    assert Stack.claimable?(entry("a", 1), :undo, @now)
    refute Stack.claimable?(entry("a", 1), :redo, @now)
    assert Stack.claimable?(entry("a", 1, %{status: "undone"}), :redo, @now)
    refute Stack.claimable?(entry("a", 61), :undo, @now)
    refute Stack.claimable?(entry("f", 1, %{kind: "finance"}), :undo, @now)
  end
end
