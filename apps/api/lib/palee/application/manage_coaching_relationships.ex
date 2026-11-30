defmodule Palee.Application.ManageCoachingRelationships do
  @moduledoc """
  Starts and ends coaching relationships (ADR-100). Owners and admins assign
  any coach to any client; a coach may take an athlete as their own client,
  which notifies the gym's owners and admins; a coach's invitation makes the
  redeemed client theirs. Ending one takes the client out of that coach's
  PT squads (ADR-168); ending the client's last one in the box also removes
  the box's «Τι να δείχνει» choice for their fitness card (ADR-395).
  """

  alias Palee.Application.PtSquads
  alias Palee.{Coaching, Identity, Notifications, Organizations, Pantheon}
  alias Palee.Coaching.Domain.CoachingRelationshipPolicy
  alias Palee.Pantheon.FitnessSettingsStore

  def assign(context, coach_user_id, client_user_id) do
    with :ok <- Organizations.authorize_capability(context, :assign_coaches) do
      start(context, :assigned, coach_user_id, client_user_id)
    end
  end

  @doc "`notify: false` (an undo's redo, ADR-860): the managers were told already."
  def self_assign(context, client_user_id, opts \\ []) do
    with :ok <- Organizations.authorize_capability(context, :self_assign_athletes),
         {:ok, relationship} <- start(context, :self_assigned, context.user_id, client_user_id) do
      if Keyword.get(opts, :notify, true), do: notify_managers(context, client_user_id)
      {:ok, relationship}
    end
  end

  @doc "Called after an invitation is redeemed; a no-op unless a coach invited."
  def start_invited(_organization_id, %{coach_user_id: nil}, _client_user_id), do: :ok

  def start_invited(organization_id, %{coach_user_id: coach_user_id}, client_user_id)
      when is_binary(coach_user_id) do
    context = %{organization_id: organization_id, user_id: coach_user_id}

    case start(context, :invited, coach_user_id, client_user_id) do
      {:ok, _relationship} -> :ok
      _not_started -> :ok
    end
  end

  def start_invited(_organization_id, _invitation, _client_user_id), do: :ok

  def finish(context, relationship_id) do
    relationship =
      context
      |> Coaching.list_relationships(%{})
      |> Enum.find(&(&1.id == relationship_id))

    cond do
      is_nil(relationship) ->
        {:error, :not_found}

      Organizations.can?(context, :assign_coaches) or
          relationship.coach_user_id == context.user_id ->
        with {:ok, ended} <- Coaching.end_relationship(context, relationship_id, context.user_id) do
          # ADR-168: squad membership follows coaching.
          :ok =
            PtSquads.coaching_ended(
              context,
              relationship.coach_user_id,
              relationship.client_user_id
            )

          :ok = clear_fitness_display(context, relationship.client_user_id)

          {:ok, ended}
        end

      true ->
        {:error, :forbidden}
    end
  end

  @doc """
  Relationships with both people's nicknames: a coach with scope `:own` sees
  their own; owners, admins and head coaches see all, or one coach's.
  """
  def list(context, filters \\ %{}) do
    filters =
      if Organizations.capability_scope(context, :manage_coaching) == :all,
        do: filters,
        else: Map.put(filters, :coach_user_id, context.user_id)

    relationships = Coaching.list_relationships(context, filters)

    people =
      relationships
      |> Enum.flat_map(&[&1.coach_user_id, &1.client_user_id])
      |> Enum.uniq()
      |> Identity.list_by_ids()
      |> Map.new(&{&1.id, &1})

    # Names and photos of both sides (photos «παντού», ANR 2026-11-28).
    Enum.map(relationships, fn relationship ->
      coach = Map.get(people, relationship.coach_user_id)
      client = Map.get(people, relationship.client_user_id)

      Map.merge(relationship, %{
        coach_nickname: coach && coach.nickname,
        coach_avatar_url: coach && Map.get(coach, :avatar_url),
        client_nickname: client && client.nickname,
        client_avatar_url: client && Map.get(client, :avatar_url)
      })
    end)
  end

  defp start(context, origin, coach_user_id, client_user_id) do
    coach_roles = Organizations.member_roles(context.organization_id, coach_user_id)
    client_roles = Organizations.member_roles(context.organization_id, client_user_id)

    with :ok <- CoachingRelationshipPolicy.can_start?(origin, coach_roles, client_roles) do
      Coaching.start_relationship(context, %{
        coach_user_id: coach_user_id,
        client_user_id: client_user_id,
        origin: CoachingRelationshipPolicy.origin(origin),
        started_by_id: context.user_id
      })
    end
  end

  defp notify_managers(context, client_user_id) do
    people = Identity.list_by_ids([context.user_id, client_user_id]) |> Map.new(&{&1.id, &1})

    context.organization_id
    |> Organizations.list_manager_user_ids()
    |> Enum.reject(&(&1 == context.user_id))
    |> Enum.each(fn manager_id ->
      Notifications.process_event("coach_client_assigned", %{
        user_id: manager_id,
        organization_id: context.organization_id,
        coach_nickname: people[context.user_id] && people[context.user_id].nickname,
        client_nickname: people[client_user_id] && people[client_user_id].nickname,
        client_user_id: client_user_id
      })
    end)
  end

  # ADR-395: a coach's choice of what the client's fitness card shows lasts
  # only while the box coaches the client; nobody could clear it afterwards.
  defp clear_fitness_display(%{organization_id: organization_id} = context, client_user_id) do
    if Coaching.list_relationships(context, %{client_user_id: client_user_id}) == [] do
      :ok =
        Pantheon.with_tenant_context(context, fn ->
          FitnessSettingsStore.delete_override(organization_id, client_user_id)
        end)
    end

    :ok
  end
end
