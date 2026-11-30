defmodule Palee.Application.Undo.Spaces.FloorPlans do
  @moduledoc """
  ADR-860: undo of the floor plans. A removed plan keeps its image (only the
  plan goes), so it comes back as a new plan with the same image, name and
  order, and the spaces that were drawn on it get their areas back (those
  not drawn elsewhere since). A plan added is removed again, unless spaces
  were drawn on it since.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.SpaceDirectory
  alias Palee.Application.Undo.Values
  alias Palee.Spaces

  @impl true
  def reversible_keys do
    %{
      "floor_plan.create" => ~w(floor_plan.delete floor_plan.create),
      "floor_plan.delete" => ~w(floor_plan.create floor_plan.delete),
      "floor_plan.update" => ~w(floor_plan.update)
    }
  end

  @impl true
  def run("floor_plan.create", args, context) do
    params =
      args
      |> Values.params([:location_id | SpaceDirectory.plan_fields()])

    with :ok <- Values.allow(context, :manage_spaces),
         {:ok, plan} <- SpaceDirectory.create_floor_plan(context, params) do
      Enum.each(args["spaces"] || [], &redraw(context, plan.id, &1))
      {:ok, %{"id" => plan.id}}
    end
  end

  # The plan holds the spaces the action left on it, and no others.
  def run("floor_plan.delete", %{"id" => id} = args, context) do
    with :ok <- Values.allow(context, :manage_spaces),
         %{} = plan <- Spaces.get_floor_plan(context, id) || {:error, :conflict},
         drawn = context |> SpaceDirectory.drawn_on(plan) |> Enum.map(& &1["id"]),
         expected = Enum.map(args["spaces"] || [], & &1["id"]),
         :ok <- expect(Enum.sort(drawn) == Enum.sort(expected)),
         {:ok, _plan} <- SpaceDirectory.delete_floor_plan(context, id),
         do: {:ok, %{}}
  end

  def run("floor_plan.update", %{"id" => id, "values" => values, "expect" => expected}, context) do
    with :ok <- Values.allow(context, :manage_spaces),
         %{} = plan <- Spaces.get_floor_plan(context, id) || {:error, :conflict},
         :ok <- expect(Values.still?(plan, expected)),
         params = Values.params(values, SpaceDirectory.plan_fields()),
         {:ok, _plan} <- SpaceDirectory.update_floor_plan(context, id, params),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp redraw(context, plan_id, %{"id" => space_id, "area" => area}) do
    case Spaces.get_space(context, space_id) do
      %{floor_plan_id: nil} ->
        _redrawn = SpaceDirectory.update(context, space_id, %{floor_plan_id: plan_id, area: area})

      _elsewhere_or_gone ->
        :ok
    end
  end

  defp redraw(_context, _plan_id, _space), do: :ok
end
