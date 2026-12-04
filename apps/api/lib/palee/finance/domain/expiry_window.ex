defmodule Palee.Finance.Domain.ExpiryWindow do
  @moduledoc """
  When a membership or package counts as «Λήγει σύντομα» (expiring).

  One window for every status that says so: the member status, the
  membership lifecycle and the staff drill-down. ANR (2026-12-04): 7 days,
  because a 30-day window flagged a monthly package for almost its whole
  life.

  Staff dashboards plan further ahead: «Λήγουν σε ≤15 ημ.» counts and lists
  everything ending within `planning_days/0` (ANR, 2026-12-04: 15 days). The
  API sends that number with the figures, so every label reads it from here.
  """

  @days 7
  @planning_days 15

  @doc "The window in days: the last day counts when it is this close or closer."
  @spec days() :: pos_integer()
  def days, do: @days

  @doc "The staff planning horizon in days (dashboard counts and queues)."
  @spec planning_days() :: pos_integer()
  def planning_days, do: @planning_days

  @doc "Whether `ends_on` falls within the window on `today` (on or after today)."
  @spec expiring?(Date.t(), Date.t()) :: boolean()
  def expiring?(%Date{} = ends_on, %Date{} = today), do: within?(Date.diff(ends_on, today))

  @doc "Whether a number of days left falls within the window."
  @spec within?(integer()) :: boolean()
  def within?(days_left) when is_integer(days_left), do: days_left <= @days
end
