defmodule Palee.Application.MyInterests do
  @moduledoc """
  «Τι κάνεις»: a person's disciplines, a level for each, and «Άλλο» names
  (ADR-183, ADR-950), read and replaced whole.

    * Disciplines are the box vocabulary plus the kinds the Palee team added
      for everyone (ADR-690), so a key a box can offer is a key a person can
      pick, and a name the team adopts becomes pickable without a deploy.
    * A new «Άλλο» name joins the Palee team's queue (one more person, no
      name of who). A name the team already decided is saved as its
      discipline straight away; a later decision moves it by
      `adopt_decision/2`.
  """

  alias Palee.{Interests, Organizations}
  alias Palee.Application.WorkoutKinds
  alias Palee.Workouts.Domain.WorkoutKinds, as: Names

  @popular 8

  def get(context), do: {:ok, present(Interests.get(context))}

  def put(context, params, now \\ DateTime.utc_now()) do
    catalogue = catalogue_keys()

    with {:ok, attrs} <-
           Interests.normalize(params,
             known: catalogue.keys,
             groups: catalogue.groups,
             fold: &Names.fold/1,
             name: &Names.label/1
           ) do
      targets =
        attrs.others
        |> Enum.map(& &1.folded)
        |> WorkoutKinds.decided_targets()
        |> Map.filter(fn {_folded, key} -> key in catalogue.keys end)

      attrs = Interests.resolve_others(attrs, targets)
      previous = Interests.get(context)

      with {:ok, saved} <- Interests.put(context, attrs, now) do
        WorkoutKinds.note_interest_names(Interests.new_others(previous, saved), now)
        {:ok, present(saved)}
      end
    end
  end

  @doc """
  The picker: discipline groups (the box vocabulary, with the Palee team's
  additions in their family's group), the additions' labels, and the most
  done or offered disciplines.
  """
  def catalogue do
    additions = WorkoutKinds.additions()
    vocabulary = Organizations.box_vocabulary().discipline_groups

    groups =
      Enum.map(vocabulary, fn group ->
        added = for a <- additions, a.family == group.key, do: a.key
        %{key: group.key, items: group.items ++ (added -- group.items)}
      end)

    keys = Enum.flat_map(groups, & &1.items)

    %{
      groups: groups,
      additions: Enum.map(additions, &Map.take(&1, [:key, :family, :labels])),
      popular: @popular |> Interests.popular() |> Enum.filter(&(&1 in keys))
    }
  end

  @doc """
  A decided name becomes `target` for everyone who typed it, when `target`
  is a discipline people can pick. How many people moved.
  """
  def adopt_decision(folded, target) do
    if target in catalogue_keys().keys, do: Interests.adopt_others(folded, target), else: 0
  end

  defp catalogue_keys do
    groups = Organizations.box_vocabulary().discipline_groups
    added = for a <- WorkoutKinds.additions(), do: a.key

    %{
      keys: Enum.uniq(Enum.flat_map(groups, & &1.items) ++ added),
      groups: Enum.map(groups, & &1.key)
    }
  end

  defp present(interests) do
    %{
      interests: %{
        disciplines:
          Enum.map(interests.disciplines, &%{key: &1, level: Map.get(interests.levels, &1)}),
        others: Enum.map(interests.others, &Map.take(&1, [:name, :group, :level]))
      }
    }
  end
end
