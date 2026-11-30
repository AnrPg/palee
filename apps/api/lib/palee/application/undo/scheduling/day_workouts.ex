defmodule Palee.Application.Undo.Scheduling.DayWorkouts do
  @moduledoc """
  ADR-860: undo of a day WOD set or removed. Each scope of the day (class
  type, branch) gets back the WODs it had, or none, while it still has the
  ones the action left; its classes follow as when staff set it. A set that
  also replaced the WODs of single classes («replace_own») is not offered:
  those classes' own WODs are gone.
  """

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.DayWorkouts
  alias Palee.Scheduling.DayWorkoutStore
  alias Palee.Undo

  def reversible_keys do
    %{
      "day_workout.set" => ~w(day_workout.rules),
      "day_workout.delete" => ~w(day_workout.rules)
    }
  end

  @doc "Before a set: the rules of the scopes it will write."
  def scope_rules(context, date, type_ids, location_id) do
    rules = DayWorkoutStore.list_rules(context, date, date)

    Map.new(type_ids, fn type_id ->
      {type_id,
       Enum.find(rules, &(&1.class_type_id == type_id and &1.location_id == location_id))}
    end)
  end

  def offer_set(%{replace_own: true}, _before, _rules), do: :ok

  def offer_set(request, before, rules) do
    items =
      Enum.map(request.class_type_ids, fn type_id ->
        written = Enum.find(rules, &(&1.class_type_id == type_id))
        {type_id, workouts(before[type_id]), workouts(written)}
      end)

    offer(request.date, request.location_id, items, label(rules))
  end

  def offer_clear(rule),
    do:
      offer(
        rule.local_date,
        rule.location_id,
        [{rule.class_type_id, workouts(rule), nil}],
        label([rule])
      )

  defp offer(date, location_id, items, label) do
    args = fn swap ->
      %{
        date: Date.to_iso8601(date),
        location_id: location_id,
        items:
          Enum.map(items, fn {type_id, old, new} ->
            {to, expected} = if swap, do: {new, old}, else: {old, new}
            %{class_type_id: type_id, to: to, expect: expected}
          end)
      }
    end

    Undo.offer(%{
      undo: {"day_workout.rules", args.(false)},
      redo: {"day_workout.rules", args.(true)},
      label: label
    })
  end

  def run("day_workout.rules", %{"date" => iso, "items" => items} = args, context) do
    with {:ok, date} <- Date.from_iso8601(iso),
         location_id = args["location_id"],
         types = Enum.map(items, & &1["class_type_id"]),
         current = scope_rules(context, date, types, location_id),
         :ok <-
           expect(
             Enum.all?(
               items,
               &(stringify(workouts(current[&1["class_type_id"]])) == &1["expect"])
             )
           ),
         :ok <- apply_items(context, date, location_id, items, current) do
      after_write = scope_rules(context, date, types, location_id)

      {:ok,
       %{
         "items" =>
           Enum.map(items, fn item ->
             %{
               "class_type_id" => item["class_type_id"],
               "to" => item["expect"],
               "expect" => stringify(workouts(after_write[item["class_type_id"]]))
             }
           end)
       }}
    end
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp apply_items(context, date, location_id, items, current) do
    Enum.reduce_while(items, :ok, fn item, :ok ->
      case write(context, date, location_id, item, current[item["class_type_id"]]) do
        {:ok, _result} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp write(_context, _date, _location_id, %{"to" => nil}, nil), do: {:ok, :none}

  defp write(context, _date, _location_id, %{"to" => nil}, rule),
    do: DayWorkouts.clear(context, rule.id)

  defp write(context, date, location_id, %{"to" => to} = item, _rule) do
    DayWorkouts.set(context, %{
      "date" => date,
      "class_type_ids" => List.wrap(item["class_type_id"]),
      "location_id" => location_id,
      "master_workout_id" => to["master_workout_id"],
      "additional_workout_ids" => to["additional_workout_ids"] || []
    })
  end

  defp workouts(nil), do: nil

  defp workouts(rule),
    do: %{
      master_workout_id: rule.master_workout_id,
      additional_workout_ids: Map.get(rule, :additional_workout_ids) || []
    }

  defp stringify(nil), do: nil
  defp stringify(map), do: Map.new(map, fn {key, value} -> {to_string(key), value} end)

  defp label(rules), do: rules |> List.first() |> then(&(&1 && Date.to_iso8601(&1.local_date)))
end
