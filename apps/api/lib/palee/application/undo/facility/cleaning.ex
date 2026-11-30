defmodule Palee.Application.Undo.Facility.Cleaning do
  @moduledoc """
  ADR-860: undo in the cleaning log's settings (`CleaningLog`): areas added
  (they go to the archive), edited, archived and brought back, and a
  space's cleaning schedule set or removed.

  A cleaning started or finished is a record of the janitor's work (and a
  finish with points left alerts the front desk), so it is not undone here.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.{CleaningLog, SpaceDirectory}
  alias Palee.Application.Undo.{InUse, Values}

  @impl true
  def reversible_keys do
    %{
      "cleaning.area_create" => ~w(cleaning.area_archive cleaning.area_restore),
      "cleaning.area_archive" => ~w(cleaning.area_restore cleaning.area_archive),
      "cleaning.area_update" => ~w(cleaning.area_update),
      "cleaning.schedule_set" => ~w(cleaning.schedule),
      "cleaning.schedule_delete" => ~w(cleaning.schedule)
    }
  end

  @impl true
  def run("cleaning.area_archive", %{"id" => id} = args, context) do
    with :ok <- Values.allow(context, :manage_cleaning_areas),
         {:ok, space} <- SpaceDirectory.fetch(context, id),
         :ok <- expect(is_nil(space.archived_at)),
         :ok <- expect(args["created"] != true or not InUse.space?(context, id)),
         {:ok, _area} <- CleaningLog.archive_area(context, id),
         do: {:ok, %{}}
  end

  def run("cleaning.area_restore", %{"id" => id}, context) do
    with :ok <- Values.allow(context, :manage_cleaning_areas),
         {:ok, space} <- SpaceDirectory.fetch(context, id),
         :ok <- expect(not is_nil(space.archived_at)),
         {:ok, _area} <- CleaningLog.restore_area(context, id),
         do: {:ok, %{}}
  end

  def run("cleaning.area_update", %{"id" => id} = args, context) do
    with :ok <- Values.allow(context, :manage_cleaning_areas),
         {:ok, space} <- SpaceDirectory.fetch(context, id),
         :ok <- expect(Values.still?(space, args["expect"])),
         params = Values.params(args["values"], CleaningLog.area_fields()),
         {:ok, _area} <- CleaningLog.update_area(context, id, params),
         do: {:ok, %{}}
  end

  def run("cleaning.schedule", %{"space_id" => space_id} = args, context) do
    with :ok <- Values.allow(context, :manage_cleaning_schedule),
         :ok <- expect(CleaningLog.schedule(context, space_id) == args["expect"]) do
      case args["schedule"] do
        nil ->
          with :ok <- CleaningLog.delete_schedule(context, space_id), do: {:ok, %{}}

        schedule ->
          with {:ok, _schedule} <- CleaningLog.put_schedule(context, space_id, schedule),
               do: {:ok, %{}}
      end
    end
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}
end
