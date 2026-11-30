defmodule Palee.Application.BoxRelations do
  @moduledoc """
  ADR-871: the relation with a box (Μέλος box, Online αθλητής, or both).

    * **The person** sees, per box they are a client of, their relation, what
      the box offers and any open request (`mine/1`), and changes it
      (`change/3`): at once when their active packages already cover it,
      otherwise as a request the staff answer. A change that drops the
      classes may wait until the day after their last booked class
      (`after_bookings: true`), so those bookings stay.
    * **The staff** with `manage_memberships` list the requests (`list/1`)
      and accept or decline them (`decide/3`).
    * **The packages** move it (`handle_event/2` on
      `:client_packages_changed`): when the set of active packages changes,
      the client roles become the relation those packages give, and the
      person is told. With no package giving a relation the last one stays.
    * **The clock** applies accepted requests whose day came
      (`apply_due/2`, hourly).

  The relation is the client roles (`BoxRelation`), changed only through
  `SetMembershipRole.set_roles_for_relation/4`.
  """

  @behaviour Palee.DomainEvents.Handler

  require Logger

  alias Palee.{Finance, Identity, Notifications, Organizations, Scheduling}
  alias Palee.Organizations.BoxRelationRequestStore, as: Store
  alias Palee.Organizations.OrganizationStore
  alias Palee.Organizations.Commands.SetMembershipRole
  alias Palee.Organizations.Domain.{BoxRelation, MembershipPolicy}

  # ── The person ──────────────────────────────────────────────────────────

  @doc """
  Per box the person is a client of: their relation, whether the box offers
  online programming, their open request, and the day after their last
  booked class (for «Ξεκίνα μετά τις κρατήσεις σου»).
  """
  def mine(%{id: user_id}) do
    entries =
      user_id
      |> Organizations.list_memberships()
      |> Organizations.current_memberships()
      |> Enum.filter(&(BoxRelation.of_roles(&1.membership.roles) != nil))

    open =
      Store.with_scope(%{user_id: user_id}, fn ->
        Store.open_by_organization(user_id, Enum.map(entries, & &1.organization.id))
      end)

    Enum.map(entries, &present_mine(&1, user_id, Map.get(open, &1.organization.id)))
  end

  @doc """
  Changes the person's relation with the box `slug` (one of their boxes).
  `opts`: `after_bookings: true` waits for the last booked class when the
  change drops the classes. Returns `{:ok, %{outcome: "changed" |
  "scheduled" | "requested", box: entry}}`.
  """
  def change(%{id: user_id} = user, slug, relation, opts \\ []) do
    with {:ok, to} <- BoxRelation.parse(relation),
         {:ok, entry} <- my_box(user_id, slug),
         scope = %{organization_id: entry.organization.id, user_id: user_id},
         from = BoxRelation.of_roles(entry.membership.roles),
         true <- from != nil || {:error, :not_a_box_client},
         true <- from != to || {:error, :box_relation_unchanged},
         :ok <- offered(scope, to),
         nil <- Store.with_scope(scope, fn -> Store.open_for(user_id) end),
         starts_on = starts_on(scope, user_id, from, to, Keyword.get(opts, :after_bookings)),
         package_relation = package_relation(scope, user_id),
         {:ok, outcome} <-
           do_change(scope, user, from, to, starts_on, BoxRelation.covered?(to, package_relation)) do
      {:ok, %{outcome: outcome, box: refreshed(user_id, slug)}}
    else
      %{} -> {:error, :box_relation_request_open}
      error -> error
    end
  end

  # The packages already cover it: no one needs to answer.
  defp do_change(scope, _user, from, to, nil, true) do
    now = DateTime.utc_now()

    with {:ok, _membership} <- apply_relation(scope, scope.user_id, to),
         {:ok, _request} <-
           Store.with_scope(scope, fn ->
             Store.create(%{
               user_id: scope.user_id,
               from_relation: to_string(from),
               to_relation: to_string(to),
               status: "applied",
               decided_at: now,
               decided_by_id: scope.user_id,
               applied_at: now
             })
           end) do
      {:ok, "changed"}
    end
  end

  defp do_change(scope, _user, from, to, %Date{} = starts_on, true) do
    with {:ok, _request} <-
           Store.with_scope(scope, fn ->
             Store.create(%{
               user_id: scope.user_id,
               from_relation: to_string(from),
               to_relation: to_string(to),
               starts_on: starts_on,
               status: "scheduled",
               decided_at: DateTime.utc_now(),
               decided_by_id: scope.user_id
             })
           end),
         do: {:ok, "scheduled"}
  end

  defp do_change(scope, user, from, to, starts_on, false) do
    with {:ok, request} <-
           Store.with_scope(scope, fn ->
             Store.create(%{
               user_id: scope.user_id,
               from_relation: to_string(from),
               to_relation: to_string(to),
               starts_on: starts_on,
               status: "requested"
             })
           end) do
      notify_staff(scope, request, user)
      {:ok, "requested"}
    end
  end

  @doc "Withdraws the person's open request (waiting or scheduled) at the box `slug`."
  def cancel(%{id: user_id}, slug) do
    with {:ok, entry} <- my_box(user_id, slug),
         scope = %{organization_id: entry.organization.id, user_id: user_id},
         %{id: id} <-
           Store.with_scope(scope, fn -> Store.open_for(user_id) end) || {:error, :not_found},
         {:ok, _closed} <-
           Store.with_scope(scope, fn ->
             Store.transition(id, ["requested", "scheduled"], %{
               status: "cancelled",
               decided_at: DateTime.utc_now(),
               decided_by_id: user_id
             })
           end) do
      {:ok, %{box: refreshed(user_id, slug)}}
    end
  end

  # ── The staff ───────────────────────────────────────────────────────────

  @doc "Requests of the box in `context` waiting for an answer, oldest first."
  def list(context) do
    requests = Store.with_scope(scope_of(context), &Store.list_requested/0)
    people = requests |> Enum.map(& &1.user_id) |> Identity.list_by_ids() |> Map.new(&{&1.id, &1})
    Enum.map(requests, &present_staff(&1, people[&1.user_id]))
  end

  @doc "Accepts (`\"accept\"`) or declines (`\"decline\"`) a waiting request."
  def decide(context, request_id, action) do
    scope = scope_of(context)
    now = DateTime.utc_now()

    with {:ok, accept?} <- decision(action),
         %{} = request <-
           Store.with_scope(scope, fn -> Store.get(request_id) end) || {:error, :not_found},
         true <- request.status == "requested" || {:error, :box_relation_request_closed},
         {:ok, closed} <- close(scope, request, accept?, now) do
      notify_decision(context.organization_id, closed)
      {:ok, present_staff(closed, Identity.find_by_id(closed.user_id))}
    end
  end

  defp decision("accept"), do: {:ok, true}
  defp decision("decline"), do: {:ok, false}
  defp decision(_other), do: {:error, :invalid_box_relation_decision}

  defp close(scope, request, false, now) do
    Store.with_scope(scope, fn ->
      Store.transition(request.id, ["requested"], %{
        status: "declined",
        decided_at: now,
        decided_by_id: scope.user_id
      })
    end)
  end

  defp close(scope, request, true, now) do
    today = Organizations.local_today(scope.organization_id)

    if match?(%Date{}, request.starts_on) and Date.compare(request.starts_on, today) == :gt do
      Store.with_scope(scope, fn ->
        Store.transition(request.id, ["requested"], %{
          status: "scheduled",
          decided_at: now,
          decided_by_id: scope.user_id
        })
      end)
    else
      # The roles and the request move together; the person and the admins
      # hear of the roles once both are saved.
      OrganizationStore.transaction(fn ->
        with {:ok, to} <- BoxRelation.parse(request.to_relation),
             {:ok, membership} <-
               apply_relation(scope, request.user_id, to, broadcast: false),
             {:ok, applied} <-
               Store.with_scope(scope, fn ->
                 Store.transition(request.id, ["requested"], %{
                   status: "applied",
                   decided_at: now,
                   decided_by_id: scope.user_id,
                   applied_at: now
                 })
               end) do
          {:ok, {applied, membership}}
        end
      end)
      |> case do
        {:ok, {applied, membership}} ->
          SetMembershipRole.broadcast(scope, membership)
          {:ok, applied}

        error ->
          error
      end
    end
  end

  # ── The clock ───────────────────────────────────────────────────────────

  @doc "Applies the box's accepted requests whose day came (hourly job)."
  def apply_due(%{organization_id: organization_id} = context, today \\ nil) do
    today = today || Organizations.local_today(organization_id)
    scope = %{organization_id: organization_id}

    scope
    |> Store.with_scope(fn -> Store.list_due(today) end)
    |> Enum.each(fn request ->
      with {:ok, to} <- BoxRelation.parse(request.to_relation),
           {:ok, _membership} <- apply_relation(scope, request.user_id, to),
           {:ok, applied} <-
             Store.with_scope(scope, fn ->
               Store.transition(request.id, ["scheduled"], %{
                 status: "applied",
                 applied_at: DateTime.utc_now()
               })
             end) do
        notify_changed(context, applied.user_id, to, :scheduled, [])
      else
        error ->
          Logger.warning("box relation request #{request.id} not applied: #{inspect(error)}")
      end
    end)
  end

  # ── The packages ────────────────────────────────────────────────────────

  @impl true
  def handle_event(:client_packages_changed, payload) do
    follow_packages(payload)
    :ok
  end

  def handle_event(_name, _payload), do: :ok

  @doc """
  Sets the relation the active packages give (`grants`, one list per
  package). Nothing moves when they give none, when the person holds no
  client role (staff, guests), or when the relation is already that.
  """
  def follow_packages(%{organization_id: organization_id, user_id: user_id} = payload) do
    scope = %{organization_id: organization_id}
    roles = Organizations.member_roles(organization_id, user_id)
    current = BoxRelation.of_roles(roles)
    target = BoxRelation.of_packages(Map.get(payload, :grants, []))

    cond do
      is_nil(target) or is_nil(current) or target == current ->
        :ok

      true ->
        with {:ok, _membership} <- apply_relation(scope, user_id, target) do
          close_matching_request(scope, user_id, target)
          notify_changed(scope, user_id, target, :packages, Map.get(payload, :package_names, []))
          :ok
        end
    end
  end

  defp close_matching_request(scope, user_id, target) do
    Store.with_scope(scope, fn ->
      case Store.open_for(user_id) do
        %{id: id, to_relation: to} ->
          status = if to == to_string(target), do: "applied", else: "cancelled"
          now = DateTime.utc_now()

          Store.transition(
            id,
            ["requested", "scheduled"],
            %{status: status, decided_at: now}
            |> then(&if(status == "applied", do: Map.put(&1, :applied_at, now), else: &1))
          )

        nil ->
          :ok
      end
    end)
  end

  # ── Helpers ─────────────────────────────────────────────────────────────

  defp apply_relation(scope, user_id, relation, opts \\ []) do
    roles =
      BoxRelation.apply_to(Organizations.member_roles(scope.organization_id, user_id), relation)

    SetMembershipRole.set_roles_for_relation(
      %{organization_id: scope.organization_id, user_id: Map.get(scope, :user_id)},
      user_id,
      roles,
      opts
    )
  end

  defp my_box(user_id, slug) when is_binary(slug) do
    user_id
    |> Organizations.list_memberships()
    |> Organizations.current_memberships()
    |> Enum.find(&(&1.organization.slug == slug))
    |> case do
      nil -> {:error, :not_found}
      entry -> {:ok, entry}
    end
  end

  defp my_box(_user_id, _slug), do: {:error, :not_found}

  defp refreshed(user_id, slug) do
    case my_box(user_id, slug) do
      {:ok, entry} ->
        scope = %{user_id: user_id}

        open =
          Store.with_scope(scope, fn ->
            Store.open_by_organization(user_id, [entry.organization.id])
          end)

        present_mine(entry, user_id, Map.get(open, entry.organization.id))

      _gone ->
        nil
    end
  end

  defp offered(scope, to) do
    if BoxRelation.needs_online?(to) and not Finance.offers_online_programming?(scope),
      do: {:error, :box_relation_not_offered},
      else: :ok
  end

  defp package_relation(scope, user_id),
    do: scope |> Finance.active_relation_grants(user_id) |> BoxRelation.of_packages()

  # «Ξεκίνα μετά τις κρατήσεις σου»: the day after the last booked class,
  # only when the change drops the classes and there is a booked class.
  defp starts_on(scope, user_id, from, to, true) do
    if BoxRelation.drops_classes?(from, to),
      do: day_after_last_booking(scope, user_id),
      else: nil
  end

  defp starts_on(_scope, _user_id, _from, _to, _after_bookings), do: nil

  defp day_after_last_booking(scope, user_id) do
    scope
    |> Scheduling.member_booking_times(user_id, DateTime.utc_now())
    |> Enum.max(DateTime, fn -> nil end)
    |> case do
      nil -> nil
      last -> scope.organization_id |> Organizations.local_date(last) |> Date.add(1)
    end
  end

  defp scope_of(context),
    do: %{organization_id: context.organization_id, user_id: context.user_id}

  defp present_mine(entry, user_id, request) do
    scope = %{organization_id: entry.organization.id, user_id: user_id}
    relation = BoxRelation.of_roles(entry.membership.roles)
    settings = entry.settings || %{}

    %{
      organization: %{
        id: entry.organization.id,
        slug: entry.organization.slug,
        name: brand_name(settings) || entry.organization.name,
        provider_kind: entry.organization.provider_kind || "gym"
      },
      relation: relation && to_string(relation),
      offers_online: Finance.offers_online_programming?(scope),
      staff: MembershipPolicy.staff?(entry.membership.roles),
      after_bookings_on:
        if(BoxRelation.books_classes?(relation), do: day_after_last_booking(scope, user_id)),
      request: request && present_request(request)
    }
  end

  defp brand_name(settings) do
    case Map.get(settings, :brand_name) do
      name when is_binary(name) -> if String.trim(name) == "", do: nil, else: String.trim(name)
      _none -> nil
    end
  end

  defp present_request(request) do
    %{
      id: request.id,
      status: request.status,
      from_relation: request.from_relation,
      to_relation: request.to_relation,
      starts_on: request.starts_on,
      requested_at: request.inserted_at
    }
  end

  defp present_staff(request, person) do
    request
    |> present_request()
    |> Map.merge(%{
      decided_at: request.decided_at,
      person:
        person &&
          %{
            id: person.id,
            nickname: person.nickname,
            handle: Map.get(person, :handle),
            avatar_url: Map.get(person, :avatar_url)
          }
    })
  end

  defp notify_staff(scope, request, user) do
    box = Organizations.brand_summary(scope.organization_id) || %{}

    Notifications.dispatch_event(:box_relation_requested, %{
      organization_id: scope.organization_id,
      box_relation_request_id: request.id,
      person_id: user.id,
      person_nickname: Map.get(user, :nickname),
      to_relation: request.to_relation,
      box_name: Map.get(box, :name)
    })
  end

  defp notify_decision(organization_id, %{status: "declined"} = request) do
    box = Organizations.brand_summary(organization_id) || %{}

    Notifications.dispatch_event(:box_relation_request_declined, %{
      organization_id: organization_id,
      user_id: request.user_id,
      box_relation_request_id: request.id,
      to_relation: request.to_relation,
      box_name: Map.get(box, :name),
      box_slug: Map.get(box, :slug)
    })
  end

  defp notify_decision(organization_id, %{status: "applied"} = request) do
    {:ok, to} = BoxRelation.parse(request.to_relation)
    notify_changed(%{organization_id: organization_id}, request.user_id, to, :accepted, [])
  end

  # Scheduled: told when it applies.
  defp notify_decision(_organization_id, _request), do: :ok

  defp notify_changed(%{organization_id: organization_id}, user_id, relation, reason, packages) do
    box = Organizations.brand_summary(organization_id) || %{}

    Notifications.dispatch_event(:box_relation_changed, %{
      organization_id: organization_id,
      user_id: user_id,
      relation: to_string(relation),
      reason: to_string(reason),
      package_names: packages,
      box_name: Map.get(box, :name),
      box_slug: Map.get(box, :slug),
      provider_kind: Organizations.get_provider_kind(%{organization_id: organization_id})
    })
  end
end
