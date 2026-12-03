defmodule Palee.Workers.JournalNudgePlannerJob do
  @moduledoc "Hourly (ADR-1000): schedules today's Journal push of everyone whose local clock reads 08:00."

  use Oban.Worker, queue: :notifications, max_attempts: 3, unique: [period: 3000]

  alias Palee.Application.JournalNudges

  @impl Oban.Worker
  def perform(_job), do: JournalNudges.plan()
end
