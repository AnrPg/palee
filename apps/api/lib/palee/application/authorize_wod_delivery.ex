defmodule Palee.Application.AuthorizeWodDelivery do
  @moduledoc """
  ADR-998 (ANR, 2026-12-03): one rule for giving a person a WOD, whatever the
  path (a new assignment, adding people to one, the library's «Ανάθεση σε
  αθλητές», the profile calendar). "It should work uniformly for all workouts
  if the respective preconditions are satisfied."

  Who may get it, from the person's tenant roles (ADR-997: any role held):

    * a class variant (`source_slot_id`) is the class's (ADR-785): no grant;
    * an athlete only: online programming or personal training (ADR-225);
    * a member only: a class booked that day, else one class visit, else
      online programming or personal training (ADR-805, `AuthorizeMemberDayWod`);
    * a member who is also an athlete: online programming first, else the
      member's rule; a refusal then names the programming one.

  What a delivery takes is charged the same way everywhere (`charges/5`):
  an online-programming touchpoint (ADR-040) or one class visit (ADR-805),
  reserved before the write (`reserve/2`), consumed after it (`finalize/4`),
  given back if the write fails (`release/3`) and when the person is taken
  off or the assignment deleted (`AuthorizeMemberDayWod.return_visits/3`).
  """

  alias Palee.Application.{AuthorizeMemberDayWod, AuthorizeProgramming, TenantAssigneeRoles}
  alias Palee.{Finance, Organizations}
  alias Palee.Finance.Domain.ProgrammingGrant
  alias Palee.Workouts.Domain.AssignmentAudiencePolicy

  @type grants :: %{optional(String.t()) => atom()}

  @doc """
  Checks `person_ids` for a WOD on `date` (class variant when `source_slot_id`
  is given), before anything is written: `{:ok, grants}` or the first refusal.
  """
  def authorize(context, person_ids, date, source_slot_id \\ nil) do
    with {:ok, roles} <- TenantAssigneeRoles.call(context, person_ids),
         {:ok, classified} <- AssignmentAudiencePolicy.classify(person_ids, roles, source_slot_id) do
      grants(context, classified, source_slot_id, date)
    end
  end

  @doc "Grants for already classified people (`AssignmentAudiencePolicy.classify/3`)."
  def grants(_context, _classified, slot_id, _date) when is_binary(slot_id), do: {:ok, %{}}

  def grants(context, %{athletes: athletes, members: members} = classified, nil, date) do
    dual = Map.get(classified, :dual, [])
    date = AuthorizeMemberDayWod.to_date(context, date)

    with {:ok, athlete_grants} <- AuthorizeProgramming.grants(context, athletes -- dual),
         {:ok, dual_grants} <- dual_grants(context, dual, date),
         {:ok, member_grants} <- AuthorizeMemberDayWod.grants(context, members, date) do
      {:ok, athlete_grants |> Map.merge(dual_grants) |> Map.merge(member_grants)}
    end
  end

  defp dual_grants(context, dual, date) do
    Enum.reduce_while(dual, {:ok, %{}}, fn id, {:ok, acc} ->
      case AuthorizeProgramming.grants(context, [id]) do
        {:ok, grant} ->
          {:cont, {:ok, Map.merge(acc, grant)}}

        refusal ->
          case AuthorizeMemberDayWod.grants(context, [id], date) do
            {:ok, grant} -> {:cont, {:ok, Map.merge(acc, grant)}}
            _member_refusal -> {:halt, refusal}
          end
      end
    end)
  end

  @doc """
  What each person's delivery takes, as `[{person_id, finance_request}]`: one
  class visit on `date` for a `:class_visit` grant, one touchpoint for a
  metered programming grant, nothing otherwise.
  """
  def charges(context, person_ids, grants, date, delivery_id) do
    date = AuthorizeMemberDayWod.to_date(context, date)

    Enum.flat_map(person_ids, fn person_id ->
      grant = grants[person_id]

      cond do
        grant == :class_visit ->
          [{person_id, AuthorizeMemberDayWod.reservation_request(date, delivery_id, person_id)}]

        ProgrammingGrant.meters_touchpoints?(grant) ->
          [{person_id, touchpoint_request(context, delivery_id, person_id)}]

        true ->
          []
      end
    end)
  end

  @doc "Reserves every charge, or none: the first refusal releases the rest."
  def reserve(context, charges) do
    Enum.reduce_while(charges, {:ok, []}, fn {person_id, request}, {:ok, reservations} ->
      case Finance.reserve_entitlement(context, person_id, request) do
        {:ok, reservation} ->
          {:cont, {:ok, [{person_id, reservation} | reservations]}}

        error ->
          release(context, reservations, "Assignment entitlement reservation failed")
          {:halt, error}
      end
    end)
  end

  @doc "Consumes the reservations once the assignment is written."
  def finalize(context, reservations, assignment_id, delivery_id) do
    Enum.reduce_while(reservations, :ok, fn
      {_person_id, %{id: nil}}, :ok ->
        {:cont, :ok}

      {person_id, %{id: reservation_id}}, :ok ->
        case Finance.finalize_entitlement(context, reservation_id, %{
               source_id: assignment_id,
               reason: "Programming delivered",
               idempotency_key: "programming-delivery-finalized:#{delivery_id}:#{person_id}",
               metadata: %{"assignment_id" => assignment_id}
             }) do
          {:ok, _entry} -> {:cont, :ok}
          {:error, reason} -> {:halt, {:error, reason}}
        end
    end)
  end

  @doc "Gives the reservations back (the write failed)."
  def release(context, reservations, reason) do
    Enum.each(reservations, fn
      {_person_id, %{id: nil}} ->
        :ok

      {_person_id, %{id: reservation_id}} ->
        Finance.release_entitlement(context, reservation_id, %{
          reason: reason,
          idempotency_key: "programming-delivery-release:#{reservation_id}"
        })
    end)

    :ok
  end

  defp touchpoint_request(context, delivery_id, person_id) do
    %{
      channel: :personal_programming,
      capability: :receive_coaching_touchpoints,
      allowance: :coaching_touchpoints,
      quantity: 1,
      occurred_on: Organizations.local_today(context.organization_id),
      source_context: "workouts",
      source_id: delivery_id,
      idempotency_key: "programming-delivery:#{delivery_id}:#{person_id}",
      metadata: %{"kind" => "programming_delivery"}
    }
  end
end
