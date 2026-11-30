defmodule Palee.Application.Undo.Spaces.Photos do
  @moduledoc """
  ADR-860: undo of a room's photos and cleaning points (`SpacePhotos`): an
  added one is taken back (with its image, so it cannot be done again), a
  caption, publicity or instruction goes back, and so does the order.

  A removed photo or point and a replaced point photo are not offered: the
  image is deleted at once.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.SpacePhotos
  alias Palee.Application.Undo.Values
  alias Palee.Spaces

  @rights [:manage_spaces, :edit_space_details]
  @fields [:caption, :public, :instruction]

  @impl true
  def reversible_keys do
    %{
      "space.photo_add" => ~w(space.photo_remove),
      "space.cleaning_point_add" => ~w(space.photo_remove),
      "space.photo_update" => ~w(space.photo_update),
      "space.cleaning_point_update" => ~w(space.photo_update),
      "space.photos_order" => ~w(space.photos_order),
      "space.cleaning_points_order" => ~w(space.photos_order)
    }
  end

  @impl true
  def run("space.photo_remove", %{"kind" => kind, "id" => id, "media_id" => media_id}, context) do
    with :ok <- Values.allow(context, @rights),
         {:ok, kind} <- SpacePhotos.kind(kind),
         :ok <- expect(match?(%{media_id: ^media_id}, Spaces.get_photo(context, kind, id))),
         {:ok, _deleted} <- SpacePhotos.delete(context, kind, id),
         do: {:ok, %{}}
  end

  def run("space.photo_update", %{"kind" => kind, "id" => id} = args, context) do
    with :ok <- Values.allow(context, @rights),
         {:ok, kind} <- SpacePhotos.kind(kind),
         :ok <- expect(Values.still?(Spaces.get_photo(context, kind, id), args["expect"])),
         {:ok, _row} <-
           SpacePhotos.update(context, kind, id, Values.params(args["values"], @fields)),
         do: {:ok, %{}}
  end

  def run("space.photos_order", %{"kind" => kind, "space_id" => space_id} = args, context) do
    with :ok <- Values.allow(context, @rights),
         {:ok, kind} <- SpacePhotos.kind(kind),
         current = context |> Spaces.list_photos(kind, %{space_ids: [space_id]}) |> ids(),
         :ok <- expect(current == args["expect"]),
         {:ok, _rows} <- SpacePhotos.order(context, kind, space_id, args["ids"]),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp ids(rows), do: Enum.map(rows, & &1.id)
end
