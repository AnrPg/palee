defmodule Palee.Application.JournalNudges do
  @moduledoc """
  ADR-1000: Journal and Feed up front. What `Journal.Domain.NudgePolicy`
  decides, applied:

    * `plan/1` (hourly): for every person whose local clock reads 08:00, the
      push they are owed today (week one, two or four a week, day 7 and 14
      of silence, Sunday's «Η εβδομάδα σου») is scheduled at a minute of
      their window;
    * `send/3` (that job): checks again, records the push (one a day) and
      sends it. Writing or posting meanwhile cancels it;
    * `card/2` and `dismiss_card/2`: the Feed card;
    * `summary/2`: the weekly streak with its pass, this week's recap and
      «Πριν ένα μήνα / ένα χρόνο»;
    * `frequency/1` and `put_frequency/2`: «Υπενθυμίσεις Journal».

  Activity is the person's Journal entries and posts across every box, read
  in their own session.
  """

  require Logger

  alias Palee.{Journal, Notifications}
  alias Palee.Identity.UserStore
  alias Palee.Journal.Domain.{NudgePolicy, WeeklyStreak}
  alias Palee.Journal.{NudgeScheduler, NudgeStore}
  alias Palee.Organizations.OrganizationStore
  alias Palee.Pantheon.PRStore
  alias Palee.TimeZones.ZonedTime

  @plan_hour 8
  @batch 500
  @lookback_days 35
  @activity_limit 500
  @streak_weeks 26
  @streak_limit 3000
  @recap_minute 20 * 60 + 30
  @journal_sources ~w(note check_in training_log execution wellness craving)
  @active_sources @journal_sources ++ ["post"]
  @workout_sources ~w(training_log execution)

  # -- Pushes ----------------------------------------------------------------

  @doc "Schedules today's push of everyone whose local hour is 08 at `now`."
  def plan(now \\ DateTime.utc_now()), do: plan_page(nil, now)

  defp plan_page(after_id, now) do
    case NudgeStore.users_at_local_hour(@plan_hour, now, after_id, @batch) do
      [] ->
        :ok

      users ->
        Enum.each(users, &plan_user(&1, now))
        plan_page(List.last(users).id, now)
    end
  end

  @doc "One person's push of the day, scheduled when owed (public for tests)."
  def plan_user(%{id: user_id} = user, %DateTime{} = now) do
    zone = zone(user.time_zone)
    today = local_date(now, zone)
    facts = NudgeStore.as_user(user_id, fn -> facts(user, zone, today, now) end)

    case kind_today(facts) do
      {:ok, kind} ->
        at = send_at(user_id, kind, today, zone, facts)

        case NudgeScheduler.schedule_push(user_id, today, kind, max_dt(at, now)) do
          :ok -> {:ok, kind, at}
          error -> error
        end

      :skip ->
        :skip
    end
  rescue
    error -> failed("journal nudge plan", user_id, error)
  end

  defp kind_today(facts) do
    if NudgePolicy.recap?(facts, facts.entries_this_week),
      do: {:ok, "recap"},
      else: NudgePolicy.push_kind(facts)
  end

  defp send_at(_user_id, "recap", today, zone, _facts), do: at_minute(today, @recap_minute, zone)

  defp send_at(user_id, _kind, today, zone, facts) do
    window = NudgePolicy.window(Date.diff(today, facts.signup_on), facts.active_minutes)
    at_minute(today, NudgePolicy.send_minute(user_id, today, window), zone)
  end

  @doc """
  The job: checks again at send time, records the push and sends it.
  `:skip` when the person wrote or posted meanwhile, turned reminders off
  or already had today's push.
  """
  def send(user_id, %Date{} = day, kind, now \\ DateTime.utc_now()) do
    with %{} = user <- UserStore.get_by_id(user_id),
         zone = zone(user.time_zone),
         {:ok, payload} <-
           NudgeStore.as_user(user_id, fn -> prepare(user, zone, day, kind, now) end) do
      type = if kind == "recap", do: :journal_weekly_recap, else: :journal_nudge
      Notifications.dispatch_event(type, payload)
    else
      nil -> :skip
      :skip -> :skip
      {:error, :already_sent} -> :skip
      error -> error
    end
  end

  defp prepare(user, zone, day, kind, now) do
    facts = facts(user, zone, day, now)

    cond do
      facts.frequency == "never" -> :skip
      kind != "recap" and facts.last_active_on == day -> :skip
      true -> record_and_build(user, zone, facts, day, kind, now)
    end
  end

  defp record_and_build(user, zone, facts, day, kind, now) do
    names =
      if kind == "regular",
        do: NudgeStore.recent_poster_names(user.id, DateTime.add(now, -2 * 86_400), 2),
        else: []

    template = NudgePolicy.template(kind, facts, names: names, seed: user.id)

    with {:ok, _push} <-
           NudgeStore.record_push(%{
             user_id: user.id,
             kind: kind,
             template: template,
             local_date: day
           }) do
      {:ok,
       %{
         user_id: user.id,
         kind: kind,
         template: template,
         names: names,
         workouts: facts.workouts_this_week,
         entries: facts.entries_this_week,
         streak: if(kind == "recap", do: streak_weeks(zone, day, now)),
         dedupe_key: NudgePolicy.dedupe_key(user.id, day, kind),
         url: if(kind == "recap", do: "/journal?recap=week", else: "/journal?write=1")
       }}
    end
  end

  defp streak_weeks(zone, day, now) do
    since = DateTime.add(now, -@streak_weeks * 7 * 86_400)

    since
    |> NudgeStore.activity(@streak_limit)
    |> journal_days(zone)
    |> WeeklyStreak.call(day)
    |> Map.fetch!(:weeks)
  end

  # Facts of one person, inside their session.
  defp facts(user, zone, today, now) do
    activity = NudgeStore.activity(DateTime.add(now, -@lookback_days * 86_400), @activity_limit)
    monday = Date.add(today, 1 - Date.day_of_week(today))

    active_days =
      for %{source: source, at: at} <- activity,
          source in @active_sources,
          do: local_date(at, zone)

    this_week =
      Enum.filter(activity, fn %{at: at} -> Date.compare(local_date(at, zone), monday) != :lt end)

    %{
      today: today,
      signup_on: local_date(utc(user.inserted_at), zone),
      frequency: NudgeStore.frequency_in_session(user.id),
      last_active_on: Enum.max(active_days, Date, fn -> nil end),
      pushes:
        user.id
        |> NudgeStore.list_nudges(Date.add(today, -@lookback_days))
        |> Enum.filter(&(&1.channel == "push")),
      active_minutes:
        for(
          %{source: source, at: at} <- activity,
          source in @active_sources,
          Date.diff(today, local_date(at, zone)) <= 30,
          do: minute_of_day(at, zone)
        ),
      last_workout_on:
        activity
        |> Enum.filter(&(&1.source in ["check_in" | @workout_sources]))
        |> Enum.map(&local_date(&1.at, zone))
        |> Enum.max(Date, fn -> nil end),
      entries_this_week: Enum.count(this_week, &(&1.source in @journal_sources)),
      workouts_this_week: Enum.count(this_week, &(&1.source in @workout_sources))
    }
  end

  # -- Feed card ---------------------------------------------------------------

  @doc """
  The Feed card the person sees now (nil for none): `%{kind, template, …}`.
  Today's slot is recorded, so it stays the same card all day.
  """
  def card(%{user_id: user_id, account: account}, now \\ DateTime.utc_now()) do
    zone = zone(account.time_zone)
    today = local_date(now, zone)
    class = class_candidate(user_id, now)
    pr = pr_candidate(user_id, now)

    NudgeStore.as_user(user_id, fn ->
      activity = NudgeStore.activity(DateTime.add(now, -@lookback_days * 86_400), @activity_limit)
      cards = user_id |> NudgeStore.list_nudges(Date.add(today, -7)) |> cards_only()

      facts = %{
        today: today,
        age_days: Date.diff(today, local_date(utc(account.inserted_at), zone)),
        active_today?:
          Enum.any?(
            activity,
            &(&1.source in @active_sources and local_date(&1.at, zone) == today)
          ),
        posted?: Enum.any?(activity, &(&1.source == "post")) or NudgeStore.post_count() > 0,
        class: class && unless_logged(class, activity),
        pr: pr,
        cards: cards
      }

      case NudgePolicy.card(facts) do
        nil ->
          {:ok, nil}

        {kind, data} ->
          hour = DateTime.shift_zone!(now, zone).hour
          template = card_template(kind, cards, today, user_id, hour)
          :ok = NudgeStore.put_card(user_id, today, kind, template)
          {:ok, Map.merge(%{kind: kind, template: template}, data)}
      end
    end)
  end

  @doc "✕ on the Feed card: today's slot closes and its kind waits 3 days."
  def dismiss_card(%{user_id: user_id, account: account}, now \\ DateTime.utc_now()) do
    today = local_date(now, zone(account.time_zone))
    NudgeStore.as_user(user_id, fn -> NudgeStore.dismiss_card(user_id, today, now) end)
  end

  defp cards_only(nudges), do: Enum.filter(nudges, &(&1.channel == "card"))

  # Today's question stays all day while it fits the hour; a morning one
  # seen again in the evening gives way to one that fits (ADR-1050).
  defp card_template("day", cards, today, seed, hour) do
    case Enum.find(cards, &(&1.kind == "day" and &1.local_date == today)) do
      %{template: template} when is_binary(template) ->
        if NudgePolicy.day_question_fits?(template, hour),
          do: template,
          else: NudgePolicy.day_question(cards, today, seed, hour)

      _none ->
        NudgePolicy.day_question(cards, today, seed, hour)
    end
  end

  defp card_template(_kind, _cards, _today, _seed, _hour), do: nil

  # «Πώς πήγε;» was sent within 6 hours and the person has not answered it.
  defp class_candidate(user_id, now) do
    since = DateTime.add(now, -NudgePolicy.class_card_hours() * 3600)

    user_id
    |> Notifications.recent_of_type(:class_how_did_it_go, since)
    |> Enum.find_value(fn notification ->
      payload = notification.payload || %{}
      class_id = payload["scheduled_class_id"]

      if is_binary(class_id) and not felt?(user_id, class_id) do
        %{
          scheduled_class_id: class_id,
          class_name: payload["class_name"],
          checked_in: payload["checked_in"] in [true, "true"],
          organization_slug: slug(payload["organization_id"]),
          asked_at: utc(notification.inserted_at)
        }
      end
    end)
  end

  defp felt?(user_id, class_id),
    do:
      Journal.with_context(%{user_id: user_id}, fn ->
        Journal.get_class_feel(user_id, class_id)
      end) != nil

  # A log, a finished WOD or a note after the question answers it too.
  defp unless_logged(class, activity) do
    logged? =
      Enum.any?(activity, fn %{source: source, at: at} ->
        source in ~w(training_log execution note) and DateTime.compare(at, class.asked_at) != :lt
      end)

    if logged?, do: nil, else: Map.delete(class, :asked_at)
  end

  # A PR from the last two days that is not shared yet.
  defp pr_candidate(user_id, now) do
    since = DateTime.add(now, -2 * 86_400)

    PRStore.with_scope(%{user_id: user_id}, fn -> PRStore.list_user_prs(user_id) end)
    |> Enum.find_value(fn pr ->
      with {:ok, updated_at, _offset} <- DateTime.from_iso8601(pr.updated_at),
           :gt <- DateTime.compare(updated_at, since),
           false <- pr.journal_visibility == "posted" do
        %{pr_id: pr.id, pr_name: pr.name, pr_score: pr.current_score, pr_unit: pr.unit}
      else
        _other -> nil
      end
    end)
  end

  defp slug(organization_id) when is_binary(organization_id) do
    case OrganizationStore.get_organization_by_id(organization_id) do
      %{slug: slug} -> slug
      _missing -> nil
    end
  end

  defp slug(_organization_id), do: nil

  # -- «Η εβδομάδα σου», streak and memories -----------------------------------

  @doc """
  The Journal summary: the weekly streak (3 entries a week, one pass a
  month), this week's numbers (shareable) and the notes written one month
  and one year ago.
  """
  def summary(%{user_id: user_id, account: account}, now \\ DateTime.utc_now()) do
    zone = zone(account.time_zone)
    today = local_date(now, zone)
    monday = Date.add(today, 1 - Date.day_of_week(today))

    NudgeStore.as_user(user_id, fn ->
      activity =
        NudgeStore.activity(DateTime.add(now, -@streak_weeks * 7 * 86_400), @streak_limit)

      this_week = Enum.filter(activity, &(Date.compare(local_date(&1.at, zone), monday) != :lt))
      count = fn sources -> Enum.count(this_week, &(&1.source in sources)) end

      {:ok,
       %{
         streak: activity |> journal_days(zone) |> WeeklyStreak.call(today),
         week: %{
           starts_on: monday,
           entries: count.(@journal_sources),
           workouts: count.(@workout_sources),
           notes: count.(~w(note)),
           check_ins: count.(~w(check_in)),
           prs: count.(~w(pr)),
           posts: count.(~w(post)),
           active_days:
             this_week
             |> Enum.filter(&(&1.source in @active_sources))
             |> Enum.map(&local_date(&1.at, zone))
             |> Enum.uniq()
             |> length()
         },
         memories: memories(user_id, today, zone)
       }}
    end)
  end

  defp memories(user_id, today, zone) do
    [{"month", shift_months(today, -1)}, {"year", shift_months(today, -12)}]
    |> Enum.flat_map(fn {ago, day} ->
      from = at_minute(day, 0, zone)
      to = at_minute(Date.add(day, 1), 0, zone)

      case NudgeStore.notes_between(user_id, from, to, 1) do
        [note | _rest] -> [%{ago: ago, date: day, note: note}]
        [] -> []
      end
    end)
  end

  defp journal_days(activity, zone),
    do: for(%{source: s, at: at} <- activity, s in @journal_sources, do: local_date(at, zone))

  # -- «Υπενθυμίσεις Journal» --------------------------------------------------

  def frequency(%{user_id: user_id}), do: {:ok, NudgeStore.frequency(user_id)}

  def put_frequency(%{user_id: user_id}, frequency),
    do: NudgeStore.put_frequency(user_id, frequency)

  # -- time ----------------------------------------------------------------------

  defp zone(zone) when is_binary(zone) and zone != "" do
    case DateTime.now(zone) do
      {:ok, _now} -> zone
      {:error, _reason} -> ZonedTime.default_zone()
    end
  end

  defp zone(_zone), do: ZonedTime.default_zone()

  defp local_date(%DateTime{} = at, zone),
    do: at |> DateTime.shift_zone!(zone) |> DateTime.to_date()

  defp minute_of_day(%DateTime{} = at, zone) do
    local = DateTime.shift_zone!(at, zone)
    local.hour * 60 + local.minute
  end

  defp at_minute(%Date{} = day, minute, zone) do
    naive = NaiveDateTime.new!(day, Time.new!(div(minute, 60), rem(minute, 60), 0))

    case DateTime.from_naive(naive, zone) do
      {:ok, at} -> DateTime.shift_zone!(at, "Etc/UTC")
      {:ambiguous, first, _second} -> DateTime.shift_zone!(first, "Etc/UTC")
      {:gap, _before, after_gap} -> DateTime.shift_zone!(after_gap, "Etc/UTC")
    end
  end

  defp shift_months(%Date{} = day, months) do
    total = day.year * 12 + (day.month - 1) + months
    year = div(total, 12)
    month = rem(total, 12) + 1
    Date.new!(year, month, min(day.day, Calendar.ISO.days_in_month(year, month)))
  end

  defp utc(%DateTime{} = at), do: at
  defp utc(%NaiveDateTime{} = at), do: DateTime.from_naive!(at, "Etc/UTC")

  defp max_dt(a, b), do: if(DateTime.compare(a, b) == :lt, do: b, else: a)

  defp failed(what, user_id, error) do
    Logger.error("#{what} #{user_id} failed: #{Exception.message(error)}")
    :error
  end
end
