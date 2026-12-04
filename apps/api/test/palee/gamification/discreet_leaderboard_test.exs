defmodule Palee.Gamification.Domain.DiscreetLeaderboardTest do
  use ExUnit.Case, async: true

  alias Palee.Gamification.Domain.DiscreetLeaderboard

  defp row(rank, top, me \\ false),
    do: %{rank: rank, percentile: 50, top_percent: top, me: me, user_id: "u#{rank}"}

  test "applies only to long windows, a hidden count and a reader who is not staff" do
    assert DiscreetLeaderboard.applies?(%{window: "year"}, false, false)
    assert DiscreetLeaderboard.applies?(%{window: "all"}, false, false)
    refute DiscreetLeaderboard.applies?(%{window: "month"}, false, false)
    refute DiscreetLeaderboard.applies?(%{window: "all"}, true, false)
    refute DiscreetLeaderboard.applies?(%{window: "all"}, false, true)
  end

  test "keeps the first places and the reader, never the length of the board" do
    rows = for rank <- 1..100, do: row(rank, rank, rank == 77)
    shown = DiscreetLeaderboard.rows(rows)

    assert length(shown) == DiscreetLeaderboard.shown() + 1
    assert List.last(shown).me
    assert Enum.all?(shown, &is_nil(&1.percentile))
  end

  test "rounds «top X%» up to a coarse step and drops it past half" do
    assert DiscreetLeaderboard.step(1) == 1
    assert DiscreetLeaderboard.step(4) == 5
    assert DiscreetLeaderboard.step(18) == 25
    assert DiscreetLeaderboard.step(50) == 50
    assert DiscreetLeaderboard.step(51) == nil
    assert DiscreetLeaderboard.step(nil) == nil
    assert DiscreetLeaderboard.coarse(nil) == nil
    assert %{top_percent: 25, percentile: nil} = DiscreetLeaderboard.coarse(row(140, 18))
  end
end
