defmodule Palee.Application.InventoryItems do
  @moduledoc """
  The inventory's machines and consumables added, edited, archived and
  brought back (ADR-104), within the branches the caller works at
  (ADR-186). Each change offers its undo (ADR-860): an added item goes to
  the archive, an edit writes the old values back, an archived item comes
  back.
  """

  alias Palee.Application.Undo.Values
  alias Palee.{Inventory, Organizations}
  alias Palee.Inventory.{Machine, Supply}

  @machine_fields Machine.fields() -- [:status, :archived_at, :organization_id]

  def machine_fields, do: @machine_fields
  def supply_fields, do: Supply.editable()

  # ── Machines ────────────────────────────────────────────────────────────

  def create_machine(context, params) do
    with :ok <- Organizations.authorize_location(context, Map.get(params, :location_id)),
         {:ok, machine} <- Inventory.save_machine(context, nil, params) do
      offer_archive("machine", machine, "archive", "restore", %{"created" => true})
      {:ok, machine}
    end
  end

  def update_machine(context, id, params) do
    with {:ok, before} <- fetch_machine(context, id),
         :ok <- moved_in_scope(context, params),
         {:ok, machine} <- Inventory.save_machine(context, before.id, params) do
      keys = params |> Map.take(@machine_fields) |> Map.keys()

      Values.offer_edit(
        "inventory.machine_update",
        %{"id" => machine.id},
        before,
        machine,
        keys,
        machine.name
      )

      {:ok, machine}
    end
  end

  def archive_machine(context, id) do
    with {:ok, machine} <- fetch_machine(context, id),
         {:ok, archived} <- Inventory.archive_machine(context, machine.id) do
      offer_archive("machine", archived, "restore", "archive")
      {:ok, archived}
    end
  end

  def restore_machine(context, id) do
    with {:ok, machine} <- fetch_machine(context, id),
         do: Inventory.restore_machine(context, machine.id)
  end

  @doc "The machine, when it stands at a branch the caller works at."
  def fetch_machine(context, id) do
    case Inventory.get_machine(context, id) do
      %{} = machine ->
        with :ok <- in_scope(context, Map.get(machine, :location_id)), do: {:ok, machine}

      nil ->
        {:error, :not_found}
    end
  end

  # ── Consumables ─────────────────────────────────────────────────────────

  def create_supply(context, params) do
    with {:ok, supply} <- Inventory.save_supply(context, nil, params) do
      offer_archive("supply", supply, "archive", "restore", %{"created" => true})
      {:ok, supply}
    end
  end

  def update_supply(context, id, params) do
    with %{} = before <- Inventory.get_supply(context, id) || {:error, :not_found},
         {:ok, supply} <- Inventory.save_supply(context, before.id, params) do
      keys = params |> Map.take(Supply.editable()) |> Map.keys()

      Values.offer_edit(
        "inventory.supply_update",
        %{"id" => supply.id},
        before,
        supply,
        keys,
        supply.name
      )

      {:ok, supply}
    end
  end

  def archive_supply(context, id) do
    with {:ok, supply} <- Inventory.archive_supply(context, id) do
      offer_archive("supply", supply, "restore", "archive")
      {:ok, supply}
    end
  end

  def restore_supply(context, id), do: Inventory.restore_supply(context, id)

  # ── Helpers ─────────────────────────────────────────────────────────────

  # ADR-860: archiving and bringing back are each other's undo; an added
  # item goes to the archive while nothing uses it (`created`).
  defp offer_archive(kind, item, undo, redo, extra \\ %{}) do
    args = %{"id" => item.id}

    Palee.Undo.offer(%{
      undo: {"inventory.#{kind}_#{undo}", Map.merge(args, extra)},
      redo: {"inventory.#{kind}_#{redo}", args},
      label: item.name
    })
  end

  defp in_scope(context, location_id) do
    if Organizations.location_scope(context) == :all,
      do: :ok,
      else: Organizations.authorize_location(context, location_id)
  end

  defp moved_in_scope(context, params) do
    if Map.has_key?(params, :location_id),
      do: Organizations.authorize_location(context, params.location_id),
      else: :ok
  end
end
