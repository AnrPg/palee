defmodule Palee.Journal.Domain.NudgePolicyTest do
  use ExUnit.Case, async: true

  alias Palee.Journal.Domain.NudgePolicy

  @signup ~D[2026-12-01]

  defp facts(today, overrides \\ %{}) do
    Map.merge(
      %{today: today, signup_on: @signup, frequency: "few", last_active_on: nil, pushes: []},
      overrides
    )
  end

  defp push(date, kind \\ "regular", template \\ "reg_day"),
    do: %{local_date: date, kind: kind, template: template}

  describe "push_kind/1" do
    test "week one: days 1, 3 and 6 only, and never on the sign-up day" do
      owed =
        for age <- 0..6,
            {:ok, kind} <- [NudgePolicy.push_kind(facts(Date.add(@signup, age)))],
            do: {age, kind}

      assert owed == [{1, "first_week"}, {3, "first_week"}, {6, "first_week"}]
    end

    test "writing or posting today, or a push today or yesterday, skips the day" do
      day = ~D[2026-12-04]
      assert :skip = NudgePolicy.push_kind(facts(day, %{last_active_on: day}))
      assert :skip = NudgePolicy.push_kind(facts(day, %{pushes: [push(~D[2026-12-03])]}))
      assert {:ok, "first_week"} = NudgePolicy.push_kind(facts(day))
    end

    test "«never» never sends" do
      assert :skip = NudgePolicy.push_kind(facts(~D[2026-12-02], %{frequency: "never"}))
    end

    test "after week one: two a week (few) or four (often), after quiet days" do
      monday = ~D[2026-12-14]
      quiet = %{last_active_on: Date.add(monday, -2)}

      assert {:ok, "regular"} = NudgePolicy.push_kind(facts(monday, quiet))

      two = [push(monday), push(Date.add(monday, 2))]
      thursday = Date.add(monday, 4)

      assert :skip =
               NudgePolicy.push_kind(
                 facts(thursday, %{pushes: two, last_active_on: Date.add(thursday, -3)})
               )

      assert {:ok, "regular"} =
               NudgePolicy.push_kind(
                 facts(thursday, %{
                   frequency: "often",
                   pushes: two,
                   last_active_on: Date.add(thursday, -3)
                 })
               )

      # `few` waits for a second quiet day.
      assert :skip =
               NudgePolicy.push_kind(facts(monday, %{last_active_on: Date.add(monday, -1)}))
    end

    test "silence: day 7 and day 14, then nothing until they come back" do
      last = ~D[2026-12-10]

      owed =
        for quiet <- 2..30,
            day = Date.add(last, quiet),
            {:ok, kind} <- [NudgePolicy.push_kind(facts(day, %{last_active_on: last}))],
            kind != "regular",
            do: {quiet, kind}

      assert owed == [{7, "silence_7"}, {14, "silence_14"}]
    end
  end

  describe "template/3" do
    test "rotates without repeating a template within 14 days" do
      today = ~D[2026-12-20]

      {templates, _pushes} =
        Enum.reduce(0..9, {[], []}, fn offset, {acc, pushes} ->
          day = Date.add(today, offset * 2)
          template = NudgePolicy.template("regular", facts(day, %{pushes: pushes}), seed: "u1")
          {[template | acc], [push(day, "regular", template) | pushes]}
        end)

      recent = Enum.take(templates, 7)
      assert length(Enum.uniq(recent)) == 7
    end

    test "names a friend at most once in 14 days" do
      day = ~D[2026-12-20]

      assert "social_one" = NudgePolicy.template("regular", facts(day), names: ["Ελένη"])

      assert "social_many" =
               NudgePolicy.template("regular", facts(day), names: ["Ελένη", "Νίκος"])

      lately = %{pushes: [push(Date.add(day, -5), "regular", "social_one")]}
      refute NudgePolicy.template("regular", facts(day, lately), names: ["Ελένη"]) =~ "social"
    end

    test "«Θυμάσαι το τελευταίο σου WOD;» only after a workout in the last 7 days (ADR-1050)" do
      day = ~D[2026-12-20]

      templates = fn extra ->
        for seed <- 1..60, uniq: true do
          NudgePolicy.template("regular", facts(day, extra), seed: "u#{seed}")
        end
      end

      refute "reg_wod" in templates.(%{})
      refute "reg_wod" in templates.(%{last_workout_on: Date.add(day, -7)})
      assert "reg_wod" in templates.(%{last_workout_on: Date.add(day, -2)})
    end

    test "week one says which day it is" do
      assert "first_3" = NudgePolicy.template("first_week", facts(~D[2026-12-04]))
    end
  end

  describe "window/2 and send_minute/3" do
    test "17:00–21:30 until two weeks and five active moments" do
      assert {1020, 1290} = NudgePolicy.window(3, [600, 610, 620, 630, 640])
      assert {1020, 1290} = NudgePolicy.window(30, [600])
    end

    test "then around the person's usual hour, inside 09:00–21:30" do
      assert {540, 630} = NudgePolicy.window(30, [600, 600, 600, 600, 600])
      assert {1230, 1290} = NudgePolicy.window(30, [1380, 1380, 1380, 1380, 1380])
    end

    test "the minute is inside the window and stable for the day" do
      window = {1020, 1290}
      minute = NudgePolicy.send_minute("u1", ~D[2026-12-20], window)
      assert minute in 1020..1289
      assert minute == NudgePolicy.send_minute("u1", ~D[2026-12-20], window)
    end
  end

  describe "card/1" do
    @today ~D[2026-12-20]

    defp card_facts(overrides),
      do:
        Map.merge(
          %{
            today: @today,
            age_days: 30,
            active_today?: false,
            posted?: true,
            class: nil,
            pr: nil,
            cards: []
          },
          overrides
        )

    test "a class first, then a PR, then «Πες γεια», then the day's question" do
      assert {"class", %{id: 1}} = NudgePolicy.card(card_facts(%{class: %{id: 1}, pr: %{id: 2}}))
      assert {"pr", _pr} = NudgePolicy.card(card_facts(%{pr: %{id: 2}}))
      assert {"hello", _} = NudgePolicy.card(card_facts(%{posted?: false, age_days: 3}))
      assert {"day", _} = NudgePolicy.card(card_facts(%{}))
      assert nil == NudgePolicy.card(card_facts(%{active_today?: true}))
    end

    test "✕ closes today's slot, and the kind stays away for 3 days" do
      closed = %{local_date: @today, kind: "day", dismissed_at: ~U[2026-12-20 08:00:00Z]}
      assert nil == NudgePolicy.card(card_facts(%{cards: [closed], pr: %{id: 2}}))

      yesterday = %{closed | local_date: Date.add(@today, -1)}
      assert nil == NudgePolicy.card(card_facts(%{cards: [yesterday]}))
      assert {"pr", _} = NudgePolicy.card(card_facts(%{cards: [yesterday], pr: %{id: 2}}))

      long_ago = %{closed | local_date: Date.add(@today, -3)}
      assert {"day", _} = NudgePolicy.card(card_facts(%{cards: [long_ago]}))
    end
  end

  describe "day_question/4 (ADR-1050)" do
    test "a question fits its hour: sleep in the morning, the evening ones from 17:00" do
      assert NudgePolicy.day_question_fits?("day_sleep", 8)
      refute NudgePolicy.day_question_fits?("day_sleep", 1)
      refute NudgePolicy.day_question_fits?("day_sleep", 14)
      refute NudgePolicy.day_question_fits?("day_win", 10)
      assert NudgePolicy.day_question_fits?("day_plan", 20)
      assert NudgePolicy.day_question_fits?("day_feel", 1)
    end

    test "after midnight only the questions for any hour are asked" do
      asked =
        for seed <- 1..60, uniq: true, do: NudgePolicy.day_question([], @today, "u#{seed}", 1)

      assert Enum.sort(asked) == ~w(day_body day_feel day_goal)
    end

    test "in the morning sleep can be asked, in the evening the evening ones" do
      morning =
        for seed <- 1..60, uniq: true, do: NudgePolicy.day_question([], @today, "u#{seed}", 8)

      evening =
        for seed <- 1..60, uniq: true, do: NudgePolicy.day_question([], @today, "u#{seed}", 20)

      assert "day_sleep" in morning
      refute "day_win" in morning
      assert "day_win" in evening
      refute "day_sleep" in evening
    end
  end
end
