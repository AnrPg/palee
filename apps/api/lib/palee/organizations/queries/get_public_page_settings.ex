defmodule Palee.Organizations.Queries.GetPublicPageSettings do
  @moduledoc """
  ADR-890: what the public page shows of the business itself. Readable by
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
  def present(%OrganizationSetting{show_member_count: show}),
    do: %{show_member_count: show == true}

  def present(_none), do: %{show_member_count: false}
end
