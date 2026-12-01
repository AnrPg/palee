defmodule Palee.Interests.Domain.InterestsPolicy do
  @moduledoc """
  Rules of a person's interests (ADR-183, ADR-950).

    * Disciplines are keys the caller knows: the shared box vocabulary
      (ADR-142) plus the kinds the Palee team added for everyone (ADR-690),
      so what a person does and what a box offers meet in Γύρω μου.
    * Each discipline has its own level (ADR-950), a Partners level (ADR-169)
      or none. A person is a beginner at yoga and advanced at CrossFit.
    * «Άλλο» (ADR-950): a name the list does not have, with an optional
      group. Same-named entries (folded) collapse.

  There is no limit on how many disciplines a person picks (ANR 2026-12-01):
  the known keys bound it. «Άλλο» names have a technical bound only, so one
  account cannot flood the Palee team's queue.

  Keys, levels and groups are keys; clients translate them. Names are the
  person's own text.
  """

  @levels ~w(beginner intermediate advanced)
  @max_others 30

  def levels, do: @levels
  def max_others, do: @max_others

  def empty, do: %{disciplines: [], levels: %{}, others: []}

  @doc """
  Parses `%{"disciplines" => [%{"key", "level"}], "others" => [%{"name",
  "group", "level"}]}`. Both lists are required: the request replaces the
  whole set. Order is the person's; duplicates collapse to the first.

  `opts`:
    * `:known` the discipline keys a person may pick
    * `:groups` the group keys an «Άλλο» may name
    * `:fold` folds a name for comparison
    * `:name` trims and validates a name, `{:ok, name} | {:error, atom}`
  """
  def normalize(params, opts) when is_map(params) do
    with {:ok, disciplines} <- parse_disciplines(field(params, "disciplines"), opts[:known]),
         {:ok, others} <- parse_others(field(params, "others"), opts) do
      {:ok,
       %{
         disciplines: Enum.map(disciplines, & &1.key),
         levels:
           for(%{key: key, level: level} <- disciplines, level, into: %{}, do: {key, level}),
         others: others
       }}
    end
  end

  def normalize(_params, _opts), do: {:error, [disciplines: "must be a list"]}

  @doc """
  An «Άλλο» the Palee team decided as an existing discipline becomes that
  discipline: `targets` maps a folded name to a known key. The discipline's
  own level wins when the person picked both.
  """
  def resolve_others(%{others: others} = interests, targets)
      when map_size(targets) == 0 or others == [],
      do: interests

  def resolve_others(interests, targets) do
    Enum.reduce(interests.others, %{interests | others: []}, fn other, acc ->
      case Map.fetch(targets, other.folded) do
        {:ok, key} -> adopt(acc, key, other.level)
        :error -> %{acc | others: acc.others ++ [other]}
      end
    end)
  end

  @doc "Adds `key` with `level` unless the person already has it."
  def adopt(interests, key, level) do
    levels =
      if level, do: Map.put_new(interests.levels, key, level), else: interests.levels

    disciplines =
      if key in interests.disciplines,
        do: interests.disciplines,
        else: interests.disciplines ++ [key]

    %{interests | disciplines: disciplines, levels: levels}
  end

  @doc "The «Άλλο» names in `next` that `previous` did not have (folded)."
  def new_others(previous, next) do
    seen = MapSet.new(previous.others, & &1.folded)
    Enum.reject(next.others, &MapSet.member?(seen, &1.folded))
  end

  defp parse_disciplines(picked, known) when is_list(picked) do
    picked
    |> Enum.reduce_while({:ok, [], MapSet.new()}, fn entry, {:ok, acc, seen} ->
      with {:ok, key, level} <- discipline_entry(entry),
           true <- key in known || {:error, [disciplines: "has an unknown key"]},
           {:ok, level} <- parse_level(level) do
        if MapSet.member?(seen, key),
          do: {:cont, {:ok, acc, seen}},
          else: {:cont, {:ok, [%{key: key, level: level} | acc], MapSet.put(seen, key)}}
      else
        {:error, _reason} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, acc, _seen} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  defp parse_disciplines(_picked, _known), do: {:error, [disciplines: "must be a list"]}

  defp discipline_entry(entry) when is_map(entry) do
    case field(entry, "key") do
      key when is_binary(key) -> {:ok, key, field(entry, "level")}
      _other -> {:error, [disciplines: "must be keys"]}
    end
  end

  defp discipline_entry(_entry), do: {:error, [disciplines: "must be objects with a key"]}

  defp parse_others(others, opts) when is_list(others) do
    if length(others) > @max_others do
      {:error, [others: "at most #{@max_others}"]}
    else
      others
      |> Enum.reduce_while({:ok, [], MapSet.new()}, fn entry, {:ok, acc, seen} ->
        case other_entry(entry, opts) do
          {:ok, other} ->
            if MapSet.member?(seen, other.folded),
              do: {:cont, {:ok, acc, seen}},
              else: {:cont, {:ok, [other | acc], MapSet.put(seen, other.folded)}}

          error ->
            {:halt, error}
        end
      end)
      |> case do
        {:ok, acc, _seen} -> {:ok, Enum.reverse(acc)}
        error -> error
      end
    end
  end

  defp parse_others(_others, _opts), do: {:error, [others: "must be a list"]}

  defp other_entry(entry, opts) when is_map(entry) do
    with {:ok, name} <- other_name(field(entry, "name"), opts[:name]),
         {:ok, group} <- parse_group(field(entry, "group"), opts[:groups]),
         {:ok, level} <- parse_level(field(entry, "level")) do
      {:ok, %{name: name, folded: opts[:fold].(name), group: group, level: level}}
    end
  end

  defp other_entry(_entry, _opts), do: {:error, [others: "must be objects with a name"]}

  defp other_name(name, validate) do
    case validate.(name) do
      {:ok, name} -> {:ok, name}
      {:error, _reason} -> {:error, [others: "name must be 2 to 40 characters"]}
    end
  end

  defp parse_group(nil, _groups), do: {:ok, nil}

  defp parse_group(group, groups) when is_binary(group),
    do: if(group in groups, do: {:ok, group}, else: {:error, [others: "has an unknown group"]})

  defp parse_group(_group, _groups), do: {:error, [others: "has an unknown group"]}

  defp parse_level(nil), do: {:ok, nil}
  defp parse_level(level) when level in @levels, do: {:ok, level}
  defp parse_level(_level), do: {:error, [level: "is not a level"]}

  defp field(map, key), do: Map.get(map, key, Map.get(map, String.to_existing_atom(key)))
end
