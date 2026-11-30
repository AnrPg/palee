defmodule Palee.Application.Undo.Facility.Inventory do
  @moduledoc """
  ADR-860: undo in the inventory (`InventoryItems`, `PlaceMachine`):
  machines and consumables added (they go to the archive), edited, archived
  and brought back, and where a machine stands.

  Log lines, "running low" reports and stock movements are records of what
  happened (they alert the team and feed the reports), so they are not
  undone here.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.{InventoryItems, PlaceMachine}
  alias Palee.Application.Undo.{InUse, Values}
  alias Palee.Inventory

  @impl true
  def reversible_keys do
    %{
      "inventory.machine_create" => ~w(inventory.machine_archive inventory.machine_restore),
      "inventory.machine_archive" => ~w(inventory.machine_restore inventory.machine_archive),
      "inventory.machine_update" => ~w(inventory.machine_update),
      "inventory.machine_place" => ~w(inventory.machine_place),
      "inventory.supply_create" => ~w(inventory.supply_archive inventory.supply_restore),
      "inventory.supply_archive" => ~w(inventory.supply_restore inventory.supply_archive),
      "inventory.supply_update" => ~w(inventory.supply_update)
    }
  end

  @impl true
  def run(name, args, context) do
    with :ok <- Values.allow(context, :manage_inventory), do: do_run(name, args, context)
  end

  # The undo of an addition (`created`) also needs nothing to use it since.
  defp do_run("inventory.machine_archive", %{"id" => id} = args, context) do
    with {:ok, machine} <- InventoryItems.fetch_machine(context, id),
         :ok <- expect(is_nil(machine.archived_at)),
         :ok <- expect(args["created"] != true or not InUse.machine?(context, id)),
         {:ok, _machine} <- InventoryItems.archive_machine(context, id),
         do: {:ok, %{}}
  end

  defp do_run("inventory.machine_restore", %{"id" => id}, context) do
    with {:ok, machine} <- InventoryItems.fetch_machine(context, id),
         :ok <- expect(not is_nil(machine.archived_at)),
         {:ok, _machine} <- InventoryItems.restore_machine(context, id),
         do: {:ok, %{}}
  end

  defp do_run("inventory.machine_update", %{"id" => id} = args, context) do
    with {:ok, machine} <- InventoryItems.fetch_machine(context, id),
         :ok <- expect(Values.still?(machine, args["expect"])),
         params = Values.params(args["values"], InventoryItems.machine_fields()),
         {:ok, _machine} <- InventoryItems.update_machine(context, id, params),
         do: {:ok, %{}}
  end

  defp do_run("inventory.machine_place", %{"id" => id} = args, context) do
    with :ok <- expect(PlaceMachine.current(context, id) == args["expect"]),
         {:ok, _placed} <- PlaceMachine.call(context, id, args["placements"]),
         do: {:ok, %{}}
  end

  defp do_run("inventory.supply_archive", %{"id" => id} = args, context) do
    with %{} = supply <- Inventory.get_supply(context, id) || {:error, :not_found},
         :ok <- expect(is_nil(supply.archived_at)),
         :ok <- expect(args["created"] != true or not InUse.supply?(context, id)),
         {:ok, _supply} <- InventoryItems.archive_supply(context, id),
         do: {:ok, %{}}
  end

  defp do_run("inventory.supply_restore", %{"id" => id}, context) do
    with %{} = supply <- Inventory.get_supply(context, id) || {:error, :not_found},
         :ok <- expect(not is_nil(supply.archived_at)),
         {:ok, _supply} <- InventoryItems.restore_supply(context, id),
         do: {:ok, %{}}
  end

  defp do_run("inventory.supply_update", %{"id" => id} = args, context) do
    with %{} = supply <- Inventory.get_supply(context, id) || {:error, :not_found},
         :ok <- expect(Values.still?(supply, args["expect"])),
         params = Values.params(args["values"], InventoryItems.supply_fields()),
         {:ok, _supply} <- InventoryItems.update_supply(context, id, params),
         do: {:ok, %{}}
  end

  defp do_run(_name, _args, _context), do: {:error, :invalid_undo_arguments}
end
