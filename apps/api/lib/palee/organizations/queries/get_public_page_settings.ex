defmodule Palee.Organizations.Queries.GetPublicPageSettings do
  @moduledoc """
  ADR-890/1011: what the public page shows of the business itself. Readable by
  its staff; visitors never read the setting, only the counts
  `Palee.Organizations.public_member_counts/1` answers for.
  """

  alias Palee.Infrastructure.Tenancy.RepoContext
  alias Palee.Organizations.{OrganizationSetting, OrganizationStore}

  def call(%{organization_id: organization_id} = context) when is_binary(organization_id),
    do: RepoContext.run(context, fn -> read(organization_id) end)

  def call(_context), do: present(nil)

  @doc false
  def read(organization_id),
    do: organization_id |> OrganizationStore.get_organization_settings() |> present()

  @doc "The settings as the API shows them (off while the business has no settings row)."
  def present(%OrganizationSetting{show_member_count: members, show_follower_count: followers}) do
    members = members == true
    # ADR-1011: unset, the followers count follows the member count.
    %{
      show_member_count: members,
      show_follower_count: if(is_nil(followers), do: members, else: followers)
    }
  end

  def present(_none), do: %{show_member_count: false, show_follower_count: false}
end
