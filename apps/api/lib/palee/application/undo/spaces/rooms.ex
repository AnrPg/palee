defmodule Palee.Application.Undo.Spaces.Rooms do
  @moduledoc """
  ADR-860: undo of the spaces themselves: added (it goes to the archive),
  edited, archived and brought back, made unavailable and available again,
  and the gym's settings about its spaces. Each runs through
  `SpaceDirectory` with the rights of the screen.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.SpaceDirectory
  alias Palee.Application.Undo.{InUse, Values}
  alias Palee.Spaces
  alias Palee.Spaces.Domain.SpacePolicy

  @impl true
  def reversible_keys do
    %{
      "space.create" => ~w(space.archive space.restore),
      "space.archive" => ~w(space.restore space.archive),
      "space.restore" => ~w(space.archive space.restore),
      "space.update" => ~w(space.update),
      "space.settings_update" => ~w(space.settings),
      "space.unavailable" => ~w(space.unavailable_end space.unavailable),
      "space.unavailable_end" => ~w(space.unavailable space.unavailable_end)
    }
  end

  @impl true
  # The undo of an addition (`created`) also needs nothing to use it since.
  def run("space.archive", %{"id" => id} = args, context) do
    with :ok <- Values.allow(context, :manage_spaces),
         {:ok, space} <- SpaceDirectory.fetch(context, id),
         :ok <- expect(is_nil(space.archived_at)),
         :ok <- expect(args["created"] != true or not InUse.space?(context, id)),
         {:ok, _space} <- SpaceDirectory.archive(context, id),
         do: {:ok, %{}}
  end

  def run("space.restore", %{"id" => id}, context) do
    with :ok <- Values.allow(context, :manage_spaces),
         {:ok, space} <- SpaceDirectory.fetch(context, id),
         :ok <- expect(not is_nil(space.archived_at)),
         {:ok, _space} <- SpaceDirectory.restore(context, id),
         do: {:ok, %{}}
  end

  # Front desk wrote only details, so its undo writes only details back.
  def run("space.update", %{"id" => id, "values" => values, "expect" => expected}, context) do
    with :ok <- Values.allow(context, [:manage_spaces, :edit_space_details]),
         {:ok, space} <- SpaceDirectory.fetch(context, id),
         :ok <- expect(Values.still?(space, expected)),
         params = Values.params(values, SpacePolicy.editable_fields(:manage)),
         {:ok, _space} <- SpaceDirectory.update(context, id, params),
         do: {:ok, %{}}
  end

  def run("space.settings", %{"values" => values, "expect" => expected}, context) do
    with :ok <- Values.allow(context, :manage_spaces),
         :ok <- expect(Values.still?(SpaceDirectory.settings(context), expected)),
         {:ok, _settings} <-
           SpaceDirectory.put_settings(context, Values.params(values, [:floor_plans_in_classes])),
         do: {:ok, %{}}
  end

  def run("space.unavailable", %{"space_id" => space_id} = args, context) do
    params = %{
      starts_at: Values.datetime(args["starts_at"]),
      ends_at: Values.datetime(args["ends_at"]),
      reason: args["reason"]
    }

    with :ok <- Values.allow(context, [:manage_spaces, :set_space_unavailable]),
         :ok <- expect(not overlapped?(context, space_id, params)),
         {:ok, %{unavailability: window}} <-
           SpaceDirectory.make_unavailable(context, space_id, params),
         do: {:ok, %{"id" => window.id}}
  end

  # Windows are never edited: one that is gone was removed by someone else.
  def run("space.unavailable_end", %{"space_id" => space_id, "id" => id}, context) do
    with :ok <- Values.allow(context, [:manage_spaces, :set_space_unavailable]) do
      case SpaceDirectory.delete_unavailability(context, space_id, id) do
        {:ok, _window} -> {:ok, %{}}
        {:error, :not_found} -> {:error, :conflict}
        error -> error
      end
    end
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  # Someone made the space unavailable at that time meanwhile.
  defp overlapped?(context, space_id, %{starts_at: %DateTime{} = from, ends_at: %DateTime{} = to}) do
    context
    |> Spaces.list_unavailabilities([space_id], from)
    |> Enum.any?(&SpacePolicy.overlap?(&1.starts_at, &1.ends_at, from, to))
  end

  defp overlapped?(_context, _space_id, _params), do: false
end
