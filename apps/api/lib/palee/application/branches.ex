defmodule Palee.Application.Branches do
  @moduledoc """
  The box's branches (locations, ADR-097) added, edited, archived and
  brought back, at the branches the caller works at (ADR-186). Each change
  offers its undo (ADR-860): a new branch goes to the archive, an edit
  writes the old name, address and place back, an archived branch returns.
  """

  alias Palee.Application.Undo.Values
  alias Palee.{Facility, Organizations}

  @fields ~w(name address latitude longitude neighbourhood city country_code opening_hours accessibility)a

  def fields, do: @fields

  def create(context, params) do
    with {:ok, location} <- Facility.create_location(context, params) do
      offer_archive(location, "branch.archive", "branch.restore", %{"created" => true})
      {:ok, location}
    end
  end

  def update(context, id, params) do
    with {:ok, before} <- fetch(context, id),
         {:ok, location} <- Facility.update_location(context, before.id, params) do
      keys = params |> Map.take(@fields) |> Map.keys()
      Values.offer_edit("branch.update", %{"id" => id}, before, location, keys, location.name)
      {:ok, location}
    end
  end

  def archive(context, id) do
    with {:ok, location} <- fetch(context, id),
         {:ok, archived} <- Facility.archive_location(context, location.id) do
      if is_nil(location.archived_at),
        do: offer_archive(archived, "branch.restore", "branch.archive")

      {:ok, archived}
    end
  end

  def restore(context, id) do
    with {:ok, location} <- fetch(context, id),
         do: Facility.restore_location(context, location.id)
  end

  @doc "The branch, when the caller works at it."
  def fetch(context, id) do
    with :ok <- Organizations.authorize_location(context, id) do
      case Facility.get_location(context, id) do
        nil -> {:error, :not_found}
        location -> {:ok, location}
      end
    end
  end

  # A new branch's undo archives it while nothing uses it (`created`).
  defp offer_archive(location, undo_op, redo_op, extra \\ %{}) do
    Palee.Undo.offer(%{
      undo: {undo_op, Map.merge(%{"id" => location.id}, extra)},
      redo: {redo_op, %{"id" => location.id}},
      label: location.name
    })
  end
end
