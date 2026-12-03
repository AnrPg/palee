defmodule Palee.Workers.JournalNudgeJob do
  @moduledoc """
  ADR-1000: one person's Journal push of one local day, scheduled by the
  planner at a minute of their window. It checks again before it sends.
  Unique per person and day, so a second plan never doubles it.
  """

  use Oban.Worker,
    queue: :notifications,
    max_attempts: 3,
    unique: [
      period: 86_400,
      keys: [:user_id, :day],
      states: [:available, :scheduled, :executing, :retryable, :completed]
    ]

  alias Palee.Application.JournalNudges

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"user_id" => user_id, "day" => day, "kind" => kind}}) do
    case JournalNudges.send(user_id, Date.from_iso8601!(day), kind) do
      {:error, reason} -> {:error, reason}
      _sent_or_skipped -> :ok
    end
  end
end
