defmodule Palee.Application.Undo.Facility.Branches do
  @moduledoc """
  ADR-860: undo of the box's branches (`Branches`): a new branch goes to the
  archive, an archived one comes back, an edit of name, address, place,
  hours or accessibility goes back.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.Branches
  alias Palee.Application.Undo.{InUse, Values}

  @impl true
  def reversible_keys do
    %{
      "branch.create" => ~w(branch.archive branch.restore),
      "branch.archive" => ~w(branch.restore branch.archive),
      "branch.update" => ~w(branch.update)
    }
  end

  @impl true
  # The undo of an addition (`created`) also needs nothing at the branch since.
  def run("branch.archive", %{"id" => id} = args, context) do
    with :ok <- Values.allow(context, :manage_settings),
         {:ok, location} <- Branches.fetch(context, id),
         :ok <- expect(is_nil(location.archived_at)),
         :ok <- expect(args["created"] != true or not InUse.branch?(context, id)),
         {:ok, _location} <- Branches.archive(context, id),
         do: {:ok, %{}}
  end

  def run("branch.restore", %{"id" => id}, context) do
    with :ok <- Values.allow(context, :manage_settings),
         {:ok, location} <- Branches.fetch(context, id),
         :ok <- expect(not is_nil(location.archived_at)),
         {:ok, _location} <- Branches.restore(context, id),
         do: {:ok, %{}}
  end

  def run("branch.update", %{"id" => id, "values" => values, "expect" => expected}, context) do
    with :ok <- Values.allow(context, [:manage_settings, :manage_locations]),
         {:ok, location} <- Branches.fetch(context, id),
         :ok <- expect(Values.still?(location, expected)),
         {:ok, _location} <-
           Branches.update(context, id, Values.params(values, Branches.fields())),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}
end
