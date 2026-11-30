defmodule Palee.Application.Undo.Workouts do
  @moduledoc """
  ADR-860: undo in workouts and training (coach notes are
  `Palee.Application.Undo.Training`). Each part keeps its own module:

    * `Library`: library folders, the box's workout types, on-demand videos;
    * `Wods`: a WOD's library place, icon and benchmark; a new, duplicated
      or copied WOD taken back by taking it out of the library (never
      deleted: whatever uses it keeps working);
    * `Programmes`: programmes archived, restored, edited; reviews hidden;
    * `Goals`: rank ladders made and archived, seasonal challenges edited;
    * `Care`: injuries healed and reopened, box metrics reset, coaching
      relationships started.

  Offers are made by the controller action of the route (`offer/3`), never
  inside the shared use cases: those also run inside other actions (filing
  a WOD for a class, publishing a programme), whose request would otherwise
  record an undo that is not theirs.
  """

  @behaviour Palee.Application.Undo.Area

  alias Palee.Application.Undo.Area
  alias Palee.Application.Undo.Workouts.{Care, Goals, Library, Programmes, Wods}
  alias Palee.Organizations

  @parts [Library, Wods, Programmes, Goals, Care]

  @impl true
  def reversible_keys,
    do: Enum.reduce(@parts, %{}, &Map.merge(&2, &1.reversible_keys()))

  @impl true
  def run(name, args, context) do
    case Enum.find(@parts, &(name in Area.operations(&1))) do
      nil -> {:error, :invalid_undo_arguments}
      part -> part.run(name, args, context)
    end
  end

  @doc "`:ok` when the context holds any of `capabilities` (as the route requires)."
  def allowed(context, capabilities) do
    if Enum.any?(capabilities, &Organizations.can?(context, &1)),
      do: :ok,
      else: {:error, :forbidden}
  end

  @doc """
  Offers an undo of the current request (`Palee.Undo.offer/1`); `subject`
  names what it touched beyond the route's path ids, so a later change by
  someone else is found and named.
  """
  def offer(undo, redo, label, subject \\ %{}) do
    Palee.Undo.offer(%{
      undo: undo,
      redo: redo,
      label: if(is_binary(label), do: String.slice(label, 0, 200)),
      subject: subject
    })
  end
end
