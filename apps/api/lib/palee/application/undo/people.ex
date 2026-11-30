defmodule Palee.Application.Undo.People do
  @moduledoc """
  ADR-860: undo in people: who someone is in the box and where they work
  (`People.Access`), the members at risk list (`People.Risk`) and contacts
  for the box's channels (`People.Contacts`). Each part runs its operations
  through the use cases the screens use.
  """

  @behaviour Palee.Application.Undo.Area

  alias Palee.Application.Undo.Area
  alias Palee.Application.Undo.People

  @parts [
    People.Access,
    People.Community,
    People.Contacts,
    People.Leads,
    People.Risk,
    People.Settings
  ]

  def parts, do: @parts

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
end
