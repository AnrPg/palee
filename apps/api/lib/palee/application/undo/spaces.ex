defmodule Palee.Application.Undo.Spaces do
  @moduledoc "ADR-860: undo in spaces: archived and brought back."

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.SpaceDirectory

  @impl true
  def reversible_keys do
    %{
      "space.archive" => ~w(space.restore space.archive),
      "space.restore" => ~w(space.archive space.restore)
    }
  end

  @impl true
  def run("space.archive", %{"id" => id}, context) do
    with {:ok, space} <- SpaceDirectory.fetch(context, id),
         :ok <- expect(is_nil(space.archived_at)),
         {:ok, _space} <- SpaceDirectory.archive(context, id),
         do: {:ok, %{}}
  end

  def run("space.restore", %{"id" => id}, context) do
    with {:ok, space} <- SpaceDirectory.fetch(context, id),
         :ok <- expect(not is_nil(space.archived_at)),
         {:ok, _space} <- SpaceDirectory.restore(context, id),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}
end
