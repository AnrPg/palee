defmodule Palee.Mentions.Domain.PolicyTest do
  use ExUnit.Case, async: true

  alias Palee.Mentions.Domain.{Policy, Token}

  @author "11111111-1111-4111-8111-111111111111"
  @maria "22222222-2222-4222-8222-222222222222"
  @nikos "33333333-3333-4333-8333-333333333333"

  defp facts(overrides \\ %{}) do
    Map.merge(
      %{
        source_kind: "club_post",
        author_id: @author,
        limit: 10,
        admitting: MapSet.new([@maria]),
        known: MapSet.new([@maria, @nikos]),
        may_all?: false,
        all_today: 0,
        all_daily_limit: 3
      },
      overrides
    )
  end

  defp tokens(text), do: Token.parse(text)

  test "a person who admits the author may be tagged" do
    all = tokens("@[u:#{@maria}]")
    assert Policy.check(all, all, facts()) == :ok
  end

  test "someone blocked either way, or whose setting refuses, may not" do
    all = tokens("@[u:#{@nikos}]")
    assert Policy.check(all, all, facts()) == {:error, :mention_not_allowed}
  end

  test "an unknown account is refused" do
    all = tokens("@[u:44444444-4444-4444-8444-444444444444]")
    assert Policy.check(all, all, facts()) == {:error, :mention_target_not_found}
  end

  test "tagging yourself is fine" do
    all = tokens("@[u:#{@author}]")
    assert Policy.check(all, all, facts(%{known: MapSet.new([@author])})) == :ok
  end

  test "only new tokens are checked: a tag kept from before stays" do
    all = tokens("@[u:#{@nikos}] @[u:#{@maria}]")
    added = tokens("@[u:#{@maria}]")
    assert Policy.check(all, added, facts()) == :ok
  end

  test "the Palee team's limit counts every tag in the text" do
    all = tokens("@[u:#{@maria}] @[coaches]")
    assert Policy.check(all, all, facts(%{limit: 1})) == {:error, :too_many_mentions}
  end

  test "group tags: only those the field takes, @all only with the right and within the day's limit" do
    profile = facts(%{source_kind: "profile_post"})
    coaches = tokens("@[coaches]")
    all = tokens("@[all]")

    assert Policy.check(coaches, coaches, profile) == {:error, :mention_special_not_allowed}
    assert Policy.check(coaches, coaches, facts()) == :ok
    assert Policy.check(all, all, facts()) == {:error, :mention_all_not_allowed}
    assert Policy.check(all, all, facts(%{may_all?: true})) == :ok

    assert Policy.check(all, all, facts(%{may_all?: true, all_today: 3})) ==
             {:error, :mention_all_daily_limit}
  end

  test "@class only for a class the author may speak to" do
    class_id = "55555555-5555-4555-8555-555555555555"
    class = tokens("@[class:#{class_id}]")

    assert Policy.check(class, class, facts()) == {:error, :mention_special_not_allowed}
    assert Policy.check(class, class, facts(%{classes: MapSet.new([class_id])})) == :ok

    assert Policy.check(
             class,
             class,
             facts(%{source_kind: "event", classes: MapSet.new([class_id])})
           ) ==
             {:error, :mention_special_not_allowed}
  end

  test "staff notes take @staff, club posts don't" do
    staff = tokens("@[staff]")
    assert Policy.check(staff, staff, facts(%{source_kind: "staff_note"})) == :ok
    assert Policy.check(staff, staff, facts()) == {:error, :mention_special_not_allowed}
  end

  test "recipients leave out the author and whoever does not admit them" do
    assert Policy.recipients([@author, @maria, @nikos, @maria], facts()) == [@maria]
  end

  test "an @all inside the quiet hours goes without a push" do
    now = ~U[2026-12-04 12:00:00Z]
    assert Policy.push_for_all?(nil, now)
    refute Policy.push_for_all?(~U[2026-12-04 07:00:00Z], now)
    assert Policy.push_for_all?(~U[2026-12-04 06:00:00Z], now)
  end

  test "the hourly limit" do
    refute Policy.over_hourly_limit?(29, 30)
    assert Policy.over_hourly_limit?(30, 30)
  end
end
