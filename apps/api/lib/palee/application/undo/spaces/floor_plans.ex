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

  require Logger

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
      # The spaces that are back on the plan: removing it again expects them.
      redrawn = Enum.filter(args["spaces"] || [], &redraw(context, plan.id, &1))
      {:ok, %{"id" => plan.id, "spaces" => redrawn}}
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

  # Whether the space is drawn on the plan again (not when it was drawn
  # elsewhere since, is gone, or the drawing is refused).
  defp redraw(context, plan_id, %{"id" => space_id, "area" => area}) do
    with %{floor_plan_id: nil} <- Spaces.get_space(context, space_id),
         {:ok, _space} <-
           SpaceDirectory.update(context, space_id, %{floor_plan_id: plan_id, area: area}) do
      true
    else
      {:error, reason} ->
        Logger.warning("undo_floor_plan_redraw_failed space_id=#{space_id} #{inspect(reason)}")
        false

      _elsewhere_or_gone ->
        false
    end
  end

  defp redraw(_context, _plan_id, _space), do: false
end
