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

  @doc """
  Sets every role the target holds. `offer: false` offers no undo;
  `broadcast: false` leaves telling people to the caller.
  """
  def set_roles(context, user_id, roles, opts \\ []) do
    with :ok <- GoLive.check_role_grant(context, user_id, roles),
         :ok <- OrganizationPlan.check_role_change(context, user_id, roles) do
      before = roles_of(context, user_id)

      context
      |> Organizations.set_membership_roles(user_id, roles, Keyword.take(opts, [:broadcast]))
      |> offered(user_id, before, Keyword.get(opts, :offer, true))
    end
  end

  @doc """
  ADR-860: sets the roles of several people (`[{user_id, roles, expected}]`)
  all or nothing, in one transaction:

    * their memberships are locked first and each must still hold
      `expected` (role names, any order; nil skips the check), else
      `{:error, {:person_changed, user_id}}`;
    * then each goes through `set_roles/4` with its rules (who may grant
      what, branches, the last owner, the plan's seats counted with the
      changes before it); the first refusal answers `{:error,
      {:person_refused, user_id, reason}}`.

  Either error rolls everything back. The person and the admins hear of the
  changes only after the commit (`Palee.AfterCommit`, so inside the undo
  engine's own transaction they wait for that one).
  """
  def set_roles_together(context, changes) when is_list(changes) do
    fn ->
      with :ok <- still_holding(context, changes),
           do: Enum.reduce_while(changes, {:ok, []}, &set_one(context, &1, &2))
    end
    |> Organizations.transaction()
    |> case do
      {:ok, memberships} ->
        memberships = Enum.reverse(memberships)

        Palee.AfterCommit.defer(fn ->
          Enum.each(memberships, &Organizations.broadcast_membership_roles(context, &1))
        end)

        {:ok, memberships}

      error ->
        error
    end
  end

  defp still_holding(context, changes) do
    held = Organizations.lock_member_roles(context, Enum.map(changes, &elem(&1, 0)))

    Enum.find_value(changes, :ok, fn
      {_user_id, _roles, nil} ->
        nil

      {user_id, _roles, expected} ->
        if sorted(Map.get(held, user_id)) != sorted(expected),
          do: {:error, {:person_changed, user_id}}
    end)
  end

  defp sorted(nil), do: nil
  defp sorted(roles), do: roles |> Enum.map(&to_string/1) |> Enum.sort()

  defp set_one(context, {user_id, roles, _expected}, {:ok, done}) do
    case set_roles(context, user_id, roles, offer: false, broadcast: false) do
      {:ok, membership} -> {:cont, {:ok, [membership | done]}}
      {:error, reason} -> {:halt, {:error, {:person_refused, user_id, reason}}}
      other -> {:halt, {:error, {:person_refused, user_id, other}}}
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
