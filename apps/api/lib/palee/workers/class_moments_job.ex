defmodule Palee.Workers.ClassMomentsJob do
  @moduledoc "Every minute: «Πριν & μετά το τμήμα» (ADR-850), the check-in 5′ before and «Πώς πήγε;» 15′ after."

  use Oban.Worker, queue: :notifications, max_attempts: 3, unique: [period: 50]

  alias Palee.Application.ClassMoments

  @impl Oban.Worker
  def perform(_job), do: ClassMoments.call()
end
