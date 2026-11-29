defmodule Palee.Infrastructure.Scheduling.EctoDayWorkoutStore do
  @moduledoc """
  Postgres storage of day WODs (ADR-230). ADR-847: a rule's WODs after its
  first live in `day_workout_workouts`, and a class that inherits the rule
  takes the whole list (its `scheduled_class_workouts`, ADR-746).
  """

  @behaviour Palee.Scheduling.Ports.DayWorkoutStore

  import Ecto.Query

  alias Palee.Repo

  alias Palee.Scheduling.{
    Booking,
    ClassType,
    DayWorkout,
    DayWorkoutWorkout,
    ScheduledClass,
    ScheduledClassWorkout
  }

  alias Palee.Scheduling.Domain.ClassWorkouts

  @active_booking_statuses [:pending, :approved, :waitlisted]

  @impl true
  def transaction(_context, fun) do
    if Repo.in_transaction?() do
      fun.()
    else
      Repo.transaction(fn ->
        case fun.() do
          {:ok, value} -> value
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  @impl true
  def list_rules(%{organization_id: organization_id}, %Date{} = from, %Date{} = to) do
    DayWorkout
    |> where([rule], rule.organization_id == ^organization_id)
    |> where([rule], rule.local_date >= ^from and rule.local_date <= ^to)
    |> order_by([rule], asc: rule.local_date, asc: rule.inserted_at)
    |> Repo.all()
    |> with_additional()
  end

  @impl true
  def get_rule(%{organization_id: organization_id}, id) do
    case Repo.get_by(DayWorkout, id: id, organization_id: organization_id) do
      nil -> nil
      rule -> rule |> List.wrap() |> with_additional() |> hd()
    end
  end

  # One rule per day and scope: setting a scope again replaces its WODs.
  @impl true
  def put_rule(%{organization_id: organization_id}, attrs) do
    additional = Map.get(attrs, :additional_workout_ids) || []

    attrs =
      attrs
      |> Map.delete(:additional_workout_ids)
      |> Map.put(:organization_id, organization_id)

    existing =
      DayWorkout
      |> where([rule], rule.organization_id == ^organization_id)
      |> where([rule], rule.local_date == ^attrs.local_date)
      |> scope_where(:class_type_id, attrs[:class_type_id])
      |> scope_where(:location_id, attrs[:location_id])
      |> Repo.one()

    transaction(nil, fn ->
      with {:ok, rule} <-
             (existing || %DayWorkout{}) |> DayWorkout.changeset(attrs) |> Repo.insert_or_update(),
           :ok <- replace_rule_workouts(rule, additional) do
        {:ok, normalize(rule, additional)}
      end
    end)
  end

  defp replace_rule_workouts(rule, additional) do
    DayWorkoutWorkout
    |> where([row], row.day_workout_id == ^rule.id)
    |> Repo.delete_all()

    additional
    |> Enum.with_index(1)
    |> Enum.reduce_while(:ok, fn {workout_id, position}, :ok ->
      %{
        organization_id: rule.organization_id,
        day_workout_id: rule.id,
        master_workout_id: workout_id,
        position: position
      }
      |> DayWorkoutWorkout.changeset()
      |> Repo.insert()
      |> case do
        {:ok, _row} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  # The rules with their WODs after the first, in order (one query).
  defp with_additional(rules) do
    ids = Enum.map(rules, & &1.id)

    by_rule =
      DayWorkoutWorkout
      |> where([row], row.day_workout_id in ^ids)
      |> order_by([row], asc: row.day_workout_id, asc: row.position)
      |> select([row], {row.day_workout_id, row.master_workout_id})
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    Enum.map(rules, &normalize(&1, Map.get(by_rule, &1.id, [])))
  end

  defp scope_where(query, field, nil), do: where(query, [rule], is_nil(field(rule, ^field)))
  defp scope_where(query, field, value), do: where(query, [rule], field(rule, ^field) == ^value)

  @impl true
  def delete_rule(%{organization_id: organization_id}, id) do
    case Repo.get_by(DayWorkout, id: id, organization_id: organization_id) do
      nil ->
        {:error, :not_found}

      rule ->
        case Repo.delete(rule) do
          {:ok, deleted} -> {:ok, normalize(deleted, [])}
          error -> error
        end
    end
  end

  @impl true
  def list_classes(%{organization_id: organization_id}, %DateTime{} = from, %DateTime{} = to) do
    booked =
      from(booking in Booking,
        where:
          booking.scheduled_class_id == parent_as(:slot).id and
            booking.status in ^@active_booking_statuses,
        select: 1
      )

    ScheduledClass
    |> from(as: :slot)
    |> join(:left, [slot], type in ClassType, on: type.id == slot.class_type_id)
    |> where([slot], slot.organization_id == ^organization_id)
    |> where([slot], slot.scheduled_at >= ^from and slot.scheduled_at < ^to)
    |> order_by([slot], asc: slot.scheduled_at, asc: slot.name)
    |> select([slot, type], %{
      id: slot.id,
      name: slot.name,
      scheduled_at: slot.scheduled_at,
      class_type_id: slot.class_type_id,
      class_type_name: type.name,
      class_kind: type.kind,
      location_id: slot.location_id,
      class_series_id: slot.class_series_id,
      master_workout_id: slot.master_workout_id,
      day_workout_id: slot.day_workout_id,
      cancelled_at: slot.cancelled_at,
      booked: exists(booked)
    })
    |> Repo.all()
    |> with_class_additional()
  end

  # ADR-847: each class's WODs after its first (ADR-746), in order.
  defp with_class_additional(classes) do
    ids = Enum.map(classes, & &1.id)

    by_class =
      ScheduledClassWorkout
      |> where([row], row.scheduled_class_id in ^ids)
      |> order_by([row], asc: row.scheduled_class_id, asc: row.position)
      |> select([row], {row.scheduled_class_id, row.master_workout_id})
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    Enum.map(classes, &Map.put(&1, :additional_workout_ids, Map.get(by_class, &1.id, [])))
  end

  @impl true
  def apply_changes(%{organization_id: organization_id}, changes) do
    changes
    |> Enum.reduce_while({:ok, []}, fn {class_id, change}, {:ok, acc} ->
      case update_class(organization_id, class_id, change) do
        {1, _} -> {:cont, {:ok, [class_id | acc]}}
        {0, _} -> {:cont, {:ok, acc}}
      end
    end)
    |> case do
      {:ok, ids} -> {:ok, Enum.reverse(ids)}
      error -> error
    end
  end

  defp update_class(organization_id, class_id, change) do
    result =
      ScheduledClass
      |> where([slot], slot.organization_id == ^organization_id and slot.id == ^class_id)
      |> Repo.update_all(set: fields(change) ++ [updated_at: NaiveDateTime.utc_now(:second)])

    if match?({1, _}, result), do: replace_class_workouts(organization_id, class_id, change)
    result
  end

  defp fields({:inherit, rule}),
    do: [master_workout_id: rule.master_workout_id, day_workout_id: rule.id]

  defp fields(:clear), do: [master_workout_id: nil, day_workout_id: nil, live_workout_id: nil]
  defp fields(:detach), do: [day_workout_id: nil]

  # ADR-847: an inheriting class takes the rule's whole list; «Τώρα» and the
  # choices that named a WOD it no longer has go back to the first WOD and
  # to «Θα αποφασίσω στο box» (ADR-746). A cleared class keeps none.
  defp replace_class_workouts(_organization_id, _class_id, :detach), do: :ok

  defp replace_class_workouts(organization_id, class_id, change) do
    additional =
      case change do
        {:inherit, rule} -> Map.get(rule, :additional_workout_ids) || []
        :clear -> []
      end

    ScheduledClassWorkout
    |> where([row], row.scheduled_class_id == ^class_id)
    |> Repo.delete_all()

    additional
    |> Enum.with_index(1)
    |> Enum.each(fn {workout_id, position} ->
      %{
        organization_id: organization_id,
        scheduled_class_id: class_id,
        master_workout_id: workout_id,
        position: position
      }
      |> ScheduledClassWorkout.changeset()
      |> Repo.insert!()
    end)

    ids =
      case change do
        {:inherit, rule} -> ClassWorkouts.ids(rule)
        :clear -> []
      end

    ScheduledClass
    |> where([slot], slot.id == ^class_id and not is_nil(slot.live_workout_id))
    |> where([slot], slot.live_workout_id not in ^ids)
    |> Repo.update_all(set: [live_workout_id: nil])

    Booking
    |> where([booking], booking.scheduled_class_id == ^class_id)
    |> where([booking], not is_nil(booking.chosen_workout_id))
    |> where([booking], booking.chosen_workout_id not in ^ids)
    |> Repo.update_all(
      set: [chosen_workout_id: nil, workout_chosen_by_id: nil, workout_chosen_at: nil]
    )

    :ok
  end

  defp normalize(%DayWorkout{} = rule, additional) do
    %{
      id: rule.id,
      organization_id: rule.organization_id,
      local_date: rule.local_date,
      class_type_id: rule.class_type_id,
      location_id: rule.location_id,
      master_workout_id: rule.master_workout_id,
      # ADR-847: the day's WODs after the first, in order.
      additional_workout_ids: additional,
      set_by_id: rule.set_by_id,
      inserted_at: rule.inserted_at,
      updated_at: rule.updated_at
    }
  end
end
