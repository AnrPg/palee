defmodule Palee.Application.ChangeMembershipRoles do
  @moduledoc """
  An owner or admin changes what someone is in the gym (ADR-099). A new
  staff holder takes a staff seat of the plan (ADR-170). ADR-860: a change
  that leaves client roles alone can be undone
  (`Undo.People.Access.offer_roles/1`); `offer: false` leaves the offer to
  a caller that changes several people at once.
  """

  alias Palee.Application.{GoLive, OrganizationPlan}
  alias Palee.Application.Undo.People.Access
  alias Palee.Organizations

  @doc "Replaces the target's roles with one role."
  def set_role(context, user_id, role) do
    with :ok <- GoLive.check_role_grant(context, user_id, [role]),
         :ok <- OrganizationPlan.check_role_change(context, user_id, [role]) do
      before = roles_of(context, user_id)

      context
      |> Organizations.set_membership_role(user_id, role)
      |> offered(user_id, before, true)
    end
  end

  @doc "Sets every role the target holds."
  def set_roles(context, user_id, roles, opts \\ []) do
    with :ok <- GoLive.check_role_grant(context, user_id, roles),
         :ok <- OrganizationPlan.check_role_change(context, user_id, roles) do
      before = roles_of(context, user_id)

      context
      |> Organizations.set_membership_roles(user_id, roles)
      |> offered(user_id, before, Keyword.get(opts, :offer, true))
    end
  end

  @doc "Makes a coach a head coach or limits them to their own clients (ADR-100)."
  def set_coach_scope(context, user_id, scope) do
    before = summary_field(context, user_id, :coach_scope)

    with {:ok, membership} <- Organizations.set_coach_scope(context, user_id, scope) do
      Access.offer_coach_scope(user_id, before, membership.coach_scope)
      {:ok, membership}
    end
  end

  @doc "What a role unlocks beyond its defaults (ADR-099, «Πρόσβαση ρόλων»)."
  def set_role_grants(context, role, capabilities) do
    before =
      case Organizations.get_role_grants(context) do
        {:ok, grants} -> Map.get(grants, to_string(role), [])
        _error -> nil
      end

    with {:ok, grants} <- Organizations.set_role_grants(context, role, capabilities) do
      if before, do: Access.offer_role_grants(role, before, Map.get(grants, to_string(role), []))
      {:ok, grants}
    end
  end

  defp summary_field(%{organization_id: organization_id}, user_id, field) do
    case Organizations.membership_summary(organization_id, user_id) do
      %{} = summary -> Map.get(summary, field)
      nil -> nil
    end
  end

  defp summary_field(_context, _user_id, _field), do: nil

  defp roles_of(%{organization_id: organization_id}, user_id),
    do: Organizations.member_roles(organization_id, user_id)

  defp roles_of(_context, _user_id), do: []

  defp offered({:ok, membership} = result, user_id, before, true) do
    if before != [], do: Access.offer_roles([{user_id, before, membership.roles}])
    result
  end

  defp offered(result, _user_id, _before, _offer?), do: result
end
