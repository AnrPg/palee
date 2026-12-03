defmodule Palee.Infrastructure.Journal.ObanNudgeScheduler do
  @moduledoc """
  Oban adapter of `Journal.Ports.NudgeScheduler` (ADR-1000): one unique job
  per person and day for a push, one per author for the first-post welcome.
  Where Oban is not started (tests) nothing is scheduled.
  """

  @behaviour Palee.Journal.Ports.NudgeScheduler

  require Logger

  alias Palee.Workers.{FirstPostWelcomeJob, JournalNudgeJob}

  @impl true
  def schedule_push(user_id, %Date{} = day, kind, %DateTime{} = at) do
    %{user_id: user_id, day: Date.to_iso8601(day), kind: kind}
    |> JournalNudgeJob.new(scheduled_at: at)
    |> insert()
  end

  @impl true
  def schedule_first_post_welcome(author_id, post_id, organization_id) do
    %{author_id: author_id, post_id: post_id, organization_id: organization_id}
    |> FirstPostWelcomeJob.new()
    |> insert()
  end

  defp insert(changeset) do
    if Application.get_env(:palee, :start_oban, true) do
      case Oban.insert(changeset) do
        {:ok, _job} ->
          :ok

        {:error, reason} ->
          Logger.warning("journal_nudge_schedule_failed #{inspect(reason)}")
          {:error, reason}
      end
    else
      :ok
    end
  end
end
