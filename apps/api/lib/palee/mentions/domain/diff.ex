defmodule Palee.Mentions.Domain.Diff do
  @moduledoc """
  What an edit changed in a text's mentions (ADR-1040 §2.3): only tokens new
  to the text notify anyone, and tokens no longer in it are removed. A tag
  the tagged person removed («Αφαίρεση tag») never comes back by itself when
  the text is saved again.

  Pure.
  """

  @doc """
  `{added, dropped}`: tokens in `next` and not in `stored` (stored tokens that
  were removed by their person count as stored), and stored tokens that are
  no longer in `next` and still active.
  """
  @spec between([map()], [map()]) :: {[map()], [map()]}
  def between(next, stored) do
    stored_tokens = MapSet.new(stored, & &1.token)
    next_tokens = MapSet.new(next, & &1.token)

    added = Enum.reject(next, &MapSet.member?(stored_tokens, &1.token))

    dropped =
      Enum.filter(stored, fn row ->
        is_nil(Map.get(row, :removed_at)) and not MapSet.member?(next_tokens, row.token)
      end)

    {added, dropped}
  end
end
