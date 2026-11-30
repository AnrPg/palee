defmodule Palee.Organizations.Commands.SetMembershipRole do
  @moduledoc """
  Changes an account's role **within one organization** (F-29).

  Roles belong to memberships, not to accounts. The previous admin-facing
  path wrote the global `users.role`, which meant an admin of one gym could
  change what an account was everywhere it belonged — and could do it to
  accounts that had never been a member of their gym at all, since the target
  was looked up by id with no membership check.

  Scoping the lookup to `context.organization_id` closes both halves: an
  account outside the acting organization simply has no membership to find.
  """

  alias Palee.Organizations.Domain.{MembershipPolicy, TenantAuthorization}
  alias Palee.Application.BroadcastUserSync
  alias Palee.Infrastructure.Tenancy.RepoContext
  alias Palee.Organizations.OrganizationStore
  alias Palee.Organizations.Commands.SetMembershipLocationScope
  alias Palee.{Finance, Scheduling, Workouts}

  @doc "Replaces the target's roles with one role (single-role callers)."
  def call(context, user_id, role) when is_binary(user_id) do
    case normalize_role(role) do
      {:ok, role} -> set_roles(context, user_id, [role])
      error -> error
    end
  end

  def call(_context, _user_id, _role), do: {:error, :not_found}

  @doc """
  Sets the full role set of an account in the context's gym (ADR-099,
  ADR-219). On someone else the actor must outrank them and be allowed to
  grant every role added or removed, so an admin can neither promote anyone
  to admin or owner nor touch an owner or a fellow admin. On oneself anyone
  adds or drops roles below their own top role, which never changes. A gym
  always keeps an owner.

  `broadcast: false` leaves telling the person and the admins to the caller
  (`broadcast/2`), e.g. after the commit of a transaction that changes
  several people at once (ADR-860).
  """
  def set_roles(context, user_id, roles, opts \\ [])

  def set_roles(context, user_id, roles, opts) when is_binary(user_id) do
    case authorize_actor(context, user_id) do
      # organization_memberships is a root tenant table: lookups, the update and
      # the staff broadcast run in the acting member's tenant scope (TD-046).
      :ok ->
        RepoContext.run(context, fn ->
          change_roles(context, user_id, roles, Keyword.get(opts, :broadcast, true))
        end)

      error ->
        error
    end
  end

  def set_roles(_context, _user_id, _roles, _opts), do: {:error, :not_found}

  @doc """
  ADR-871: sets the client roles of a person on behalf of the box itself,
  not of an acting member: their packages changed, staff accepted their
  request, or they changed it themselves with a package that covers it.
  The caller decided who may; the role set must keep the person's staff
  roles (`BoxRelation.apply_to/2`). Everything a role change does
  (bookings, assignments, finance user type, broadcasts) runs as for any.
  """
  def set_roles_for_relation(context, user_id, roles, opts \\ []) when is_binary(user_id) do
    RepoContext.run(context, fn ->
      with {:ok, roles} <- MembershipPolicy.normalize_roles(roles),
           {:ok, membership} <- fetch_membership(context, user_id),
           true <-
             Enum.reject(membership.roles, &(&1 in [:member, :athlete, :guest])) ==
               Enum.reject(roles, &(&1 in [:member, :athlete, :guest])) ||
               {:error, :staff_roles_changed} do
        if roles == membership.roles do
          {:ok, membership}
        else
          OrganizationStore.transaction(fn ->
            with :ok <- reconcile_role_owned_state(context, membership, roles),
                 {:ok, updated} <-
                   OrganizationStore.update_membership_roles(
                     context.organization_id,
                     membership.id,
                     roles
                   ),
                 :ok <- sync_finance_user_type(context, membership, roles) do
              {:ok, updated}
            end
          end)
          |> then(
            &if(Keyword.get(opts, :broadcast, true), do: broadcast_change(&1, context), else: &1)
          )
        end
      end
    end)
  end

  @doc "Tells the person and the box's admins that a membership's roles changed."
  def broadcast(context, membership) do
    RepoContext.run(context, fn -> broadcast_change({:ok, membership}, context) end)
  end

  defp change_roles(context, user_id, roles, broadcast?) do
    with {:ok, roles} <- MembershipPolicy.normalize_roles(roles),
         {:ok, membership} <- fetch_membership(context, user_id),
         who = if(self?(context, user_id), do: :self, else: :other),
         :ok <-
           MembershipPolicy.authorize_role_change(
             TenantAuthorization.roles(context),
             membership.roles,
             roles,
             who
           ),
         :ok <- authorize_branches(context, membership, roles, who),
         :ok <- keep_an_owner(context, membership, roles) do
      OrganizationStore.transaction(fn ->
        with :ok <- reconcile_role_owned_state(context, membership, roles),
             {:ok, updated} <-
               OrganizationStore.update_membership_roles(
                 context.organization_id,
                 membership.id,
                 roles
               ),
             :ok <- sync_finance_user_type(context, membership, roles) do
          {:ok, updated}
        end
      end)
      |> then(&if(broadcast?, do: broadcast_change(&1, context), else: &1))
    end
  end

  # Changing one's own lower roles needs no right to grant roles to others.
  defp authorize_actor(context, user_id) do
    if self?(context, user_id),
      do: :ok,
      else: TenantAuthorization.authorize_capability(context, :grant_staff_roles)
  end

  defp self?(context, user_id), do: Map.get(context, :user_id) == user_id

  # ADR-186: a branch manager changes only staff of their own branches. New
  # roles on oneself work where one already works.
  defp authorize_branches(_context, _membership, _roles, :self), do: :ok

  defp authorize_branches(context, membership, roles, :other),
    do: SetMembershipLocationScope.authorize_manage(context, membership, roles)

  defp keep_an_owner(context, membership, roles) do
    losing_owner? = :owner in membership.roles and :owner not in roles

    other_owner? =
      context.organization_id
      |> OrganizationStore.list_organization_memberships()
      |> Enum.any?(
        &(&1.id != membership.id and &1.status == :active and :owner in (&1.roles || [&1.role]))
      )

    if losing_owner? and not other_owner?, do: {:error, :last_owner}, else: :ok
  end

  # Restores the notification UpdateUserRole used to send, now carrying the
  # organization: a role only changed inside one tenant, so telling admins of
  # every other organization about it would be a small cross-tenant leak.
  defp broadcast_change({:ok, membership} = result, context) do
    BroadcastUserSync.for_user(membership.user_id, ["session"],
      reason: "role_changed",
      payload: %{
        role: to_string(membership.role),
        roles: Enum.map(membership.roles, &to_string/1),
        organization_id: context.organization_id
      }
    )

    admin_ids =
      context.organization_id
      |> OrganizationStore.list_organization_memberships()
      |> Enum.filter(
        &(&1.status == :active and Enum.any?(&1.roles, fn role -> role in [:owner, :admin] end))
      )
      |> Enum.map(& &1.user_id)

    BroadcastUserSync.for_users(admin_ids, ["admin_athletes", "admin_finance"],
      reason: "user_role_changed",
      payload: %{
        user_id: membership.user_id,
        role: to_string(membership.role),
        organization_id: context.organization_id
      }
    )

    result
  end

  defp broadcast_change(result, _context), do: result

  defp fetch_membership(context, user_id) do
    case OrganizationStore.get_membership(context.organization_id, user_id) do
      nil -> {:error, :not_found}
      membership -> {:ok, membership}
    end
  end

  # Leaving a role abandons the state that role owned. Carried over from the
  # old global-role path, but now scoped to the organization the change was
  # made in, so losing :athlete at one gym cannot archive assignments at
  # another.
  defp reconcile_role_owned_state(context, membership, roles) do
    keeps_bookings? = not cancels_bookings?(membership.roles, roles)

    # ADR-871: «Μέλος box και online αθλητής» becoming «Online αθλητής» keeps
    # the personal programming the athlete side holds.
    # A member becoming an athlete still leaves the member's assignments (ADR-125).
    keeps_assignments? = :athlete in membership.roles and :athlete in roles

    (membership.roles -- roles)
    |> Enum.reduce_while(:ok, fn lost, :ok ->
      case abandon_role_state(
             context,
             lost,
             membership.user_id,
             keeps_bookings?,
             keeps_assignments?
           ) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  @doc """
  ADR-812, ADR-871: whether a change cancels the person's future bookings:
  dropping «Μέλος box». An online athlete only books no classes (ADR-871
  replaced ADR-812 α, which kept them while the person stayed an athlete);
  a change that should keep them waits for them instead (`starts_on` of a
  relation request). Public so the ledger's preview (`ChangeClientRoles`)
  reads the same rule.
  """
  def cancels_bookings?(current, roles) do
    :member in List.wrap(current) and :member not in List.wrap(roles)
  end

  # ADR-812: the finance profile is held as the role the person now buys as,
  # so the ledger, analytics and package retirement read one truth.
  # Writes only when the stored value differs, so it also heals a profile
  # that went stale before ADR-812.
  defp sync_finance_user_type(context, membership, roles) do
    case MembershipPolicy.buyer_role(roles) do
      nil ->
        :ok

      role ->
        with {:ok, _count} <- Finance.sync_user_type(context, membership.user_id, role),
             do: :ok
    end
  end

  # ADR-125: members may also hold personal assignments and class variants;
  # leaving the role archives them like leaving :athlete does. ADR-871: the
  # bookings go with the role (an online athlete books no classes).
  defp abandon_role_state(context, :member, user_id, keeps_bookings?, true),
    do: cancel_bookings(context, user_id, keeps_bookings?)

  defp abandon_role_state(context, :member, user_id, keeps_bookings?, false) do
    with :ok <- cancel_bookings(context, user_id, keeps_bookings?),
         {:ok, _assignment_ids} <-
           Workouts.archive_active_assignments_for_athlete(context, user_id) do
      :ok
    end
  end

  defp abandon_role_state(context, :athlete, user_id, _keeps_bookings?, _keeps_assignments?) do
    case Workouts.archive_active_assignments_for_athlete(context, user_id) do
      {:ok, _assignment_ids} -> :ok
      error -> error
    end
  end

  defp abandon_role_state(_context, _role, _user_id, _keeps_bookings?, _keeps_assignments?),
    do: :ok

  defp cancel_bookings(_context, _user_id, true), do: :ok

  defp cancel_bookings(context, user_id, false) do
    with {:ok, release_facts} <-
           Scheduling.cancel_active_future_bookings_for_user(context, user_id) do
      release_booking_entitlements(context, release_facts)
    end
  end

  defp release_booking_entitlements(context, release_facts) do
    Enum.reduce_while(release_facts, :ok, fn fact, :ok ->
      case Finance.release_entitlement_source(
             context,
             fact.user_id,
             "scheduling",
             fact.scheduled_class_id,
             :class_visits,
             %{
               reason: "Membership role changed",
               idempotency_key: "role-transition-booking-release:#{fact.booking_id}"
             }
           ) do
        {:ok, _entry} -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp normalize_role(role) when is_atom(role), do: validate_role(role)

  defp normalize_role(role) when is_binary(role) do
    MembershipPolicy.roles()
    |> Enum.find(&(Atom.to_string(&1) == role))
    |> validate_role()
  end

  defp normalize_role(_role), do: {:error, [role: "is invalid"]}

  defp validate_role(role) when is_atom(role) and not is_nil(role) do
    if role in MembershipPolicy.roles(), do: {:ok, role}, else: {:error, [role: "is invalid"]}
  end

  defp validate_role(_role), do: {:error, [role: "is invalid"]}
end
