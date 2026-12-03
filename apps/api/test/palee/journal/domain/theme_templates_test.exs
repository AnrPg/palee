defmodule Palee.Journal.Domain.ThemeTemplatesTest do
  use ExUnit.Case, async: true

  alias Palee.ContentTranslations.Domain.TranslationPolicy
  alias Palee.Journal.Domain.ThemeTemplates
  alias Palee.Journal.WeeklyTheme

  test "the templates are written in every app locale" do
    assert Enum.sort(ThemeTemplates.locales()) == Enum.sort(TranslationPolicy.locales())

    for template <- ThemeTemplates.list(), field <- [:title, :prompt] do
      assert Enum.sort(Map.keys(Map.fetch!(template, field))) ==
               Enum.sort(ThemeTemplates.locales()),
             "#{template.id} #{field}"
    end

    for %{id: id, story: story} <- ThemeTemplates.athlete_stories() do
      assert Enum.sort(Map.keys(story)) == Enum.sort(ThemeTemplates.locales()), id
    end
  end

  test "ids are unique slugs and every group is known" do
    ids =
      Enum.map(ThemeTemplates.list(), & &1.id) ++
        Enum.map(ThemeTemplates.athlete_stories(), & &1.id)

    assert ids == Enum.uniq(ids)
    assert Enum.all?(ids, &(&1 =~ ~r/^[a-z0-9]+(-[a-z0-9]+)*$/))
    assert Enum.all?(ThemeTemplates.list(), &(&1.group in ThemeTemplates.groups()))

    assert ThemeTemplates.list() |> Enum.map(& &1.group) |> Enum.chunk_by(& &1) |> length() ==
             length(ThemeTemplates.groups())
  end

  test "every athlete story has exactly one {feat} in every locale" do
    for %{id: id, story: story} <- ThemeTemplates.athlete_stories(), {locale, text} <- story do
      assert length(String.split(text, "{feat}")) == 2, "#{id} #{locale}"
    end
  end

  test "a template saves as a week as it is, story filled in" do
    monday = ~D[2026-12-07]
    [story | _] = ThemeTemplates.athlete_stories()

    for template <- ThemeTemplates.list() do
      changeset =
        WeeklyTheme.changeset(%WeeklyTheme{}, %{
          starts_on: monday,
          title: template.title,
          prompt: template.prompt,
          athlete_story:
            Map.new(story.story, fn {locale, text} ->
              {locale, String.replace(text, "{feat}", String.duplicate("x", 60))}
            end)
        })

      assert changeset.valid?, "#{template.id}: #{inspect(changeset.errors)}"
    end
  end
end
