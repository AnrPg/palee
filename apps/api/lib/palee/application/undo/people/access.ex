defmodule Palee.Application.Undo.People.Access do
  @moduledoc """
  ADR-860: undo of who someone is in the box and where they work: roles,
  head coach, staff branches, home branch, and what a role unlocks. Each
  inverse runs through the same use case as the screen, so the same rules
  hold (who may grant which role, the last owner, nobody locks themselves
  out, branch managers stay inside their branches).

  A role change is offered only when neither direction leaves a client role
  (Μέλος box, Αθλητής) or changes the role the person buys as: leaving one
  cancels bookings and archives programmes, and the buyer role rewrites the
  finance profile, which setting the roles back would not bring back. A
  change of several people is taken back all or nothing.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.{ChangeMembershipRoles, SetHomeLocation, SetStaffLocationScope}
  alias Palee.Application.UndoOperations
  alias Palee.Organizations
  alias Palee.Organizations.Domain.MembershipPolicy

  @state_roles ~w(member athlete)

  @impl true
  def reversible_keys do
    %{
      "member.role_change" => ~w(member.roles_set),
      "member.coach_scope_change" => ~w(member.coach_scope_set),
      "member.branches_change" => ~w(member.branches_set),
      "member.home_branch_change" => ~w(member.home_branch_set),
      "role_access.change" => ~w(role_access.set)
    }
  end

  # ── Offers (called by the use cases) ──────────────────────────────────

  @doc """
  Offers a role change of one or more people: `changes` is a list of
  `{user_id, roles_before, roles_after}`. Nothing is offered when nothing
  changed or a change touches a client role.
  """
  def offer_roles(changes) do
    changes =
      changes
      |> Enum.map(fn {user_id, before, after_change} ->
        {user_id, names(before), names(after_change)}
      end)
      |> Enum.reject(fn {_user_id, before, after_change} -> before == after_change end)

    if changes != [] and Enum.all?(changes, &keeps_client_roles?/1) do
      people = fn pick ->
        Enum.map(changes, fn {user_id, before, after_change} ->
          {set, expected} = pick.(before, after_change)
          %{"user_id" => user_id, "roles" => set, "expect" => expected}
        end)
      end

      Palee.Undo.offer(%{
        undo: {"member.roles_set", %{"people" => people.(&{&1, &2})}},
        redo: {"member.roles_set", %{"people" => people.(&{&2, &1})}},
        label: people_label(changes)
      })
    end

    :ok
  end

  # Neither direction may touch what a role change does beyond the roles:
  # leaving a client role cancels bookings and archives programmes, and a
  # change of the role the person buys as rewrites their finance profile,
  # which setting the roles back would not undo. Staff seats are checked
  # again by the inverse (a full plan refuses it).
  defp keeps_client_roles?({_user_id, before, after_change}) do
    changed = (before -- after_change) ++ (after_change -- before)

    not Enum.any?(changed, &(&1 in @state_roles)) and
      MembershipPolicy.buyer_role(before) == MembershipPolicy.buyer_role(after_change)
  end

  defp people_label([{user_id, _before, _after}]), do: UndoOperations.person_label(user_id)

  defp people_label([{user_id, _before, _after} | rest]),
    do: "#{UndoOperations.person_label(user_id)} +#{length(rest)}"

  @doc "Offers a head coach change; `before` is the scope the coach had."
  def offer_coach_scope(user_id, before, after_change) do
    offer_pair(
      "member.coach_scope_set",
      %{"user_id" => user_id},
      "scope",
      to_string(before || :own),
      to_string(after_change),
      UndoOperations.person_label(user_id)
    )
  end

  @doc "Offers a staff branches change (`:all` or location ids)."
  def offer_branches(user_id, before, after_change) do
    offer_pair(
      "member.branches_set",
      %{"user_id" => user_id},
      "scope",
      scope_arg(before),
      scope_arg(after_change),
      UndoOperations.person_label(user_id)
    )
  end

  @doc "Offers a home branch change."
  def offer_home_branch(user_id, before, after_change) do
    offer_pair(
      "member.home_branch_set",
      %{"user_id" => user_id},
      "location_id",
      before,
      after_change,
      UndoOperations.person_label(user_id)
    )
  end

  @doc "Offers a change of what a role unlocks (`before`/`after` capability lists)."
  def offer_role_grants(role, before, after_change) do
    offer_pair(
      "role_access.set",
      %{"role" => to_string(role)},
      "capabilities",
      Enum.sort(before || []),
      Enum.sort(after_change || []),
      to_string(role)
    )
  end

  defp offer_pair(op, base, field, before, after_change, label) do
    if before != after_change do
      Palee.Undo.offer(%{
        undo: {op, Map.merge(base, %{field => before, "expect" => after_change})},
        redo: {op, Map.merge(base, %{field => after_change, "expect" => before})},
        label: label
      })
    end

    :ok
  end

  # ── Operations ────────────────────────────────────────────────────────

  @impl true
  # All or nothing: every person must still hold what the action left, and
  # every change runs in one transaction that rolls back at the first refusal
  # (seats, last owner, who may grant what), naming that person.
  def run("member.roles_set", %{"people" => [_ | _] = people}, context) do
    changed = Enum.find(people, &(current_roles(context, &1["user_id"]) != &1["expect"]))

    with :ok <- Organizations.authorize_capability(context, :grant_staff_roles),
         :ok <- stands(changed),
         {:ok, _memberships} <-
           context
           |> ChangeMembershipRoles.set_roles_together(
             Enum.map(people, &{&1["user_id"], &1["roles"]})
           )
           |> refused_person() do
      {:ok, %{}}
    end
  end

  def run("member.coach_scope_set", %{"user_id" => user_id} = args, context) do
    current = summary(context, user_id)["coach_scope"]

    with :ok <- expect(current == args["expect"]),
         {:ok, _membership} <- Organizations.set_coach_scope(context, user_id, args["scope"]),
         do: {:ok, %{}}
  end

  def run("member.branches_set", %{"user_id" => user_id, "scope" => scope} = args, context) do
    current = context |> Organizations.stored_location_scope(user_id) |> scope_arg()

    with :ok <- expect(current == args["expect"]),
         {:ok, _result} <- SetStaffLocationScope.call(context, user_id, scope_params(scope)),
         do: {:ok, %{}}
  end

  def run("member.home_branch_set", %{"user_id" => user_id} = args, context) do
    current = summary(context, user_id)["home_location_id"]

    with :ok <- expect(current == args["expect"]),
         {:ok, _membership} <- SetHomeLocation.call(context, user_id, args["location_id"]),
         do: {:ok, %{}}
  end

  def run("role_access.set", %{"role" => role, "capabilities" => capabilities} = args, context) do
    with {:ok, grants} <- Organizations.get_role_grants(context),
         :ok <- expect(Enum.sort(Map.get(grants, role, [])) == args["expect"]),
         {:ok, _grants} <- Organizations.set_role_grants(context, role, capabilities),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # ── Helpers ───────────────────────────────────────────────────────────

  defp stands(nil), do: :ok
  defp stands(person), do: {:error, {:conflict, person_details(person["user_id"], nil)}}

  defp refused_person({:error, {:person_refused, user_id, reason}}),
    do: {:error, {:conflict, person_details(user_id, reason)}}

  defp refused_person(result), do: result

  defp person_details(user_id, reason) do
    %{
      person_user_id: user_id,
      person_name: UndoOperations.person_label(user_id),
      reason: refusal(reason)
    }
  end

  defp refusal(nil), do: "changed_since"
  defp refusal(reason) when is_atom(reason), do: to_string(reason)
  defp refusal({reason, _details}) when is_atom(reason), do: to_string(reason)
  defp refusal(_reason), do: "refused"

  defp current_roles(context, user_id) do
    case summary(context, user_id) do
      %{"roles" => roles} -> names(roles)
      _none -> nil
    end
  end

  defp summary(context, user_id) when is_binary(user_id) do
    case Organizations.membership_summary(context.organization_id, user_id) do
      %{} = summary -> Map.new(summary, fn {key, value} -> {to_string(key), value} end)
      nil -> %{}
    end
  end

  defp summary(_context, _user_id), do: %{}

  defp names(roles), do: roles |> List.wrap() |> Enum.map(&to_string/1) |> Enum.sort()

  defp scope_arg(:all), do: "all"
  defp scope_arg(ids) when is_list(ids), do: Enum.sort(ids)
  defp scope_arg(_none), do: nil

  defp scope_params("all"), do: %{"all_locations" => true, "location_ids" => []}
  defp scope_params(ids) when is_list(ids), do: %{"all_locations" => false, "location_ids" => ids}
  defp scope_params(_scope), do: %{}
end
