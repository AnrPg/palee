defmodule Palee.Application.Undo.Scheduling.ClassEdits do
  @moduledoc """
  ADR-860: undo of a class created, edited or deleted.

    * Created (one class or one per branch): the classes go again while
      nobody booked them; redo creates them again (new ids).
    * Edited (the class alone, or a range of its series): each class gets
      back the values it had, while it still has the values the edit wrote.
      Not offered when the edit reached people: it moved a class people are
      booked in (they got an updated invite), or it confirmed requests or
      admitted the waitlist (auto-confirm, more places). Not offered either
      for an edit of the whole series (the series itself changed).
    * Deleted (a standalone class nobody booked): it comes back with the
      same content as a new class.
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.{
    CreateScheduledSlot,
    DayWorkouts,
    DeleteScheduledSlot,
    SeriesScope,
    UpdateScheduledSlot
  }

  alias Palee.{Scheduling, Undo}
  alias Palee.Scheduling.Domain.{BookingInviteEmail, ClassWorkouts}

  @fields ~w(name duration_minutes scheduled_at capacity auto_approve booking_timeout_minutes
             location_id space_id coach_user_id class_type_id)a

  def reversible_keys do
    %{
      "class.create" => ~w(class.remove class.create),
      "class.update" => ~w(class.fields),
      "class.delete" => ~w(class.recreate class.remove)
    }
  end

  # ── Offering ────────────────────────────────────────────────────────────

  @doc "From `CreateScheduledSlot.call_at_branches/2`: the classes just created."
  def offer_create([first | _] = slots, params) do
    Undo.offer(%{
      undo: {"class.remove", %{ids: Enum.map(slots, & &1.id)}},
      redo: {"class.create", %{params: params}},
      label: first.name
    })
  end

  def offer_create(_slots, _params), do: :ok

  @doc "From `DeleteScheduledSlot`: the class as it was, if it can come back."
  def offer_delete(%{bookings: [], class_series_id: nil} = slot) do
    Undo.offer(%{
      undo: {"class.recreate", %{attrs: content(slot)}},
      redo: {"class.remove", %{ids: [slot.id]}},
      label: slot.name
    })
  end

  def offer_delete(_slot), do: :ok

  @doc """
  From `UpdateScheduledSlot.update_in_scope/3`: `before` are the classes the
  edit reached, as they were.
  """
  def offer_update(context, resolved, before) do
    with false <- SeriesScope.whole_series?(resolved),
         after_edit = Scheduling.list_slots_by_ids(context, Enum.map(before, & &1.id)),
         pairs = pairs(before, after_edit),
         true <- pairs != [] and Enum.all?(pairs, &quiet?/1) do
      [{_before, first} | _] = pairs

      Undo.offer(%{
        undo:
          {"class.fields", %{slots: Enum.map(pairs, fn {old, new} -> restore_item(old, new) end)}},
        redo:
          {"class.fields", %{slots: Enum.map(pairs, fn {old, new} -> restore_item(new, old) end)}},
        label: first.name
      })
    else
      # Nothing to offer for the edit: not even a part of it (its WODs).
      _not_offered -> Undo.clear_offer()
    end

    :ok
  end

  defp pairs(before, after_edit) do
    now = Map.new(after_edit, &{&1.id, &1})

    for slot <- before,
        %{} = edited <- [now[slot.id]],
        snapshot(slot) != snapshot(edited),
        do: {slot, edited}
  end

  # Nobody outside the staff heard of the edit.
  defp quiet?({before, edited}) do
    seats = fn slot -> Map.new(slot.bookings, &{&1.id, &1.status}) end
    booked? = Enum.any?(before.bookings, &(&1.status == :approved))

    seats.(before) == seats.(edited) and
      not (booked? and BookingInviteEmail.moved?(before, edited))
  end

  @doc "What brings the class back to `from`, while it reads as `to`."
  def restore_item(from, to) do
    set =
      if from.day_workout_id && is_nil(to.day_workout_id),
        do: from |> snapshot() |> Map.drop(["workouts"]) |> Map.put("follow_day", true),
        else: snapshot(from)

    %{"id" => from.id, "set" => set, "expect" => snapshot(to)}
  end

  # ── Running ─────────────────────────────────────────────────────────────

  def run("class.remove", %{"ids" => ids}, context) when is_list(ids) do
    slots = Scheduling.list_slots_by_ids(context, ids)

    with :ok <- expect(length(slots) == length(ids) and Enum.all?(slots, &(&1.bookings == []))),
         :ok <-
           Enum.reduce_while(ids, :ok, fn id, :ok ->
             case DeleteScheduledSlot.call(context, id) do
               :ok -> {:cont, :ok}
               error -> {:halt, error}
             end
           end),
         do: {:ok, %{}}
  end

  def run("class.create", %{"params" => params}, context) do
    with {:ok, slots} <- CreateScheduledSlot.call_at_branches(context, atomize(params)),
         do: {:ok, %{"ids" => Enum.map(slots, & &1.id)}}
  end

  def run("class.recreate", %{"attrs" => attrs}, context) do
    with {:ok, slot} <- CreateScheduledSlot.call(context, atomize(attrs)),
         do: {:ok, %{"ids" => [slot.id]}}
  end

  # Every class must still read as the action left it, or none changes.
  def run("class.fields", %{"slots" => items}, context) when is_list(items) do
    current =
      Map.new(Scheduling.list_slots_by_ids(context, Enum.map(items, & &1["id"])), &{&1.id, &1})

    with :ok <- expect(Enum.all?(items, &(snapshot(current[&1["id"]]) == &1["expect"]))),
         {:ok, written} <- write_all(context, items) do
      {:ok, %{"slots" => written}}
    end
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp write_all(context, items) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, acc} ->
      case write(context, item["id"], item["set"]) do
        {:ok, slot} ->
          {:cont,
           {:ok, acc ++ [%{"id" => slot.id, "set" => item["expect"], "expect" => snapshot(slot)}]}}

        error ->
          {:halt, error}
      end
    end)
  end

  defp write(context, id, %{"follow_day" => true} = set) do
    with {:ok, _slot} <-
           UpdateScheduledSlot.call(context, id, atomize(Map.delete(set, "follow_day"))),
         {:ok, slot} <- DayWorkouts.reset_class(context, id),
         do: {:ok, slot}
  end

  defp write(context, id, set) do
    {workouts, fields} = Map.pop(set, "workouts", [])

    params =
      case workouts do
        [first | extras] ->
          Map.merge(fields, %{"master_workout_id" => first, "additional_workout_ids" => extras})

        [] ->
          Map.merge(fields, %{"master_workout_id" => nil, "additional_workout_ids" => []})
      end

    with {:ok, _slot} <- UpdateScheduledSlot.call(context, id, atomize(params)),
         %{} = slot <- Scheduling.get_slot(context, id) || {:error, :not_found},
         do: {:ok, slot}
  end

  # ── Helpers ─────────────────────────────────────────────────────────────

  # The use cases read the screens' params with atom keys (the API casts
  # them); stored arguments come back as JSON with string keys.
  defp atomize(params) do
    Map.new(params, fn {key, value} ->
      {if(is_binary(key), do: String.to_existing_atom(key), else: key), value}
    end)
  end

  @doc "A class's editable values as the undo stores them (JSON)."
  def snapshot(nil), do: nil

  def snapshot(slot) do
    slot
    |> Map.take(@fields)
    |> Map.new(fn
      {key, %DateTime{} = at} -> {Atom.to_string(key), DateTime.to_iso8601(at)}
      {key, value} -> {Atom.to_string(key), value}
    end)
    |> Map.put("workouts", ClassWorkouts.ids(slot))
  end

  # What re-creates a deleted class (its day WOD, if any, comes by itself).
  defp content(slot) do
    {workouts, fields} = Map.pop(snapshot(slot), "workouts")

    case {slot.day_workout_id, workouts} do
      {nil, [first | extras]} ->
        Map.merge(fields, %{"master_workout_id" => first, "additional_workout_ids" => extras})

      _inherited_or_none ->
        fields
    end
  end
end
