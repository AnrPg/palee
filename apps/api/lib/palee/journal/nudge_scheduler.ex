defmodule Palee.Journal.NudgeScheduler do
  @moduledoc "Facade over the configured `Journal.Ports.NudgeScheduler` (ADR-1000)."

  defp adapter, do: Application.fetch_env!(:palee, :journal_nudge_scheduler)

  def schedule_push(user_id, day, kind, at), do: adapter().schedule_push(user_id, day, kind, at)

  def schedule_first_post_welcome(author_id, post_id, organization_id),
    do: adapter().schedule_first_post_welcome(author_id, post_id, organization_id)
end
