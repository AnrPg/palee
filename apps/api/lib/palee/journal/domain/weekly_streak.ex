defmodule Palee.Journal.Domain.WeeklyStreak do
  @moduledoc """
  ADR-1000 (ANR pick «streak» A): the Journal streak counts weeks, not days.
  A week counts with three entries (Monday to Sunday, the person's local
  days). One missed week a month is covered by a «πάσο»; a second missed
  week in the same month ends the streak. The week in progress never breaks
  it: it adds once it reaches three.
  """

  @goal 3

  def goal, do: @goal

  @doc """
  `dates` are the local days of the person's Journal entries (one per
  entry). Answers the streak in weeks, this week's count, whether this
  month's pass is still there and which past weeks a pass covered.
  """
  @spec call([Date.t()], Date.t()) :: %{
          weeks: non_neg_integer(),
          this_week: non_neg_integer(),
          goal: pos_integer(),
          pass_available: boolean(),
          passes_used: [Date.t()]
        }
  def call(dates, %Date{} = today) do
    counts = Enum.frequencies_by(dates, &monday/1)
    this_monday = monday(today)
    this_week = Map.get(counts, this_monday, 0)

    {weeks, passes} = walk(Date.add(this_monday, -7), counts, 0, [])
    weeks = if this_week >= @goal, do: weeks + 1, else: weeks

    %{
      weeks: weeks,
      this_week: this_week,
      goal: @goal,
      pass_available: not Enum.any?(passes, &same_month?(&1, this_monday)),
      passes_used: Enum.reverse(passes)
    }
  end

  # Walks back week by week while weeks count or a month still has its pass.
  defp walk(week, counts, weeks, passes) do
    cond do
      Map.get(counts, week, 0) >= @goal ->
        walk(Date.add(week, -7), counts, weeks + 1, passes)

      not Enum.any?(passes, &same_month?(&1, week)) and earlier_week?(week, counts) ->
        walk(Date.add(week, -7), counts, weeks, [week | passes])

      true ->
        {weeks, passes}
    end
  end

  # A pass bridges to a counted week before it, never into nothing.
  defp earlier_week?(week, counts),
    do: Map.get(counts, Date.add(week, -7), 0) >= @goal

  defp same_month?(a, b), do: a.year == b.year and a.month == b.month

  defp monday(date), do: Date.add(date, 1 - Date.day_of_week(date))
end
