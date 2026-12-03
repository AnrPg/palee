defmodule Palee.Journal.NudgeStore do
  @moduledoc """
  Facade over the configured Journal-reminder adapter
  (`Journal.Ports.NudgeStore`, ADR-1000). Personal calls take the person's
  context and run inside a `RepoContext` session; platform calls do not.
  """

  alias Palee.Infrastructure.Tenancy.RepoContext

  defp adapter, do: Application.fetch_env!(:palee, :journal_nudge_store)

  @doc "Runs `fun` in the person's own session (owner-only rows, their activity)."
  def as_user(user_id, fun) when is_function(fun, 0),
    do: RepoContext.run(%{user_id: user_id}, fun)

  def frequency(user_id), do: as_user(user_id, fn -> adapter().frequency(user_id) end)

  def put_frequency(user_id, frequency),
    do: as_user(user_id, fn -> adapter().put_frequency(user_id, frequency) end)

  # The calls below run inside a session the caller opened with `as_user/2`.
  def frequency_in_session(user_id), do: adapter().frequency(user_id)
  def list_nudges(user_id, since), do: adapter().list_nudges(user_id, since)
  def record_push(attrs), do: adapter().record_push(attrs)

  def put_card(user_id, day, kind, template),
    do: adapter().put_card(user_id, day, kind, template)

  def dismiss_card(user_id, day, now), do: adapter().dismiss_card(user_id, day, now)
  def activity(since, limit), do: adapter().activity(since, limit)
  def post_count, do: adapter().post_count()

  def notes_between(user_id, from, to, limit),
    do: adapter().notes_between(user_id, from, to, limit)

  def recent_poster_names(user_id, since, limit),
    do: adapter().recent_poster_names(user_id, since, limit)

  # Platform data: no session.
  def users_at_local_hour(hour, now, after_id, limit),
    do: adapter().users_at_local_hour(hour, now, after_id, limit)

  def theme_for(day), do: adapter().theme_for(day)
  def list_themes(from, limit), do: adapter().list_themes(from, limit)
  def put_theme(attrs), do: adapter().put_theme(attrs)
  def delete_theme(id), do: adapter().delete_theme(id)
end
