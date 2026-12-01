defmodule Palee.Organizations.Commands.UpdatePublicPageSettings do
  @moduledoc """
  ADR-890: what the public page shows of the business itself, today whether
  visitors see how many clients it has. Needs `manage_settings`.
  """

  alias Palee.Infrastructure.Tenancy.RepoContext
  alias Palee.Organizations.Domain.TenantAuthorization
  alias Palee.Organizations.OrganizationStore
  alias Palee.Organizations.Queries.GetPublicPageSettings

  def call(%{organization_id: organization_id} = context, params)
      when is_binary(organization_id) and is_map(params) do
    with :ok <- TenantAuthorization.authorize_capability(context, :manage_settings),
         {:ok, show} <- show_member_count(params) do
      RepoContext.run(context, fn -> apply_change(organization_id, show) end)
    end
  end

  def call(_context, _params), do: {:error, :organization_context_required}

  defp apply_change(organization_id, nil), do: {:ok, GetPublicPageSettings.read(organization_id)}

  defp apply_change(organization_id, show) do
    with {:ok, settings} <- OrganizationStore.put_show_member_count(organization_id, show) do
      {:ok, GetPublicPageSettings.present(settings)}
    end
  end

  defp show_member_count(params) do
    case Map.get(params, :show_member_count, Map.get(params, "show_member_count")) do
      nil -> {:ok, nil}
      show when is_boolean(show) -> {:ok, show}
      _other -> {:error, :invalid_public_page_settings}
    end
  end
end
