defmodule Palee.Organizations.BoxRelationRequestStore do
  @moduledoc "ADR-871: dispatches to the configured `Palee.Organizations.Ports.BoxRelationRequestStore`."

  @behaviour Palee.Organizations.Ports.BoxRelationRequestStore

  alias Palee.Infrastructure.Tenancy.RepoContext

  defp adapter, do: Application.fetch_env!(:palee, :box_relation_request_store)

  @doc "Runs `fun` inside the scope of `context` (`organization_id`, `user_id`)."
  def with_scope(context, fun) when is_function(fun, 0), do: RepoContext.run(context, fun)

  @impl true
  def create(params), do: adapter().create(params)
  @impl true
  def get(id), do: adapter().get(id)
  @impl true
  def open_for(user_id), do: adapter().open_for(user_id)
  @impl true
  def list_requested, do: adapter().list_requested()
  @impl true
  def list_due(today), do: adapter().list_due(today)
  @impl true
  def open_by_organization(user_id, organization_ids),
    do: adapter().open_by_organization(user_id, organization_ids)

  @impl true
  def transition(id, from, params), do: adapter().transition(id, from, params)
end
