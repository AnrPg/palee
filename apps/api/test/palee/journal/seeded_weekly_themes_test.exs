defmodule Palee.Journal.SeededWeeklyThemesTest do
  use Palee.DataCase, async: true

  alias Palee.Journal.Domain.ThemeTemplates

  test "the eight seeded weeks are in every app locale" do
    %{rows: rows} =
      Repo.query!("SELECT title, prompt FROM palee_weekly_themes WHERE created_by_id IS NULL")

    assert length(rows) == 8
    locales = Enum.sort(ThemeTemplates.locales())

    for [title, prompt] <- rows do
      assert Enum.sort(Map.keys(title)) == locales
      assert Enum.sort(Map.keys(prompt)) == locales
    end
  end
end
