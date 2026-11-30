defmodule Palee.Application.Undo.InUse do
  @moduledoc """
  ADR-860: an addition is undone by archiving it, which is faithful only
  while nothing came to rely on it. These answer whether something was
  attached since: classes, machines, photos, cleanings and screens in a
  space; places and a log in a machine; movements and reports of a
  consumable; spaces, doors, screens, machines, check-ins and classes at a
  branch. The undo is then a conflict.
  """

  alias Palee.Application.{CleaningLog, SpaceDirectory}
  alias Palee.{Access, BoxScreens, Facility, Housekeeping, Inventory, Scheduling, Spaces}

  @ahead_seconds 400 * 86_400

  def space?(context, id) do
    case SpaceDirectory.show(context, id) do
      {:ok, space} ->
        Enum.any?([space.classes, space.equipment, space.photos, space.points], &(&1 != [])) or
          CleaningLog.schedule(context, id) != nil or
          Housekeeping.list_entries(context, %{area_id: id, limit: 1}) != [] or
          Enum.any?(BoxScreens.list(context), &(&1.space_id == id))

      {:error, _reason} ->
        false
    end
  end

  def machine?(context, id),
    do:
      Inventory.list_placements(context, %{machine_ids: [id]}) != [] or
        Inventory.list_machine_events(context, id) != []

  def supply?(context, id),
    do:
      Inventory.list_movements(context, id) != [] or
        Inventory.list_supply_reports(context, id) != []

  def branch?(context, id) do
    Spaces.list_spaces(context, %{location_id: id, include_archived: true}) != [] or
      Access.list_doors(context, %{location_id: id}) != [] or
      Enum.any?(BoxScreens.list(context), &(&1.location_id == id)) or
      Enum.any?(Inventory.list_machines(context), &(Map.get(&1, :location_id) == id)) or
      Facility.list_check_ins(context, %{location_id: id, limit: 1}) != [] or
      classes_at?(context, id)
  end

  defp classes_at?(context, location_id) do
    now = DateTime.utc_now()

    context
    |> Scheduling.get_calendar_week(%{
      start_at: DateTime.add(now, -86_400, :second),
      end_at: DateTime.add(now, @ahead_seconds, :second),
      include_drafts: true
    })
    |> Enum.any?(&(Map.get(&1, :location_id) == location_id))
  end
end
