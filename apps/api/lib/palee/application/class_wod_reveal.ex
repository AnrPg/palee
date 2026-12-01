defmodule Palee.Application.ClassWodReveal do
  @moduledoc """
  ADR-920: when a box member sees the content of a class's WOD, for every
  surface that hands it out (the schedule, the WOD page, the «Αρχείο WOD»).

  The rule is `Palee.Workouts.Domain.WodReveal`; this module gathers its
  facts: the member's package mode and cutoff for each class's day
  (`BookingTerms.wod_reveal/3`), their booking, the staff's attendance mark
  and whether a class cancel released their place. Staff are never gated.
  """

  alias Palee.{Organizations, Scheduling, Workouts}
  alias Palee.Application.BookingTerms
  alias Palee.Workouts.Domain.WodReveal

  # A WOD reused by many classes: the newest are enough to decide.
  @workout_class_limit 40

  @doc """
  The state of each class for the member (`WodReveal.state/0`), in order.
  Each class carries `:scheduled_at` and may carry `:booking_status`,
  `:attendance` and `:released_by_class_cancel`.
  """
  def states(context, user_id, classes, now \\ DateTime.utc_now())

  def states(_context, _user_id, [], _now), do: []

  def states(context, user_id, classes, now) do
    if staff?(context, user_id) do
      Enum.map(classes, fn _class -> :open end)
    else
      context
      |> facts(user_id, classes)
      |> Enum.map(&WodReveal.class_state(&1, now))
    end
  end

  @doc """
  Each class with its state and whether it belongs in the member's archive
  (`WodReveal.archived?/2`), in order: `{class, state, archived?}`.
  """
  def archive(context, user_id, classes, now \\ DateTime.utc_now())

  def archive(_context, _user_id, [], _now), do: []

  def archive(context, user_id, classes, now) do
    context
    |> facts(user_id, classes)
    |> Enum.zip(classes)
    |> Enum.map(fn {facts, class} ->
      {class, WodReveal.class_state(facts, now), WodReveal.archived?(facts, now)}
    end)
  end

  @doc """
  Whether the member may read a WOD's content: always when no class uses it
  (a library or programme WOD, other rules guard those), when one of its
  classes is open for them, or when it is in their own programme.
  """
  def workout_open?(context, user_id, workout_id, now \\ DateTime.utc_now())

  def workout_open?(_context, nil, _workout_id, _now), do: true

  def workout_open?(context, user_id, workout_id, now) when is_binary(workout_id) do
    with false <- staff?(context, user_id),
         [_ | _] = slots <-
           Scheduling.workout_class_slots(context, workout_id, @workout_class_limit) do
      mine = Map.new(Scheduling.member_wod_classes(context, user_id, workout_id), &{&1.id, &1})
      classes = Enum.map(slots, &Map.get(mine, &1.id, &1))

      Enum.any?(states(context, user_id, classes, now), &WodReveal.open?/1) or
        assigned_to?(context, user_id, workout_id)
    else
      _open -> true
    end
  end

  def workout_open?(_context, _user_id, _workout_id, _now), do: true

  @doc "The JSON shape of a state: `%{state, opens_at}`."
  def payload(:open), do: %{state: "open", opens_at: nil}
  def payload({:locked, opens_at}), do: %{state: "locked", opens_at: opens_at}
  def payload(:revoked), do: %{state: "revoked", opens_at: nil}

  defp facts(context, user_id, classes) do
    context
    |> BookingTerms.wod_reveal(user_id, classes)
    |> Enum.zip(classes)
    |> Enum.map(fn {reveal, class} ->
      Map.merge(reveal, %{
        booking_status: Map.get(class, :booking_status),
        attendance: Map.get(class, :attendance),
        released_by_class_cancel: Map.get(class, :released_by_class_cancel) == true
      })
    end)
  end

  # The member's own programme (not a class version): ADR-551 guards it.
  defp assigned_to?(context, user_id, workout_id) do
    today = Date.utc_today()

    context
    |> Workouts.list_assigned_workouts_for_athlete(
      user_id,
      Date.add(today, -730),
      Date.add(today, 365)
    )
    |> Enum.any?(&(&1.master_workout_id == workout_id and is_nil(&1.source_slot_id)))
  end

  defp staff?(context, user_id),
    do: is_nil(user_id) or Organizations.staff?(context)
end
