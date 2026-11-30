defmodule Palee.Application.Undo.People.Community do
  @moduledoc """
  ADR-860: undo in the community: an open club's name, description and
  who may join go back (when its cover stayed the same: a replaced cover is
  removed). Creating, archiving and answering or removing people stay: they
  reach the club's members.
  """

  @behaviour Palee.Application.Undo.Area

  import Palee.Application.Undo.Area, only: [expect: 1]

  alias Palee.Application.OpenClubs
  alias Palee.Organizations

  @fields ~w(name description join_policy)a

  @impl true
  def reversible_keys, do: %{"club.update" => ~w(club.restore)}

  @doc "Offers a club's update: `before` and `after_update` are the club before and after."
  def offer_club_update(before, after_update) do
    old = values(before)
    new = values(after_update)

    if old != new do
      Palee.Undo.offer(%{
        undo: {"club.restore", %{"id" => before.id, "values" => old, "expect" => new}},
        redo: {"club.restore", %{"id" => before.id, "values" => new, "expect" => old}},
        label: after_update.name
      })
    end

    :ok
  end

  @impl true
  def run("club.restore", %{"id" => id, "values" => values, "expect" => expected}, context)
      when is_map(values) do
    with :ok <- Organizations.authorize_capability(context, :manage_community),
         {:ok, club} <- OpenClubs.staff_show(context, id),
         :ok <- expect(values(club) == expected),
         {:ok, _club} <- OpenClubs.update(context, id, attrs(values)),
         do: {:ok, %{}}
  end

  def run(_name, _args, _context), do: {:error, :invalid_undo_arguments}

  defp values(club), do: Map.new(@fields, &{to_string(&1), Map.get(club, &1)})

  defp attrs(values), do: Map.new(@fields, &{&1, Map.get(values, to_string(&1))})
end
