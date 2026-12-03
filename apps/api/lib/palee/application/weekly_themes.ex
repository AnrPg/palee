defmodule Palee.Application.WeeklyThemes do
  @moduledoc """
  ADR-1000: the Palee tier of the Feed. The Palee team writes a theme for
  each week (and may name an athlete of the week); members read this
  week's in their own language.
  """

  alias Palee.Identity.UserStore
  alias Palee.Journal.{NudgeStore, WeeklyTheme}
  alias Palee.Journal.Domain.ThemeTemplates
  alias Palee.TimeZones.ZonedTime

  @doc "This week's theme for the person, in their language, or nil."
  def current(%{account: account}, now \\ DateTime.utc_now()) do
    zone = account.time_zone || ZonedTime.default_zone()

    today =
      case DateTime.shift_zone(now, zone) do
        {:ok, local} -> DateTime.to_date(local)
        {:error, _reason} -> DateTime.to_date(now)
      end

    {:ok, today |> NudgeStore.theme_for() |> present(account.preferred_locale)}
  end

  defp present(nil, _locale), do: nil

  defp present(theme, locale) do
    %{
      id: theme.id,
      starts_on: theme.starts_on,
      title: WeeklyTheme.text(theme.title, locale),
      prompt: WeeklyTheme.text(theme.prompt, locale),
      athlete: athlete(theme, locale)
    }
  end

  defp athlete(%{athlete_user_id: nil}, _locale), do: nil

  defp athlete(theme, locale) do
    case UserStore.get_by_id(theme.athlete_user_id) do
      nil ->
        nil

      user ->
        %{
          user_id: user.id,
          nickname: user.nickname,
          avatar_url: user.avatar_url,
          story: WeeklyTheme.text(theme.athlete_story, locale)
        }
    end
  end

  # -- Palee team ----------------------------------------------------------------

  @doc "Themes from four weeks ago on, oldest first."
  def list(now \\ DateTime.utc_now()),
    do: {:ok, now |> DateTime.to_date() |> Date.add(-28) |> NudgeStore.list_themes(52)}

  @doc "Writes a week's theme (one per Monday; the same Monday replaces it)."
  def put(%{user_id: user_id}, params) do
    params
    |> Map.new(fn {key, value} -> {to_string(key), value} end)
    |> Map.put("created_by_id", user_id)
    |> NudgeStore.put_theme()
  end

  def delete(id), do: NudgeStore.delete_theme(id)

  @doc "Ready themes and athlete-story patterns the Palee team starts a week from."
  @spec templates() :: %{themes: [map()], athlete_stories: [map()]}
  def templates,
    do: %{themes: ThemeTemplates.list(), athlete_stories: ThemeTemplates.athlete_stories()}
end
