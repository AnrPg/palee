defmodule Palee.Scheduling.Domain.ClassMoments do
  @moduledoc """
  «Πριν & μετά το τμήμα» (ADR-850, ANR picks 2026-11-30), pure rules.

    * **Before** (`:before`): 5′ before an approved member seat's class
      starts, only if the person has no attendance mark for it yet («Θες να
      κάνεις check-in;», with «Check-in» and «Αργώ λίγο»).
    * **After** (`:after`): 15′ after the class ends, with or without a
      check-in, unless the staff marked them as not there (any of the marks
      that also stop logging the class) or the person already answered or
      logged the class. It never changes the attendance.

  A sweep runs every minute and looks at the moments of the last three
  minutes, so one missed run still sends; the notification's dedupe key (person,
  class, moment, start) makes overlapping sweeps and retries harmless and a
  class moved to another time owes new ones.
  """

  @before_minutes 5
  @after_minutes 15
  # The sweep runs every minute; each looks this far back, so one missed run
  # still sends, while a seat is weighed at most a few times.
  @catch_up_minutes 3
  @not_there ~w(missed cancelled late_cancel no_show)

  # Three openings for «5′ πριν» (ANR pick 1C: the motivation first); each
  # seat keeps one, the same on every retry.
  @openings 3

  def before_minutes, do: @before_minutes
  def after_minutes, do: @after_minutes

  @doc """
  The window of class edges a sweep at `now` looks at, for `moment`: the
  start (`:before`) or the end (`:after`) of the classes, as `{edge, from,
  to}` with `from` exclusive.
  """
  def window(:before, %DateTime{} = now) do
    to = DateTime.add(now, @before_minutes, :minute)
    {:start, DateTime.add(to, -@catch_up_minutes, :minute), to}
  end

  def window(:after, %DateTime{} = now) do
    to = DateTime.add(now, -@after_minutes, :minute)
    {:end, DateTime.add(to, -@catch_up_minutes, :minute), to}
  end

  @doc """
  Whether a seat is owed `moment`, from the person's attendance mark for the
  class (`nil` when none) and, after the class, whether they already
  answered or logged it. A «before» is never sent once the class started.
  """
  def due?(:before, seat, attendance_status, _answered?, %DateTime{} = now),
    do: is_nil(attendance_status) and DateTime.compare(now, seat.scheduled_at) == :lt

  def due?(:after, _seat, attendance_status, answered?, _now),
    do: to_string(attendance_status) not in @not_there and not answered?

  @doc "Whether the person was marked as there (an «after» then says «Μπράβο που ήρθες»)."
  def checked_in?(attendance_status), do: to_string(attendance_status) == "attended"

  @doc "The dedupe key of one moment of one seat; a moved class owes new ones."
  def dedupe_key(moment, seat) do
    "class_#{moment}:#{seat.scheduled_class_id}:#{seat.user_id}:" <>
      Integer.to_string(DateTime.to_unix(seat.scheduled_at))
  end

  @doc "Which of the openings of «5′ πριν» this seat gets (0-based), stable per seat."
  def opening(seat), do: :erlang.phash2({seat.scheduled_class_id, seat.user_id}, @openings)

  @doc "When the class ends."
  def ends_at(%{scheduled_at: %DateTime{} = at} = seat),
    do: DateTime.add(at, (Map.get(seat, :duration_minutes) || 60) * 60, :second)

  @doc """
  How long a moment's buttons work: «Check-in» and «Αργώ λίγο» until the
  class ends; the «Πώς πήγε;» answer for a day.
  """
  def action_max_age_seconds(:before, seat, %DateTime{} = now),
    do: max(DateTime.diff(ends_at(seat), now), 60)

  def action_max_age_seconds(:after, _seat, _now), do: 24 * 3600

  @doc "The actions each moment's buttons may ask for."
  def actions(:before), do: ~w(check_in late)
  def actions(:after), do: ~w(feel)
end
