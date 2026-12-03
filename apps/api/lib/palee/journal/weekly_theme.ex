defmodule Palee.Journal.WeeklyTheme do
  @moduledoc """
  ADR-1000: the Palee tier of the Feed, written by the Palee team: the
  week's theme (title and prompt by locale) and, optionally, the athlete of
  the week with their story. A week starts on a Monday.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "palee_weekly_themes" do
    field(:starts_on, :date)
    field(:title, :map)
    field(:prompt, :map)
    field(:athlete_user_id, :binary_id)
    field(:athlete_story, :map)
    field(:created_by_id, :binary_id)
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(theme, attrs) do
    theme
    |> cast(attrs, [:starts_on, :title, :prompt, :athlete_user_id, :athlete_story, :created_by_id])
    |> validate_required([:starts_on, :title, :prompt])
    |> validate_change(:starts_on, fn :starts_on, date ->
      if Date.day_of_week(date) == 1, do: [], else: [starts_on: "must be a Monday"]
    end)
    |> validate_texts(:title, 80)
    |> validate_texts(:prompt, 280)
    |> validate_texts(:athlete_story, 400)
    |> check_constraint(:starts_on, name: :palee_weekly_themes_monday_check)
    |> unique_constraint(:starts_on)
  end

  # Text by locale: at least one, each a short non-empty string.
  defp validate_texts(changeset, field, max) do
    validate_change(changeset, field, fn ^field, texts ->
      valid? =
        is_map(texts) and map_size(texts) > 0 and map_size(texts) <= 20 and
          Enum.all?(texts, fn {locale, text} ->
            is_binary(locale) and byte_size(locale) <= 10 and is_binary(text) and
              String.trim(text) != "" and String.length(text) <= max
          end)

      if valid?, do: [], else: [{field, "must be texts by locale, up to #{max} characters"}]
    end)
  end

  @doc "The text in `locale`, else English, else Greek, else any."
  def text(nil, _locale), do: nil

  def text(texts, locale) when is_map(texts) do
    language = locale |> to_string() |> String.split(["-", "_"]) |> hd()

    texts[to_string(locale)] || texts[language] || texts["en"] || texts["el"] ||
      texts |> Map.values() |> List.first()
  end
end
