defmodule Palee.MessageAttachments.Domain.SearchText do
  @moduledoc """
  ADR-1090: how message search matches and how a hit is shown.

  Text is folded before it is compared: Greek, Latin and Cyrillic capitals
  become small letters, accents go, final sigma is sigma. The database
  stores each message's folded text (`palee_search_fold`, the same table as
  `@from`/`@to` here, checked by a test) and matches `LIKE %query%`, so a
  query matches anywhere inside a word. `snippet/3` finds the same match in
  the original text and cuts the words around it into segments, so every
  client highlights alike.
  """

  @from "ΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩΆΈΉΊΌΎΏΪΫάέήίόύώϊϋΐΰςÀÁÂÃÄÅÈÉÊËÌÍÎÏÒÓÔÕÖÙÚÛÜÝÇÑàáâãäåèéêëìíîïòóôõöùúûüýÿçñАБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯёЇІЄҐїієґ"
  @to "αβγδεζηθικλμνξοπρστυφχψωαεηιουωιυαεηιουωιυιυσaaaaaaeeeeiiiiooooouuuuycnaaaaaaeeeeiiiiooooouuuuyycnабвгдеежзийклмнопрстуфхцчшщъыьэюяеїієґїієґ"
  @fold @from |> String.codepoints() |> Enum.zip(String.codepoints(@to)) |> Map.new()

  @min_query 2
  @max_query 100
  @radius 40

  @doc "The characters the SQL function translates, and what into (for the migration and its test)."
  def fold_table, do: {@from, @to}

  def min_query, do: @min_query
  def max_query, do: @max_query

  @doc "Folds one string the way `palee_search_fold` does."
  @spec fold(String.t()) :: String.t()
  def fold(text) when is_binary(text),
    do: text |> String.codepoints() |> Enum.map_join(&fold_char/1)

  defp fold_char(char) do
    case Map.fetch(@fold, char) do
      {:ok, folded} -> folded
      :error -> downcase_one(char)
    end
  end

  # Keeps one character for one: a lower case that grows (İ → i̇) is left alone,
  # so positions in the folded text are positions in the original.
  defp downcase_one(char) do
    lower = String.downcase(char)
    if String.length(lower) == 1 and length(String.codepoints(lower)) == 1, do: lower, else: char
  end

  @doc """
  A query as typed: trimmed, whitespace collapsed, #{@min_query}..#{@max_query} characters.
  """
  @spec normalize_query(term()) ::
          {:ok, String.t()} | {:error, :search_query_too_short | :search_query_too_long}
  def normalize_query(query) when is_binary(query) do
    query = query |> String.replace(~r/[\p{Cc}\p{Cf}]/u, "") |> String.split() |> Enum.join(" ")

    cond do
      String.length(query) < @min_query -> {:error, :search_query_too_short}
      String.length(query) > @max_query -> {:error, :search_query_too_long}
      true -> {:ok, query}
    end
  end

  def normalize_query(_query), do: {:error, :search_query_too_short}

  @doc "A LIKE pattern for the query, its wildcards escaped; the database folds it."
  @spec like_pattern(String.t()) :: String.t()
  def like_pattern(query) do
    escaped =
      query
      |> String.replace("\\", "\\\\")
      |> String.replace("%", "\\%")
      |> String.replace("_", "\\_")

    "%" <> escaped <> "%"
  end

  @doc """
  The words around the first match of `query` in `text`, as segments
  `%{text: ..., match: boolean}`; every later match inside the window is
  marked too. Nil when the text does not hold the query.
  """
  @spec snippet(String.t() | nil, String.t(), pos_integer()) :: [map()] | nil
  def snippet(text, query, radius \\ @radius)

  def snippet(text, query, radius) when is_binary(text) and is_binary(query) do
    chars = String.codepoints(text)
    folded = Enum.map(chars, &fold_char/1)
    needle = query |> fold() |> String.codepoints()

    case matches(folded, needle) do
      [] ->
        nil

      [{first, _len} | _rest] = all ->
        from = window_start(chars, first, radius)
        to = window_end(chars, first + length(needle), radius)
        inside = Enum.filter(all, fn {at, len} -> at >= from and at + len <= to end)
        segments(chars, from, to, inside)
    end
  end

  def snippet(_text, _query, _radius), do: nil

  defp matches(_folded, []), do: []

  defp matches(folded, needle) do
    size = length(needle)
    hay = List.to_tuple(folded)
    last = tuple_size(hay) - size

    if last < 0 do
      []
    else
      Enum.reduce(0..last, {[], -1}, fn at, {found, busy_until} ->
        if at > busy_until and slice(hay, at, size) == needle,
          do: {[{at, size} | found], at + size - 1},
          else: {found, busy_until}
      end)
      |> elem(0)
      |> Enum.reverse()
    end
  end

  defp slice(tuple, at, size), do: for(i <- at..(at + size - 1)//1, do: elem(tuple, i))

  # Start at a word boundary at most `radius` characters before the match.
  defp window_start(_chars, at, radius) when at <= radius, do: 0

  defp window_start(chars, at, radius) do
    from = at - radius
    space = chars |> Enum.slice(from, radius) |> Enum.find_index(&(String.trim(&1) == ""))
    if space, do: from + space + 1, else: from
  end

  defp window_end(chars, stop, radius) do
    total = length(chars)

    if total - stop <= radius do
      total
    else
      to = stop + radius
      tail = chars |> Enum.slice(stop, radius) |> Enum.reverse()
      space = Enum.find_index(tail, &(String.trim(&1) == ""))
      if space, do: to - space - 1, else: to
    end
  end

  defp segments(chars, from, to, inside) do
    {parts, cursor} =
      Enum.reduce(inside, {[], from}, fn {at, len}, {parts, cursor} ->
        before = text(chars, cursor, at)
        match = text(chars, at, at + len)
        {[%{text: match, match: true} | maybe(before, parts)], at + len}
      end)

    parts = maybe(text(chars, cursor, to), parts) |> Enum.reverse()
    parts = if from > 0, do: prefix_ellipsis(parts), else: parts
    if to < length(chars), do: suffix_ellipsis(parts), else: parts
  end

  defp text(chars, from, to), do: chars |> Enum.slice(from, max(to - from, 0)) |> Enum.join()

  defp maybe("", parts), do: parts
  defp maybe(text, parts), do: [%{text: text, match: false} | parts]

  defp prefix_ellipsis([%{match: false, text: text} = first | rest]),
    do: [%{first | text: "…" <> String.trim_leading(text)} | rest]

  defp prefix_ellipsis(parts), do: [%{text: "…", match: false} | parts]

  defp suffix_ellipsis(parts) do
    case List.last(parts) do
      %{match: false, text: text} = last ->
        List.replace_at(parts, -1, %{last | text: String.trim_trailing(text) <> "…"})

      _match ->
        parts ++ [%{text: "…", match: false}]
    end
  end
end
