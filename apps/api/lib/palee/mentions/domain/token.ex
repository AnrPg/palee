defmodule Palee.Mentions.Domain.Token do
  @moduledoc """
  The @mention tokens inside stored text (ADR-1040 §3.1). Text keeps ids,
  never handles (a handle may change every 14 days), so the current name is
  shown wherever the text is read:

      @[u:<account id>]        a person
      @[o:<organization id>]   a box or a coach's business
      @[all] @[coaches] @[staff]
      @[class:<scheduled class id>]

  Pure: no data access. A literal "@word" typed without picking from the list
  is plain text and never a token.
  """

  @uuid "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
  @specials ~w(all coaches staff)
  @pattern Regex.compile!("@\\[(?:(u|o):(#{@uuid})|(all|coaches|staff)|class:(#{@uuid}))\\]")

  @type kind :: :user | :organization | :special
  @type t :: %{
          required(:token) => String.t(),
          required(:kind) => kind(),
          required(:id) => Ecto.UUID.t() | nil,
          required(:special) => String.t() | nil,
          required(:class_id) => Ecto.UUID.t() | nil
        }

  def specials, do: ["class" | @specials]

  @doc "The distinct tokens in `text`, in order of first appearance."
  @spec parse(String.t() | nil) :: [t()]
  def parse(nil), do: []

  def parse(text) when is_binary(text) do
    @pattern
    |> Regex.scan(text)
    |> Enum.map(&from_match/1)
    |> Enum.uniq_by(& &1.token)
  end

  @doc "How many tokens `text` carries, counting repeats once."
  @spec count(String.t() | nil) :: non_neg_integer()
  def count(text), do: text |> parse() |> length()

  @doc "The token for a person, an organization or a special."
  @spec format(kind() | :class, Ecto.UUID.t() | String.t()) :: String.t()
  def format(:user, id), do: "@[u:#{String.downcase(id)}]"
  def format(:organization, id), do: "@[o:#{String.downcase(id)}]"
  def format(:special, special) when special in @specials, do: "@[#{special}]"
  def format(:class, id), do: "@[class:#{String.downcase(id)}]"

  @doc """
  Replaces each token with what `label` returns for it (e.g. "@Μαρία"), so a
  push, an email, an export or a search index never shows the raw token.
  """
  @spec replace(String.t() | nil, (t() -> String.t())) :: String.t() | nil
  def replace(nil, _label), do: nil

  def replace(text, label) when is_binary(text) and is_function(label, 1) do
    Regex.replace(@pattern, text, fn whole, _a, _b, _c, _d ->
      [whole] |> scan_one() |> label.()
    end)
  end

  @doc "Readable text with every token as `@Name` from `names` (token => name), else `@`."
  @spec plain_text(String.t() | nil, %{optional(String.t()) => String.t()}) :: String.t() | nil
  def plain_text(text, names) when is_map(names) do
    replace(text, fn token ->
      case Map.get(names, token.token) do
        name when is_binary(name) and name != "" -> "@" <> name
        _unknown -> fallback_label(token)
      end
    end)
  end

  @display_weight 12

  @doc """
  How long the text reads: each token counts as #{@display_weight} characters
  (about an `@Name`), so a length limit means what the person sees.
  """
  @spec display_length(String.t() | nil) :: non_neg_integer()
  def display_length(nil), do: 0

  def display_length(text) when is_binary(text),
    do:
      text |> replace(fn _token -> String.duplicate("x", @display_weight) end) |> String.length()

  @doc "The label of a token whose target has no name (deleted account, special)."
  def fallback_label(%{kind: :special, special: special}), do: "@" <> special
  def fallback_label(_token), do: "@"

  defp scan_one([whole]), do: @pattern |> Regex.run(whole) |> from_match()

  # Unmatched trailing groups may be left out of a match, so pad to all five.
  defp from_match(match) when length(match) < 5,
    do: from_match(match ++ List.duplicate("", 5 - length(match)))

  defp from_match([token, "u", id, _special, _class]), do: build(token, :user, id, nil, nil)

  defp from_match([token, "o", id, _special, _class]),
    do: build(token, :organization, id, nil, nil)

  defp from_match([token, "", "", "", class_id]),
    do: build(token, :special, nil, "class", class_id)

  defp from_match([token, "", "", special, _class]), do: build(token, :special, nil, special, nil)

  defp build(token, kind, id, special, class_id) do
    %{
      token: token,
      kind: kind,
      id: id && String.downcase(id),
      special: special,
      class_id: class_id && String.downcase(class_id)
    }
  end
end
