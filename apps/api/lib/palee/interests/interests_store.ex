defmodule Palee.Interests.InterestsStore do
  @moduledoc """
  Facade over the interests adapter; a person's calls run in their
  `RepoContext` session (ADR-183). The platform calls go through SECURITY
  DEFINER functions that never return a person (ADR-950).
  """

  @behaviour Palee.Interests.Ports.InterestsStore

  alias Palee.Infrastructure.Tenancy.RepoContext

  defp adapter, do: Application.fetch_env!(:palee, :interests_store)

  @impl true
  def get(context), do: RepoContext.run(context, fn -> adapter().get(context) end)

  @impl true
  def put(context, attrs, now),
    do: RepoContext.run(context, fn -> adapter().put(context, attrs, now) end)

  @impl true
  def adopt_others(folded, target), do: adapter().adopt_others(folded, target)

  @impl true
  def popular(limit), do: adapter().popular(limit)
end
