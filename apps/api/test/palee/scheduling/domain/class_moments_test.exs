defmodule Palee.Scheduling.Domain.ClassMomentsTest do
  use ExUnit.Case, async: true

  alias Palee.Scheduling.Domain.ClassMoments

  @start ~U[2026-11-30 18:00:00Z]
  @seat %{scheduled_class_id: "slot", user_id: "user", scheduled_at: @start, duration_minutes: 60}

  test "the windows look three minutes back from 5′ before the start and 15′ after the end" do
    assert {:start, ~U[2026-11-30 17:59:00Z], ~U[2026-11-30 18:02:00Z]} =
             ClassMoments.window(:before, ~U[2026-11-30 17:57:00Z])

    assert {:end, ~U[2026-11-30 19:13:00Z], ~U[2026-11-30 19:16:00Z]} =
             ClassMoments.window(:after, ~U[2026-11-30 19:31:00Z])
  end

  test "5′ before: only without a mark and before the start" do
    now = ~U[2026-11-30 17:55:00Z]
    assert ClassMoments.due?(:before, @seat, nil, false, now)
    refute ClassMoments.due?(:before, @seat, "attended", false, now)
    refute ClassMoments.due?(:before, @seat, nil, false, @start)
  end

  test "15′ after: with or without check-in, never after «Δεν ήρθε» or an answer" do
    assert ClassMoments.due?(:after, @seat, nil, false, @start)
    assert ClassMoments.due?(:after, @seat, :attended, false, @start)
    refute ClassMoments.due?(:after, @seat, nil, true, @start)

    for status <- ~w(missed cancelled late_cancel no_show)a,
        do: refute(ClassMoments.due?(:after, @seat, status, false, @start))

    assert ClassMoments.checked_in?(:attended)
    refute ClassMoments.checked_in?(nil)
  end

  test "dedupe keys change when the class moves; openings are stable" do
    moved = %{@seat | scheduled_at: DateTime.add(@start, 3600)}
    refute ClassMoments.dedupe_key(:before, @seat) == ClassMoments.dedupe_key(:before, moved)
    refute ClassMoments.dedupe_key(:before, @seat) == ClassMoments.dedupe_key(:after, @seat)
    assert ClassMoments.opening(@seat) == ClassMoments.opening(moved)
    assert ClassMoments.opening(@seat) in 0..2
  end

  test "buttons before work until the class ends, after for a day" do
    assert ClassMoments.action_max_age_seconds(:before, @seat, ~U[2026-11-30 17:55:00Z]) ==
             65 * 60

    assert ClassMoments.action_max_age_seconds(:before, @seat, ~U[2026-11-30 20:00:00Z]) == 60
    assert ClassMoments.action_max_age_seconds(:after, @seat, @start) == 86_400
  end
end
