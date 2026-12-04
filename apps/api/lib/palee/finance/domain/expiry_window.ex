defmodule Palee.Finance.Domain.ExpiryWindow do
  @moduledoc """
  When a membership or package counts as «Λήγει σύντομα» (expiring).

  One window for every status that says so: the member status, the
  membership lifecycle and the staff drill-down. ANR (2026-12-04): 7 days,
  because a 30-day window flagged a monthly package for almost its whole
  life. Staff dashboards that plan ahead («Λήγουν σε ≤30 ημ.») keep their
  own, labelled horizon.
  """

  @days 7

  @doc "The window in days: the last day counts when it is this close or closer."
  @spec days() :: pos_integer()
  def days, do: @days

  @doc "Whether `ends_on` falls within the window on `today` (on or after today)."
  @spec expiring?(Date.t(), Date.t()) :: boolean()
  def expiring?(%Date{} = ends_on, %Date{} = today), do: within?(Date.diff(ends_on, today))

  @doc "Whether a number of days left falls within the window."
  @spec within?(integer()) :: boolean()
  def within?(days_left) when is_integer(days_left), do: days_left <= @days
end
