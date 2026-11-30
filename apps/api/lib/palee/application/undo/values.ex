defmodule Palee.Application.Undo.Values do
  @moduledoc """
  ADR-860 helpers for the undo of an edit: the fields an action changed, as
  JSON values (string keys, plain values, as `undo_entries` keeps them), the
  check that they still read as the action left them, and the offer whose
  undo writes the old values back and whose redo writes the new ones again.
  """

  alias Palee.Organizations

  @doc "A value as JSON would give it back (dates as ISO strings, atoms as strings)."
  def json(value), do: value |> Jason.encode!() |> Jason.decode!()

  @doc "The fields `keys` of `item`, as JSON with string keys."
  def pick(item, keys) when is_map(item),
    do: Map.new(keys, fn key -> {to_string(key), json(Map.get(item, to_atom(key)))} end)

  @doc "Whether `item` still reads `expected` (from `pick/2`) on each of its fields."
  def still?(item, expected) when is_map(item) and is_map(expected) do
    Enum.all?(expected, fn {key, value} -> json(Map.get(item, to_atom(key))) == value end)
  rescue
    ArgumentError -> false
  end

  def still?(_item, _expected), do: false

  @doc "`values` (string keys) as the atom-keyed params a use case takes, only `allowed` keys."
  def params(values, allowed) when is_map(values) do
    for key <- allowed, Map.has_key?(values, Atom.to_string(key)), into: %{} do
      {key, Map.fetch!(values, Atom.to_string(key))}
    end
  end

  def params(_values, _allowed), do: %{}

  @doc "`:ok` when the person still has one of `capabilities` (the screen's own rights)."
  def allow(context, capabilities) do
    if Enum.any?(List.wrap(capabilities), &Organizations.can?(context, &1)),
      do: :ok,
      else: {:error, :forbidden}
  end

  @doc """
  Offers the undo of an edit through `op`: undo writes back the fields of
  `keys` as `before` had them (when they still read as in `after`), redo
  writes them as `after` had them. `base` names the thing (e.g. its id).
  """
  def offer_edit(op, base, before, after_item, keys, label) do
    keys = Enum.map(keys, &to_atom/1)
    old = pick(before, keys)
    new = pick(after_item, keys)

    Palee.Undo.offer(%{
      undo: {op, Map.merge(base, %{"values" => old, "expect" => new})},
      redo: {op, Map.merge(base, %{"values" => new, "expect" => old})},
      label: label
    })
  end

  @doc "A stored ISO timestamp (or a DateTime) as a DateTime, or nil."
  def datetime(%DateTime{} = at), do: at

  def datetime(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, at, _offset} -> at
      _invalid -> nil
    end
  end

  def datetime(_value), do: nil

  defp to_atom(key) when is_atom(key), do: key
  defp to_atom(key) when is_binary(key), do: String.to_existing_atom(key)
end
