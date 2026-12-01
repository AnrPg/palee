defmodule Palee.Workouts.Domain.WodRevealTest do
  use ExUnit.Case, async: true

  alias Palee.Workouts.Domain.WodReveal

  @start ~U[2026-12-01 18:00:00Z]
  @opens ~U[2026-12-01 17:30:00Z]

  defp facts(extra),
    do:
      Map.merge(
        %{mode: :after_free_cancellation, opens_at: @opens, booking_status: :approved},
        Map.new(extra)
      )

  describe "mode/2" do
    test "auto follows the class visits: unlimited or none always, counted after free cancellation" do
      assert WodReveal.mode("auto", :unlimited) == :always
      assert WodReveal.mode("auto", nil) == :always
      assert WodReveal.mode("auto", 8) == :after_free_cancellation
      assert WodReveal.mode(nil, 8) == :after_free_cancellation
    end

    test "an explicit setting wins over the visits" do
      assert WodReveal.mode("always", 8) == :always
      assert WodReveal.mode("after_free_cancellation", :unlimited) == :after_free_cancellation
    end
  end

  test "opens_at is the cutoff before the start, Palee's 30 minutes without one" do
    assert WodReveal.opens_at(@start, nil) == @opens
    assert WodReveal.opens_at(@start, 120) == ~U[2026-12-01 16:00:00Z]
  end

  describe "class_state/2" do
    test "always mode is open, booked or not" do
      assert WodReveal.class_state(%{mode: :always, opens_at: @opens}, @start) == :open
    end

    test "a place opens it when free cancellation ends" do
      assert WodReveal.class_state(facts([]), ~U[2026-12-01 17:00:00Z]) == {:locked, @opens}
      assert WodReveal.class_state(facts([]), @opens) == :open
    end

    test "no place, or a pending request, stays locked without a time" do
      assert WodReveal.class_state(facts(booking_status: nil), @start) == {:locked, nil}
      assert WodReveal.class_state(facts(booking_status: :pending), @start) == {:locked, nil}
    end

    test "a staff absence mark revokes it; a missing check-in does not" do
      assert WodReveal.class_state(facts(attendance: "no_show"), @start) == :revoked
      assert WodReveal.class_state(facts(attendance: nil), @start) == :open
    end

    test "a class the box cancelled for everyone keeps it open" do
      assert WodReveal.class_state(
               facts(booking_status: nil, released_by_class_cancel: true),
               @start
             ) == :open
    end
  end

  describe "archived?/2" do
    test "a held place belongs in the archive, even before it opens" do
      assert WodReveal.archived?(facts([]), ~U[2026-12-01 10:00:00Z])
    end

    test "no place, or an absence mark, does not (also with always)" do
      refute WodReveal.archived?(%{mode: :always, opens_at: @opens, booking_status: nil}, @start)
      refute WodReveal.archived?(facts(attendance: "missed"), @start)
    end

    test "a released place does" do
      assert WodReveal.archived?(
               facts(booking_status: nil, released_by_class_cancel: true),
               @start
             )
    end
  end
end
