defmodule Palee.Application.Undo.Scheduling.ClassWorkouts do
  @moduledoc """
  ADR-860: undo of a class's WODs: the list set («+ WOD», reorder,
  remove), a WOD linked to a class without one, «Επαναφορά στο WOD ημέρας»
  (these three bring back the class's values, `ClassEdits` «class.fields»),
  the coach's «Τώρα», and the WOD a coach set for someone booked.

  People who had chosen a WOD the list dropped stay on «Θα αποφασίσω στο
  box» after the undo; their choice is not part of the class.
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.ClassWorkouts.{ChooseClassWorkout, SetClassLiveWorkout}
  alias Palee.Application.Undo.Scheduling.ClassEdits
  alias Palee.{Scheduling, Undo}

  def reversible_keys do
    %{
      "class.workouts_set" => ~w(class.fields),
      "class.workout_link" => ~w(class.fields),
      "class.day_workout_follow" => ~w(class.fields),
      "class.live_workout" => ~w(class.live_workout),
      "class.booking_workout" => ~w(class.booking_workout)
    }
  end

  @doc "A class whose WODs changed: `before` and `after_change` are the class."
  def offer_change(%{id: id} = before, %{id: id} = after_change) do
    if ClassEdits.snapshot(before) != ClassEdits.snapshot(after_change) do
      Undo.offer(%{
        undo: {"class.fields", %{slots: [ClassEdits.restore_item(before, after_change)]}},
        redo: {"class.fields", %{slots: [ClassEdits.restore_item(after_change, before)]}},
        label: after_change.name
      })
    end

    :ok
  end

  def offer_change(_before, _after_change), do: :ok

  @doc "The coach's «Τώρα» moved from `before` to `after_change`."
  def offer_live(before, after_change) do
    from = Map.get(before, :live_workout_id)
    to = Map.get(after_change, :live_workout_id)

    if from != to do
      Undo.offer(%{
        undo: {"class.live_workout", %{id: before.id, workout_id: from, expect: to}},
        redo: {"class.live_workout", %{id: before.id, workout_id: to, expect: from}},
        label: after_change.name
      })
    end

    :ok
  end

  @doc "A coach set the WOD of someone booked (`booking` as it was)."
  def offer_choice(slot, booking, chosen) do
    from = Map.get(booking, :chosen_workout_id)
    to = Map.get(chosen, :chosen_workout_id)

    if from != to do
      args = %{slot_id: slot.id, booking_id: booking.id}

      Undo.offer(%{
        undo: {"class.booking_workout", Map.merge(args, %{workout_id: from, expect: to})},
        redo: {"class.booking_workout", Map.merge(args, %{workout_id: to, expect: from})},
        label: Palee.Application.UndoOperations.person_label(booking.user_id) || slot.name
      })
    end

    :ok
  end

  def run("class.live_workout", %{"id" => id} = args, context) do
    with %{} = slot <- Scheduling.get_slot(context, id) || {:error, :conflict},
         :ok <- expect(slot.live_workout_id == args["expect"]),
         {:ok, _slot} <- SetClassLiveWorkout.call(context, id, args["workout_id"]),
         do: {:ok, %{}}
  end

  def run(
        "class.booking_workout",
        %{"slot_id" => slot_id, "booking_id" => booking_id} = args,
        context
      ) do
    with %{} = slot <- Scheduling.get_slot(context, slot_id) || {:error, :conflict},
         %{} = booking <- Enum.find(slot.bookings, &(&1.id == booking_id)) || {:error, :conflict},
         :ok <- expect(booking.chosen_workout_id == args["expect"]),
         {:ok, _booking} <-
           ChooseClassWorkout.call(context, %{id: context.user_id}, slot_id, args["workout_id"],
             booking_id: booking_id
           ),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}
end
