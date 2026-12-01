defmodule Palee.Workers.ApplyInterestDecisionJob do
  @moduledoc """
  ADR-950: the Palee team decided a name people typed as «Άλλο» in «Τι
  κάνεις». When the decided kind is a discipline people can pick, their
  «Άλλο» becomes that discipline, keeping its level.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 5,
    unique: [period: 3_600, keys: [:folded, :target]]

  alias Palee.Application.MyInterests

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"folded" => folded, "target" => target}}) do
    _moved = MyInterests.adopt_decision(folded, target)
    :ok
  end
end
