defmodule Palee.Workouts.Domain.WodReveal do
  @moduledoc """
  ADR-920: when a box member sees the exercises of a class's WOD.

  The trick it stops is «book to see the WOD, then cancel». That trick only
  pays when visits are counted, so the member's package decides:

    * `:always` - packages with unlimited class visits (or with no class
      visits at all, e.g. online programming): the WOD is open in the
      schedule and in the archive, booked or not.
    * `:after_free_cancellation` - packages with limited visits: the
      exercises open for a member with a place in the class once cancelling
      stops being free (from then on a cancellation costs the visit). The
      cutoff is the package's, else the box's, else `default_cutoff_minutes/0`.

  A package sets it explicitly with `booking.wod_visibility` (`always`,
  `after_free_cancellation`); `auto` (the default) picks from the visits.
  No package at all (a box without finance) keeps everything open, as the
  closed-access rule does (ADR-551).

  Revocation: a member who cancels, is removed by staff, or is marked absent
  loses the WOD. A class the box cancels for everyone does not take it away:
  everyone who held a place when it was cancelled gets it (ANR pick 11B).

  The WOD's name and type are never locked (they are needed to choose a WOD
  in a class with several); only its content is. Staff are never gated.
  """

  @type mode :: :always | :after_free_cancellation
  @type state :: :open | {:locked, DateTime.t() | nil} | :revoked

  @modes ~w(auto always after_free_cancellation)
  @revoking_marks ~w(missed cancelled late_cancel no_show)
  @holding_statuses [:approved]

  @doc "Palee's own cutoff when neither the package nor the box sets one."
  def default_cutoff_minutes, do: 30

  @doc "The values a package may store in `booking.wod_visibility`."
  def modes, do: @modes

  @doc """
  The mode of a package from its setting and its class-visit allowance:
  `limit` is the class-visit limit (`:unlimited`, an integer, or nil when
  the package has no class visits).
  """
  @spec mode(String.t() | nil, :unlimited | integer() | nil) :: mode()
  def mode("always", _limit), do: :always
  def mode("after_free_cancellation", _limit), do: :after_free_cancellation
  def mode(_auto, :unlimited), do: :always
  def mode(_auto, nil), do: :always
  def mode(_auto, _limited), do: :after_free_cancellation

  @doc "The mode of a member with no package (a box without finance): open."
  def no_package_mode, do: :always

  @doc """
  The moment the exercises open for a member who holds a place: when free
  cancellation ends (`cutoff_minutes` before the start, Palee's 30′ when nil).
  """
  @spec opens_at(DateTime.t(), integer() | nil) :: DateTime.t()
  def opens_at(%DateTime{} = scheduled_at, cutoff_minutes) do
    minutes = if is_integer(cutoff_minutes), do: cutoff_minutes, else: default_cutoff_minutes()
    DateTime.add(scheduled_at, -minutes * 60, :second)
  end

  @doc """
  Whether a member sees the content of one class's WOD at `now`.

  `facts`:
    * `:mode` - the member's mode for the class's day (`mode/2`)
    * `:opens_at` - `opens_at/2` for this member and class
    * `:booking_status` - their booking's status, or nil with no booking
    * `:released_by_class_cancel` - their place was released because the
      box cancelled the class
    * `:attendance` - the staff's mark (`attended`, `missed`, …) or nil
    * `:class_cancelled` - the box cancelled the class for everyone
  """
  @spec class_state(map(), DateTime.t()) :: state()
  def class_state(facts, %DateTime{} = now) do
    cond do
      Map.get(facts, :released_by_class_cancel) == true -> :open
      facts.mode == :always -> :open
      Map.get(facts, :attendance) in @revoking_marks -> :revoked
      cancelled_own_place?(facts) -> :revoked
      not holds_place?(facts) -> {:locked, nil}
      DateTime.compare(now, facts.opens_at) == :lt -> {:locked, facts.opens_at}
      true -> :open
    end
  end

  @doc """
  Whether the class belongs in the member's WOD archive: a place they held
  and did not lose (the archive is a record of their classes, so an open
  WOD of a class they never booked is not filed there, ANR pick 7α).
  """
  @spec archived?(map(), DateTime.t()) :: boolean()
  def archived?(facts, %DateTime{} = now) do
    cond do
      Map.get(facts, :released_by_class_cancel) == true -> true
      Map.get(facts, :attendance) in @revoking_marks -> false
      not holds_place?(facts) -> false
      true -> class_state(facts, now) != :revoked
    end
  end

  @doc "Whether a state lets the member read the WOD's content."
  def open?(:open), do: true
  def open?(_state), do: false

  defp holds_place?(facts), do: Map.get(facts, :booking_status) in @holding_statuses

  defp cancelled_own_place?(facts),
    do: Map.get(facts, :booking_status) in [:cancelled, :rejected]
end
