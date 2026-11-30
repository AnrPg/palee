defmodule Palee.Application.Undo.Settings.Fields do
  @moduledoc """
  ADR-860: the fields a settings save changed, for its undo and redo. An
  offer carries `set` (the values to write) and `expect` (the values the
  thing must still have, else someone changed it since: a conflict). The
  same operation undoes and redoes, with the two maps swapped.

  Values are compared in their JSON shape (string keys, plain values), the
  shape the arguments are stored in.
  """

  alias Palee.Undo

  @doc "The JSON shape of a value."
  def plain(nil), do: nil
  def plain(value), do: value |> Jason.encode!() |> Jason.decode!()

  @doc "`plain/1` of the given fields of a map (or struct)."
  def view(nil, _fields), do: %{}

  def view(map, fields) when is_map(map) do
    map
    |> Map.take(fields)
    |> plain()
  end

  @doc """
  Of `keys` (strings), the ones whose value differs between two plain maps:
  `{old, new}`. A key of a `pairs` group brings the rest of its group along
  (fields a service only takes together).
  """
  def changed(before, now, keys, pairs \\ []) do
    differing = Enum.filter(keys, &(Map.get(before, &1) != Map.get(now, &1)))

    keys =
      Enum.reduce(pairs, differing, fn group, acc ->
        if Enum.any?(group, &(&1 in acc)), do: Enum.uniq(acc ++ group), else: acc
      end)

    {Map.new(keys, &{&1, Map.get(before, &1)}), Map.new(keys, &{&1, Map.get(now, &1)})}
  end

  @doc "Whether a plain map still holds every expected value."
  def reads?(current, expected) when is_map(current) and is_map(expected),
    do: Enum.all?(expected, fn {key, value} -> Map.get(current, key) == value end)

  def reads?(_current, _expected), do: false

  @doc """
  Offers `op` as both the undo (writes `old`, expects `new`) and the redo
  (writes `new`, expects `old`); nothing when nothing changed.
  """
  def offer(_op, _base, {old, new}, _label) when old == %{} and new == %{}, do: :ok

  def offer(op, base, {old, new}, label) do
    Undo.offer(%{
      undo: {op, Map.merge(base, %{"set" => old, "expect" => new})},
      redo: {op, Map.merge(base, %{"set" => new, "expect" => old})},
      label: label
    })
  end

  @doc "A string-keyed map with keys that are existing atoms, for services that read atom keys."
  def atomize(map) when is_map(map),
    do: Map.new(map, fn {key, value} -> {String.to_existing_atom(key), value} end)
end
