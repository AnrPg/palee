defmodule Palee.Application.ListFinanceMembers do
  alias Palee.Application.{BranchReport, FinanceValueOverrides}
  alias Palee.{Finance, Identity, Organizations}
  alias Palee.Organizations.Domain.MembershipPolicy

  # TD-092: the rows are the gym's own active clients. The `users` table has no
  # RLS, so listing every account leaked the nickname and id of every user on
  # the platform to any gym's finance desk (their finance columns were merely
  # empty). The finance reads run in the caller's tenant scope (the controller
  # wraps each action in `Finance.with_tenant_context/2`).
  #
  # ADR-186 §7: with `location_ids` the rows are the people whose home branch
  # is in the filter (`BranchReport`, the shared attribution); without it the
  # list stays the whole gym, since people roam between branches (§3).
  def call(context, params \\ %{}) do
    params = params || %{}
    limit = parse_limit(params["limit"] || params[:limit])
    report = BranchReport.resolve_list(context, params)

    # ADR-217: the ledger lists clients only (a member or athlete role).
    # Owners, coaches and other staff never have a package, so they are
    # neither listed nor shown with a placeholder status.
    users =
      context
      |> Organizations.list_client_user_ids()
      |> BranchReport.people_only(report, & &1)
      |> Identity.list_by_ids()
      |> Enum.reject(&(&1.role == :admin))
      |> Enum.sort_by(& &1.nickname)

    user_ids = Enum.map(users, & &1.id)
    roles_by_user = Organizations.member_roles_by_user(context)

    finance_summaries =
      Finance.search_member_summaries(%{
        user_ids: user_ids,
        limit: length(user_ids)
      })

    referrals_made =
      Finance.list_referral_events()
      |> Enum.group_by(& &1.referrer_user_id)

    members =
      users
      |> Enum.map(&build_row(&1, finance_summaries, referrals_made, roles_by_user))
      |> Enum.take(limit)

    {:ok,
     %{
       members: members,
       meta: %{total: length(users), limit: limit},
       branch_filter: BranchReport.filter_payload(report)
     }}
  end

  defp build_row(user, finance_summaries, referrals_made, roles_by_user) do
    profile = Map.get(finance_summaries, user.id)
    membership = if profile, do: profile.membership, else: nil
    active_sub = if profile, do: profile.active_package_subscription, else: nil

    made =
      referrals_made
      |> Map.get(user.id, [])
      |> Enum.map(& &1.referred_user_id)

    %{
      id: user.id,
      nickname: user.nickname,
      # ANR 2026-11-29: the ledger shows the person's photo (and card) by the name.
      avatar_url: Map.get(user, :avatar_url),
      identity_role: client_role(roles_by_user, user),
      # ADR-812: every role the person holds in the box, client roles first;
      # the ledger shows them all and filters by any of them.
      roles: box_roles(roles_by_user, user),
      membership: membership,
      active_package_subscription: active_sub,
      referrals_made_user_ids: made,
      credit_balance: profile && Map.get(profile, :credit_balance),
      credit_balance_cents: profile && Map.get(profile, :credit_balance_cents),
      outstanding_balance_cents: profile && Map.get(profile, :outstanding_balance_cents, 0),
      last_payment_on: profile && Map.get(profile, :last_payment_on),
      last_payment_amount_cents: profile && Map.get(profile, :last_payment_amount_cents),
      # ADR-274: the oldest charge that fell due unpaid, and the values staff
      # set by hand (shown with a dot and a tooltip in the ledger).
      oldest_unpaid_due_on: profile && Map.get(profile, :oldest_unpaid_due_on),
      # The one standing every screen shows (MemberStatus.standing/3).
      standing: profile && Map.get(profile, :standing),
      overrides:
        FinanceValueOverrides.with_names((profile && Map.get(profile, :overrides)) || []),
      notes: membership && Map.get(membership, :notes)
    }
  end

  @client_first [
    :athlete,
    :member,
    :guest,
    :owner,
    :admin,
    :coach,
    :front_desk,
    :accountant,
    :janitor
  ]

  defp box_roles(roles_by_user, user) do
    held =
      case Map.get(roles_by_user, user.id) do
        %{roles: roles} when is_list(roles) -> Enum.map(roles, &to_atom_role/1)
        _none -> [:member]
      end

    for role <- @client_first, role in held, do: Atom.to_string(role)
  end

  defp to_atom_role(role) when is_atom(role), do: role

  defp to_atom_role(role) when is_binary(role),
    do: Enum.find(@client_first, :member, &(Atom.to_string(&1) == role))

  defp client_role(roles_by_user, user) do
    case Map.get(roles_by_user, user.id) do
      %{roles: roles} -> roles |> MembershipPolicy.client_role() |> to_string()
      nil -> "member"
    end
  end

  defp parse_limit(nil), do: 5_000

  defp parse_limit(v) when is_binary(v),
    do: v |> Integer.parse() |> elem(0) |> min(5_000) |> max(1)

  defp parse_limit(v) when is_integer(v), do: min(v, 5_000) |> max(1)
end
