defmodule Palee.Gamification.Domain.DiscreetLeaderboard do
  @moduledoc """
  ADR-1011: a box leaderboard over a long window («Έτος», «Όλα») holds most of
  the people who train at the box, so its length, its `total` and an exact
  «top X%» next to a rank (rank 140, top 18% → about 780 people) give away
  how many clients the box has. While the box hides that number (ADR-890) and
  the reader is not its staff, such a board:

    * shows the first 20 places and the reader's own row, never more;
    * carries no `total`;
    * drops `percentile` and rounds `top_percent` up to a coarse step
      (1, 5, 10, 25, 50), nil past 50%, so a rank and its step only bound
      the size within a wide range.

  Shorter windows list the people who did one WOD in a day, week or month:
  a chosen subset, unchanged.
  """

  @long_windows ~w(year all)
  @shown 20
  @steps [1, 5, 10, 25, 50]

  def shown, do: @shown
  def steps, do: @steps

  @doc "Whether the board covers a long window, the only ones that can be discreet."
  @spec long_window?(map()) :: boolean()
  def long_window?(%{window: window}), do: window in @long_windows

  @doc "Whether a board must be discreet: long window, count hidden, reader not staff."
  @spec applies?(map(), boolean(), boolean()) :: boolean()
  def applies?(%{window: window}, count_shown?, staff?),
    do: long_window?(%{window: window}) and not count_shown? and not staff?

  @doc "The rows a discreet board may carry: the first places plus the reader's own."
  @spec rows([map()]) :: [map()]
  def rows(rows) when is_list(rows) do
    {first, rest} = Enum.split(rows, @shown)
    own = Enum.filter(rest, &Map.get(&1, :me))
    Enum.map(first ++ own, &coarse/1)
  end

  @doc "A row's standing without its exact share."
  @spec coarse(map() | nil) :: map() | nil
  def coarse(nil), do: nil

  def coarse(row),
    do: %{row | percentile: nil, top_percent: step(Map.get(row, :top_percent))}

  @spec step(pos_integer() | nil) :: pos_integer() | nil
  def step(nil), do: nil
  def step(top_percent), do: Enum.find(@steps, &(top_percent <= &1))
end
