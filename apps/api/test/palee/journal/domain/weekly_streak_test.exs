defmodule Palee.Journal.Domain.WeeklyStreakTest do
  use ExUnit.Case, async: true

  alias Palee.Journal.Domain.WeeklyStreak

  # Mondays of December 2026: 7, 14, 21, 28.
  defp week(monday, entries), do: List.duplicate(monday, entries)

  test "counts full weeks back from last week; this week adds once it reaches three" do
    dates = week(~D[2026-11-30], 3) ++ week(~D[2026-12-07], 4) ++ week(~D[2026-12-14], 1)
    assert %{weeks: 2, this_week: 1, goal: 3} = WeeklyStreak.call(dates, ~D[2026-12-16])

    dates = dates ++ week(~D[2026-12-15], 2)
    assert %{weeks: 3, this_week: 3} = WeeklyStreak.call(dates, ~D[2026-12-16])
  end

  test "one missed week a month is covered by the pass, a second one ends the streak" do
    dates = week(~D[2026-11-23], 3) ++ week(~D[2026-11-30], 3) ++ week(~D[2026-12-14], 3)

    assert %{weeks: 3, passes_used: [~D[2026-12-07]], pass_available: false} =
             WeeklyStreak.call(dates, ~D[2026-12-22])

    # A week later the newest gap (21 December) takes December's pass, so
    # the older one (7 December) ends the streak at one week.
    assert %{weeks: 1, passes_used: [~D[2026-12-21]]} = WeeklyStreak.call(dates, ~D[2026-12-29])
  end

  test "no entries, no streak, and the pass is there" do
    assert %{weeks: 0, this_week: 0, pass_available: true, passes_used: []} =
             WeeklyStreak.call([], ~D[2026-12-16])
  end
end
