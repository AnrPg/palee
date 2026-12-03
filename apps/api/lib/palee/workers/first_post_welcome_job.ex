defmodule Palee.Workers.FirstPostWelcomeJob do
  @moduledoc """
  ADR-1000: «Σίγουρη απάντηση στην πρώτη ανάρτηση». After a person's very
  first post, their followers and (for a club post) the box's coaches are
  asked to say hi.
  """

  use Oban.Worker,
    queue: :notifications,
    max_attempts: 3,
    unique: [period: :infinity, keys: [:author_id]]

  alias Palee.Application.FirstPostWelcome

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    FirstPostWelcome.call(args["author_id"], args["post_id"], args["organization_id"])
  end
end
