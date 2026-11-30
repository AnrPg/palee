defmodule Palee.Application.CoachBadges do
  @moduledoc """
  ADR-871 (ANR 2026-11-30): the coach badges beside a person's name in
  people search, connections, the profile, the person card and posts and
  comments. One query for a whole list.

  `coach_badge` on a person is `nil`, or `%{independent, coach_at}`:
  «Ανεξάρτητος coach» when they own an independent coach's practice, and
  «Coach στο <box>» for each published box they coach at. Someone who is
  both shows two badges.
  """

  alias Palee.Community

  @doc "Adds `coach_badge` to each person (a map with `:id`), or to one."
  def attach(context, people) when is_list(people) do
    badges = lookup(context, Enum.map(people, &Map.get(&1, :id)))
    Enum.map(people, &Map.put(&1, :coach_badge, Map.get(badges, Map.get(&1, :id))))
  end

  def attach(context, %{} = person), do: context |> attach([person]) |> List.first()

  @doc "Adds `coach_badge` to the person under `key` of each entry (posts' authors)."
  def attach_nested(context, entries, key) when is_list(entries) do
    ids =
      entries
      |> Enum.map(&get_in(&1, [Access.key(key), Access.key(:id)]))
      |> Enum.reject(&is_nil/1)

    badges = lookup(context, ids)

    Enum.map(entries, fn entry ->
      case Map.get(entry, key) do
        %{id: id} = person ->
          Map.put(entry, key, Map.put(person, :coach_badge, Map.get(badges, id)))

        _none ->
          entry
      end
    end)
  end

  @doc "The badges of `user_ids`, keyed by id; people with none are absent."
  def lookup(context, user_ids) do
    ids = user_ids |> Enum.filter(&is_binary/1) |> Enum.uniq()

    if ids == [],
      do: %{},
      else: Community.coach_badges(context, ids) |> Map.reject(&empty?(elem(&1, 1)))
  end

  defp empty?(%{independent: false, coach_at: []}), do: true
  defp empty?(_badge), do: false
end
