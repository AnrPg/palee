defmodule Palee.Application.Undo.Facility.FitnessDisplay do
  @moduledoc """
  ADR-860: undo of what a coach chose for a client's fitness card
  (`ClientFitnessDisplay`, ADR-395): the box's choice before, or the
  client's own. Only the client's coach may, as on the screen.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.ClientFitnessDisplay
  alias Palee.Application.Undo.Values

  @impl true
  def reversible_keys, do: %{"fitness_display.update" => ~w(fitness_display.set)}

  @impl true
  def run("fitness_display.set", %{"client_id" => client_id} = args, context) do
    with :ok <- Values.allow(context, :manage_coaching),
         {:ok, current} <- ClientFitnessDisplay.current(context, client_id),
         :ok <- expect(current == args["expect"]),
         {:ok, _view} <- ClientFitnessDisplay.put(context, client_id, args["display"]),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}
end
