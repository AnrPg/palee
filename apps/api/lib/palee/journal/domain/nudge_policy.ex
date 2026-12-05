defmodule Palee.Journal.Domain.NudgePolicy do
  @moduledoc """
  ADR-1000: when Palee asks a person to write in their Journal or share in
  the Feed, and with which words. Pure: the caller brings the facts, all
  dates are the person's local days.

  Push (ANR picks 2026-12-03):

    * nothing when «Υπενθυμίσεις Journal» is `never`, when the person wrote
      or posted today, or when a push went out today or yesterday;
    * week one (days 1, 3 and 6 after sign-up): at most three;
    * then at most two a week (`few`, the default) or four (`often`), only
      after a quiet day or two;
    * seven days without Journal or Feed: one push on day 7 and one on
      day 14, then silence until they come back. No guilt in any of them;
    * a random minute inside a personal window: 17:00–21:30 at first, after
      two weeks around the hours the person is usually active;
    * 19 templates, none repeated to the same person within 14 days.

  Feed card (one slot a day, never a pop-up): after a class (6 hours),
  after a PR (shared in one tap), «Πες γεια» for a new account that has not
  posted yet, and the first open of the day. ✕ snoozes that kind for 3 days.
  """

  @frequencies ~w(often few never)
  @default_frequency "few"
  @weekly_cap %{"often" => 4, "few" => 2, "never" => 0}
  @min_quiet_days %{"often" => 1, "few" => 2}
  @first_week_days [1, 3, 6]
  @silence_days [7, 14]
  @default_window {17 * 60, 21 * 60 + 30}
  @learn_bounds {9 * 60, 21 * 60 + 30}
  @learn_after_days 14
  @learn_min_samples 5
  @no_repeat_days 14
  @card_snooze_days 3
  @hello_days 14
  @class_card_hours 6
  @wod_recent_days 7

  @templates %{
    "first_week" => ~w(first_1 first_3 first_6),
    "regular" => ~w(
      reg_day reg_hard reg_feel reg_goal reg_small reg_wod reg_sleep reg_proud reg_line
      reg_tomorrow
    ),
    "social" => ~w(social_many social_one),
    "silence_7" => ~w(quiet7_week quiet7_back),
    "silence_14" => ~w(quiet14_month quiet14_fresh)
  }
  @day_questions ~w(day_feel day_sleep day_goal day_body day_win day_grateful day_plan)
  @morning_questions ~w(day_sleep)
  @evening_questions ~w(day_win day_grateful day_plan)

  @card_kinds ~w(class pr hello day)
  @push_kinds ~w(first_week regular silence_7 silence_14 recap)

  def frequencies, do: @frequencies
  def default_frequency, do: @default_frequency
  def card_kinds, do: @card_kinds
  def push_kinds, do: @push_kinds
  def card_snooze_days, do: @card_snooze_days
  def class_card_hours, do: @class_card_hours
  def all_templates, do: @templates |> Map.values() |> List.flatten() |> Kernel.++(["recap"])
  def day_questions, do: @day_questions

  @type push_facts :: %{
          required(:today) => Date.t(),
          required(:signup_on) => Date.t(),
          required(:frequency) => String.t(),
          required(:last_active_on) => Date.t() | nil,
          required(:pushes) => [%{local_date: Date.t(), kind: String.t()}],
          optional(:last_workout_on) => Date.t() | nil
        }

  @doc """
  Which push, if any, the person is owed on `facts.today`: `{:ok, kind}` or
  `:skip`. `last_active_on` is the last local day with a Journal entry or a
  post (nil: none in the lookback).
  """
  @spec push_kind(push_facts()) :: {:ok, String.t()} | :skip
  def push_kind(%{frequency: "never"}), do: :skip

  def push_kind(%{today: today} = facts) do
    age = Date.diff(today, facts.signup_on)
    quiet = Date.diff(today, facts.last_active_on || facts.signup_on)

    cond do
      facts.last_active_on == today -> :skip
      sent_on?(facts.pushes, today) or sent_on?(facts.pushes, Date.add(today, -1)) -> :skip
      age < 1 -> :skip
      age <= 6 -> if age in @first_week_days, do: {:ok, "first_week"}, else: :skip
      quiet in @silence_days -> {:ok, "silence_#{quiet}"}
      quiet >= 7 -> :skip
      quiet < Map.fetch!(@min_quiet_days, facts.frequency) -> :skip
      week_count(facts.pushes, today) >= Map.fetch!(@weekly_cap, facts.frequency) -> :skip
      true -> {:ok, "regular"}
    end
  end

  @doc "Sunday evening's «Η εβδομάδα σου»: only after a week with at least one entry."
  def recap?(%{frequency: "never"}, _entries_this_week), do: false

  def recap?(%{today: today}, entries_this_week),
    do: Date.day_of_week(today) == 7 and entries_this_week > 0

  @doc """
  The template of a push: day-specific in week one, a friend's name when
  the person follows someone who posted lately, and otherwise the least
  recently used of the kind, never one sent within 14 days if another is
  left.
  """
  def template(kind, facts, opts \\ [])

  def template("first_week", %{today: today, signup_on: signup_on}, _opts),
    do: "first_#{Date.diff(today, signup_on)}"

  def template("recap", _facts, _opts), do: "recap"

  def template("regular", facts, opts) do
    names = Keyword.get(opts, :names, [])
    recent = recent_templates(facts.pushes, facts.today, @no_repeat_days)
    social_lately? = Enum.any?(@templates["social"], &MapSet.member?(recent, &1))

    cond do
      names == [] or social_lately? -> pick(regular_templates(facts), facts, opts)
      match?([_one], names) -> "social_one"
      true -> "social_many"
    end
  end

  def template(kind, facts, opts), do: pick(Map.fetch!(@templates, kind), facts, opts)

  # ADR-1050: «Θυμάσαι το τελευταίο σου WOD;» only after a workout in the
  # last 7 days (a check-in, a log or a finished run).
  defp regular_templates(facts) do
    case Map.get(facts, :last_workout_on) do
      %Date{} = day ->
        if Date.diff(facts.today, day) < @wod_recent_days,
          do: @templates["regular"],
          else: @templates["regular"] -- ["reg_wod"]

      _none ->
        @templates["regular"] -- ["reg_wod"]
    end
  end

  defp pick(candidates, facts, opts) do
    seed = Keyword.get(opts, :seed, "")
    recent = recent_templates(facts.pushes, facts.today, @no_repeat_days)
    fresh = Enum.reject(candidates, &MapSet.member?(recent, &1))

    case fresh do
      [] -> least_recent(candidates, facts.pushes)
      list -> Enum.at(list, :erlang.phash2({seed, facts.today}, length(list)))
    end
  end

  defp least_recent(candidates, pushes) do
    last_sent = Map.new(pushes, &{Map.get(&1, :template), &1.local_date})

    Enum.min_by(candidates, &Map.get(last_sent, &1, ~D[0000-01-01]), Date)
  end

  defp recent_templates(pushes, today, days) do
    for push <- pushes,
        Date.diff(today, push.local_date) < days,
        template = Map.get(push, :template),
        is_binary(template),
        into: MapSet.new(),
        do: template
  end

  defp sent_on?(pushes, date), do: Enum.any?(pushes, &(Date.compare(&1.local_date, date) == :eq))

  defp week_count(pushes, today) do
    monday = Date.add(today, 1 - Date.day_of_week(today))

    Enum.count(pushes, fn push ->
      Map.get(push, :kind) != "recap" and Date.compare(push.local_date, monday) != :lt and
        Date.compare(push.local_date, today) != :gt
    end)
  end

  @doc """
  The person's window in minutes of the local day. The default until two
  weeks after sign-up or five active moments in the lookback; then an hour
  before to half an hour after the median minute they are active, kept
  within 09:00–21:30 and at least an hour wide.
  """
  @spec window(non_neg_integer(), [non_neg_integer()]) :: {integer(), integer()}
  def window(age_days, active_minutes)
      when age_days < @learn_after_days or length(active_minutes) < @learn_min_samples,
      do: @default_window

  def window(_age_days, active_minutes) do
    {low, high} = @learn_bounds
    median = median(active_minutes)
    from = max(low, median - 60)
    to = min(high, median + 30)

    if to - from >= 60, do: {from, to}, else: widen(from, to, low, high)
  end

  defp widen(from, _to, _low, high) when from + 60 <= high, do: {from, from + 60}
  defp widen(_from, _to, _low, high), do: {high - 60, high}

  defp median(values) do
    sorted = Enum.sort(values)
    Enum.at(sorted, div(length(sorted), 2))
  end

  @doc "A minute inside `window`, the same for the same person and day (retries keep it)."
  def send_minute(user_id, %Date{} = day, {from, to}),
    do: from + :erlang.phash2({user_id, day}, max(to - from, 1))

  @doc "The dedupe key of a person's push of the day."
  def dedupe_key(user_id, %Date{} = day, kind), do: "journal_#{kind}:#{user_id}:#{day}"

  # -- Feed card ---------------------------------------------------------------

  @type card_facts :: %{
          required(:today) => Date.t(),
          required(:age_days) => integer(),
          required(:active_today?) => boolean(),
          required(:posted?) => boolean(),
          required(:class) => map() | nil,
          required(:pr) => map() | nil,
          required(:cards) => [%{local_date: Date.t(), kind: String.t(), dismissed_at: term()}]
        }

  @doc """
  The Feed card the person sees now, or nil. One slot a day: once ✕ it
  stays closed until tomorrow, and a kind closed within 3 days stays away.
  A class or a PR may take today's slot over from a quieter card.
  """
  @spec card(card_facts()) :: {String.t(), map()} | nil
  def card(%{today: today, cards: cards} = facts) do
    today_card = Enum.find(cards, &(Date.compare(&1.local_date, today) == :eq))
    snoozed = snoozed(cards, today)

    if today_card && today_card.dismissed_at,
      do: nil,
      else: facts |> candidates() |> Enum.find(&(not MapSet.member?(snoozed, elem(&1, 0))))
  end

  defp candidates(facts) do
    [
      facts.class && {"class", facts.class},
      facts.pr && {"pr", facts.pr},
      not facts.posted? and facts.age_days <= @hello_days and {"hello", %{}},
      not facts.active_today? and {"day", %{}}
    ]
    |> Enum.filter(& &1)
  end

  defp snoozed(cards, today) do
    for card <- cards,
        card.dismissed_at,
        Date.diff(today, card.local_date) < @card_snooze_days,
        into: MapSet.new(),
        do: card.kind
  end

  # ADR-1050 (ANR 2026-12-05): a question fits its hour. Sleep only in the
  # morning, the evening ones only from 17:00; after midnight (and between
  # noon and 17:00) only those that fit any hour.
  @doc "Whether the «day» question fits the person's local `hour` (0–23)."
  def day_question_fits?(question, hour) when question in @morning_questions, do: hour in 5..11
  def day_question_fits?(question, hour) when question in @evening_questions, do: hour >= 17
  def day_question_fits?(_question, _hour), do: true

  @doc """
  Today's question of the «day» card, rotating so no two days in a row ask
  the same, among those that fit the person's local `hour`.
  """
  def day_question(cards, %Date{} = today, seed, hour) do
    used =
      for card <- cards,
          card.kind == "day",
          Date.diff(today, card.local_date) in 1..(length(@day_questions) - 1),
          template = Map.get(card, :template),
          into: MapSet.new(),
          do: template

    fitting = Enum.filter(@day_questions, &day_question_fits?(&1, hour))
    fresh = Enum.reject(fitting, &MapSet.member?(used, &1))
    list = if fresh == [], do: fitting, else: fresh
    Enum.at(list, :erlang.phash2({seed, today}, length(list)))
  end
end
