defmodule Palee.Application.GetPersonCard do
  @moduledoc """
  The person card staff see when they hover a person's photo or name in the
  console (ANR 2026-11-29): who they are, and only what the caller's rights
  in the box allow.

  * everyone on the staff: name, @handle and photo of a person of the box;
  * `view_directory` (a coach: own clients only): roles, member since and
    the last class they came to;
  * `view_membership_status`: the package and the one standing every screen
    shows (MemberStatus.standing/3), the debt only with `take_payments` or
    `view_finance_reports`;
  * `view_billing_contacts`: the login's email and the box's SMS number.

  The card shows the same standing as the member's profile and the ledger,
  never a status of its own.
  """

  alias Palee.Application.{AuthorizeClientAccess, TenantUserAccess}
  alias Palee.{Channels, Finance, Organizations, Scheduling}

  def call(context, user_id) do
    with {:ok, user} <- TenantUserAccess.fetch_active_user(context, user_id) do
      summary = Organizations.membership_summary(context.organization_id, user.id)

      {:ok,
       %{
         person: %{
           id: user.id,
           nickname: user.nickname,
           handle: Map.get(user, :handle),
           avatar_url: Map.get(user, :avatar_url),
           # ADR-871: «Ανεξάρτητος coach», «Coach στο <box>».
           coach_badge: Map.get(Palee.Application.CoachBadges.lookup(context, [user.id]), user.id)
         },
         directory:
           if(may?(context, :view_directory, user.id), do: directory(context, user, summary)),
         membership:
           if(may?(context, :view_membership_status, user.id),
             do: membership(context, user.id, money?(context, user.id))
           ),
         contact: if(may?(context, :view_billing_contacts, user.id), do: contact(context, user)),
         # Whether the card may offer the person's «Οικονομικά».
         finance_access:
           may?(context, :take_payments, user.id) or may?(context, :manage_billing, user.id)
       }}
    end
  end

  defp may?(context, capability, user_id),
    do: AuthorizeClientAccess.call(context, capability, user_id) == :ok

  defp money?(context, user_id),
    do: may?(context, :take_payments, user_id) or may?(context, :view_finance_reports, user_id)

  defp directory(context, user, summary) do
    %{
      roles: (summary && summary.roles) || [],
      member_since: Organizations.joined_at(context, user.id),
      last_visit_at: Scheduling.last_attended_at(context, user.id)
    }
  end

  defp membership(context, user_id, money?) do
    profile =
      context
      |> Finance.search_member_summaries(%{user_ids: [user_id], limit: 1})
      |> Map.get(user_id)

    case profile do
      nil ->
        nil

      profile ->
        %{
          standing: standing(Map.get(profile, :standing), money?),
          package: package(context, Map.get(profile, :active_package_subscription))
        }
    end
  end

  # Without money rights the card says nothing about a debt, rather than
  # «no debt».
  defp standing(nil, _money?), do: nil
  defp standing(standing, true), do: standing

  defp standing(standing, false),
    do: Map.merge(standing, %{outstanding_cents: 0, unpaid_since: nil})

  defp package(_context, nil), do: nil

  defp package(context, subscription) do
    period = Map.get(subscription, :current_period) || %{}

    %{
      name: package_name(context, subscription),
      ends_on: Map.get(period, :ends_on) || Map.get(subscription, :ends_on),
      renews: Map.get(period, :renews) == true
    }
  end

  defp package_name(context, subscription) do
    named =
      case Map.get(subscription, :membership_package_id) do
        nil ->
          nil

        id ->
          case Finance.get_package(context, id) do
            %{name: name} -> name
            _none -> nil
          end
      end

    named || Map.get(subscription, :package_code_snapshot) ||
      Map.get(subscription, :package_family_snapshot)
  end

  defp contact(context, user) do
    %{email: Map.get(user, :email), phone_e164: sms_number(context, user.id)}
  end

  defp sms_number(context, user_id) do
    with {:ok, person} <- Channels.person(%{user_id: user_id}),
         %{phone_e164: phone} when is_binary(phone) <- Channels.find_contact(context, person) do
      phone
    else
      _none -> nil
    end
  end
end
