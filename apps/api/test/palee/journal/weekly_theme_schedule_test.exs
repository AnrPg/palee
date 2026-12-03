defmodule Palee.Journal.WeeklyThemeScheduleTest do
  use Palee.DataCase, async: true

  test "no week is scheduled until the Palee team chooses one" do
    assert %{rows: [[0]]} = Repo.query!("SELECT count(*) FROM palee_weekly_themes")
  end
end
