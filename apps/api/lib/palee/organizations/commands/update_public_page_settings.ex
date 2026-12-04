defmodule Palee.Organizations.Commands.UpdatePublicPageSettings do
  @moduledoc """
  ADR-890/1011: what the public page shows of the business itself: whether
  visitors see how many clients it has (`show_member_count`) and how many
  people follow it (`show_follower_count`, which follows the member count
  until it is set). Needs `manage_settings`. Either may be left out.
  """

  alias Palee.Infrastructure.Tenancy.RepoContext
  alias Palee.Organizations.Domain.TenantAuthorization
  alias Palee.Organizations.OrganizationStore
  alias Palee.Organizations.Queries.GetPublicPageSettings

  @fields [:show_member_count, :show_follower_count]

  def call(%{organization_id: organization_id} = context, params)
      when is_binary(organization_id) and is_map(params) do
    with :ok <- TenantAuthorization.authorize_capability(context, :manage_settings),
         {:ok, changes} <- changes(params) do
      RepoContext.run(context, fn -> apply_change(organization_id, changes) end)
    end
  end

  def call(_context, _params), do: {:error, :organization_context_required}

  defp apply_change(organization_id, changes) when map_size(changes) == 0,
    do: {:ok, GetPublicPageSettings.read(organization_id)}

  defp apply_change(organization_id, changes) do
    with {:ok, settings} <- OrganizationStore.put_public_page_settings(organization_id, changes) do
      {:ok, GetPublicPageSettings.present(settings)}
    end
  end

  defp changes(params) do
    Enum.reduce_while(@fields, {:ok, %{}}, fn field, {:ok, acc} ->
      case Map.get(params, field, Map.get(params, Atom.to_string(field))) do
        nil -> {:cont, {:ok, acc}}
        value when is_boolean(value) -> {:cont, {:ok, Map.put(acc, field, value)}}
        _other -> {:halt, {:error, :invalid_public_page_settings}}
      end
    end)
  end
end
