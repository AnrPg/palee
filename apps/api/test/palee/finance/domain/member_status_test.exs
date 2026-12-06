defmodule Palee.Finance.Domain.MemberStatusTest do
  # ADR-274: the status staff see, worked out from subscriptions and charges.
  use ExUnit.Case, async: true

  alias Palee.Finance.Domain.{MemberStatus, OpenCharges, ValueOverride}

  @today ~D[2026-10-29]

  defp subscription(overrides \\ %{}) do
    Map.merge(
      %{
        status: "active",
        starts_on: ~D[2026-10-01],
        ends_on: nil,
        price_cents_snapshot: 5000,
        package_type: "membership",
        renews?: true,
        period_last_day: ~D[2026-10-31]
      },
      overrides
    )
  end

  defp facts(overrides) do
    Map.merge(
      %{
        today: @today,
        subscriptions: [subscription()],
        entitlement: %{status: "active", source: "membership_package"},
        grace_days: 3
      },
      overrides
    )
  end

  defp derive(overrides \\ %{}), do: MemberStatus.derive(facts(overrides))

  test "ADR-660: a removed last package reads «Χωρίς πακέτο» and gives no access" do
    removed = subscription(%{status: "cancelled", ends_on: ~D[2026-11-28], removed_on: @today})

    assert %{status: "no_package", lifecycle: "expired"} =
             derive(%{subscriptions: [removed]})

    # An older package that ended before the removal does not change that.
    old = subscription(%{starts_on: ~D[2026-08-01], ends_on: ~D[2026-08-31]})

    assert %{status: "no_package", lifecycle: "expired"} =
             derive(%{subscriptions: [old, removed]})

    # Another package still running decides the status.
    assert %{status: "active", lifecycle: "active"} =
             derive(%{subscriptions: [subscription(), removed]})

    # Free access the box gave still opens access without the package.
    assert %{status: "comped"} =
             derive(%{
               subscriptions: [removed],
               entitlement: %{status: "active", source: "staff_free_access"}
             })
  end

  test "ADR-612: free access the box gave, without a package, is comped" do
    assert %{status: "comped"} =
             derive(%{
               subscriptions: [],
               entitlement: %{status: "active", source: "staff_free_access"}
             })

    # With a running package the package's status still shows.
    assert %{status: "active"} =
             derive(%{entitlement: %{status: "active", source: "staff_free_access"}})
  end

  test "ADR-612: the standing names the grace or free access the box gave" do
    membership = %{
      status: "overdue",
      entitlement_source: "staff_grace",
      entitlement_grace_until: ~D[2026-11-02]
    }

    assert %{benefit: "grace", grace_until: ~D[2026-11-02]} =
             MemberStatus.standing(membership, 5000, nil)

    assert %{benefit: nil} =
             MemberStatus.standing(
               %{membership | entitlement_source: "membership_package"},
               0,
               nil
             )
  end

  test "a running, paid, renewing subscription is active" do
    assert %{status: "active", lifecycle: "active"} = derive()
  end

  test "money owed shows in the status but never changes the stored lifecycle" do
    assert %{status: "unpaid", lifecycle: "active"} = derive(%{unpaid_due_on: @today})

    assert %{status: "overdue", lifecycle: "active"} =
             derive(%{
               unpaid_due_on: ~D[2026-10-01],
               entitlement: %{status: "blocked", source: "overdue_invoice"}
             })
  end

  test "a trial or a free package keeps its own kind" do
    assert %{status: "trial", lifecycle: "trial"} =
             derive(%{subscriptions: [subscription(%{package_type: "trial"})]})

    assert %{status: "comped", lifecycle: "comped"} =
             derive(%{subscriptions: [subscription(%{price_cents_snapshot: 0})]})

    assert %{status: "unpaid", lifecycle: "trial"} =
             derive(%{
               subscriptions: [subscription(%{package_type: "trial"})],
               unpaid_due_on: @today
             })
  end

  test "ending soon: an end date within 7 days, or renewal turned off" do
    assert %{status: "expiring"} =
             derive(%{subscriptions: [subscription(%{ends_on: ~D[2026-11-05]})]})

    # 20 days left on a monthly package is not «Λήγει σύντομα» (ANR, 2026-12-04).
    assert %{status: "active"} =
             derive(%{subscriptions: [subscription(%{ends_on: ~D[2026-11-18]})]})

    assert %{status: "active"} =
             derive(%{subscriptions: [subscription(%{ends_on: ~D[2027-01-20]})]})

    assert %{status: "expiring", lifecycle: "expiring"} =
             derive(%{subscriptions: [subscription(%{renews?: false})]})
  end

  test "ending soon with several packages: the one that ends first decides" do
    # The older package ends in 3 days, the newest still runs 19 more days.
    older = subscription(%{starts_on: ~D[2026-10-01], ends_on: ~D[2026-11-01]})
    newer = subscription(%{starts_on: ~D[2026-10-20], ends_on: ~D[2026-11-17]})
    assert %{status: "expiring", lifecycle: "expiring"} = derive(%{subscriptions: [older, newer]})

    # The same the other way round.
    assert %{status: "expiring"} =
             derive(%{
               subscriptions: [
                 %{older | ends_on: ~D[2026-11-17]},
                 %{newer | ends_on: ~D[2026-11-01]}
               ]
             })

    # Both far off: active.
    assert %{status: "active"} =
             derive(%{subscriptions: [%{older | ends_on: ~D[2026-11-17]}, newer]})

    # A removed or cancelled package does not count.
    assert %{status: "active"} =
             derive(%{subscriptions: [Map.put(older, :removed_on, @today), newer]})

    assert %{status: "active"} =
             derive(%{subscriptions: [%{older | status: "cancelled"}, newer]})
  end

  test "ending soon says when the first package ends and how long the others last" do
    first = subscription(%{starts_on: ~D[2026-10-01], ends_on: ~D[2026-11-01]})
    longer = subscription(%{starts_on: ~D[2026-10-20], ends_on: ~D[2026-11-17]})

    assert %{ending: %{on: ~D[2026-11-01], later_until: ~D[2026-11-17], later_renews: false}} =
             derive(%{subscriptions: [first, longer]})

    # Another package that renews.
    assert %{ending: %{on: ~D[2026-11-01], later_until: nil, later_renews: true}} =
             derive(%{subscriptions: [first, subscription()]})

    # One package only: nothing later.
    assert %{ending: %{on: ~D[2026-11-01], later_until: nil, later_renews: false}} =
             derive(%{subscriptions: [first]})

    # Not ending soon: no detail.
    assert %{status: "active", ending: nil} = derive(%{subscriptions: [longer]})
  end

  test "no running subscription: ended, keeping access through the grace days" do
    ended = subscription(%{ends_on: ~D[2026-10-27]})
    assert %{status: "expired", lifecycle: "expiring"} = derive(%{subscriptions: [ended]})

    long_ended = subscription(%{ends_on: ~D[2026-10-01]})
    assert %{status: "expired", lifecycle: "expired"} = derive(%{subscriptions: [long_ended]})
  end

  test "a subscription that has not begun says nothing yet" do
    future = subscription(%{starts_on: ~D[2026-11-10]})
    assert %{status: "no_package", lifecycle: "active"} = derive(%{subscriptions: [future]})
  end

  test "a profile without packages follows its own dates" do
    assert %{status: "no_package"} = derive(%{subscriptions: []})

    assert %{status: "expiring", lifecycle: "expiring"} =
             derive(%{subscriptions: [], membership_expires_on: ~D[2026-11-04]})

    assert %{status: "no_package"} =
             derive(%{subscriptions: [], membership_expires_on: ~D[2026-11-10]})

    assert %{status: "expired", lifecycle: "expired"} =
             derive(%{subscriptions: [], membership_expires_on: ~D[2026-10-01]})
  end

  test "leaving, left, paused and frozen" do
    left_at = DateTime.utc_now()

    assert %{status: "leaving", lifecycle: "active"} =
             derive(%{left_at: left_at, leaving_on: ~D[2026-11-30]})

    # ADR-595: the last day is still theirs; after it they are a former
    # member («Πρώην μέλος»).
    assert %{status: "leaving"} = derive(%{left_at: left_at, leaving_on: @today})

    assert %{status: "former", lifecycle: "cancelled"} =
             derive(%{left_at: left_at, leaving_on: Date.add(@today, -1)})

    # Leaving comes before money: what they owe shows next to it.
    assert %{status: "leaving"} =
             derive(%{left_at: left_at, leaving_on: ~D[2026-11-30], unpaid_due_on: @today})

    assert %{status: "paused", lifecycle: "paused"} =
             derive(%{subscriptions: [subscription(%{status: "paused"})]})

    # A freeze shows as paused but keeps the membership's state (ADR-097).
    assert %{status: "paused", lifecycle: "active"} = derive(%{frozen?: true})
  end

  test "the period: until when the member trains, or since when they stopped (ANR, 2026-12-06)" do
    assert %{period: %{active_until: nil, renews: true, inactive_since: nil}} =
             derive(%{subscriptions: [subscription()]})

    # The package that lasts longest decides.
    assert %{period: %{active_until: ~D[2026-12-20], renews: false}} =
             derive(%{
               subscriptions: [
                 subscription(%{ends_on: ~D[2026-11-20]}),
                 subscription(%{ends_on: ~D[2026-12-20]})
               ]
             })

    # Renewal off: the period's last day.
    assert %{status: "expiring", period: %{active_until: ~D[2026-10-31], renews: false}} =
             derive(%{subscriptions: [subscription(%{renews?: false})]})

    # Expired: the day after the last package ended.
    assert %{status: "expired", period: %{active_until: nil, inactive_since: ~D[2026-10-21]}} =
             derive(%{subscriptions: [subscription(%{ends_on: ~D[2026-10-20]})]})

    # Removed by staff: since the day it was removed.
    assert %{status: "no_package", period: %{inactive_since: ~D[2026-10-25]}} =
             derive(%{
               subscriptions: [subscription(%{removed_on: ~D[2026-10-25]})]
             })
  end

  test "the standing carries the period for the status it shows; a former member since the day after leaving" do
    membership = %{
      status_shown: "active",
      active_until: ~D[2026-12-24],
      active_renews: false,
      inactive_since: ~D[2026-01-01]
    }

    assert %{active_until: ~D[2026-12-24], renews: false, inactive_since: nil} =
             MemberStatus.standing(membership, 0, nil)

    assert %{active_until: nil, inactive_since: ~D[2026-01-01]} =
             MemberStatus.standing(%{membership | status_shown: "expired"}, 0, nil)

    former = %{
      status_shown: "former",
      leaving_on: ~D[2026-10-10],
      left_at: ~U[2026-10-01 10:00:00Z]
    }

    assert %{active_until: nil, inactive_since: ~D[2026-10-11]} =
             MemberStatus.standing(former, 0, nil)
  end

  test "the order of precedence: paused beats money owed, money owed beats ending soon" do
    assert %{status: "paused"} = derive(%{frozen?: true, unpaid_due_on: @today})

    assert %{status: "unpaid"} =
             derive(%{
               subscriptions: [subscription(%{ends_on: ~D[2026-11-05]})],
               unpaid_due_on: @today
             })
  end

  test "overrides: values staff may set, and when a status override lapses" do
    assert {:ok, "active"} = ValueOverride.validate("status", "active")
    assert {:error, :invalid_override_value} = ValueOverride.validate("status", "unpaid")
    assert {:ok, "2026-12-01"} = ValueOverride.validate("ends_on", "2026-12-01")
    assert {:error, :invalid_override_value} = ValueOverride.validate("ends_on", "soon")
    assert {:error, :invalid_override_field} = ValueOverride.validate("price", "1")

    status_override = %{field: "status", computed_value: "unpaid"}
    refute ValueOverride.lapsed?(status_override, "unpaid")
    assert ValueOverride.lapsed?(status_override, "active")
    refute ValueOverride.lapsed?(%{field: "ends_on", computed_value: nil}, "2026-12-01")

    assert ValueOverride.reason("  ") == nil
    assert String.length(ValueOverride.reason(String.duplicate("a", 900))) == 500
  end

  test "where a debt stands" do
    assert OpenCharges.state(~D[2026-11-01], 3, @today) == "upcoming"
    assert OpenCharges.state(@today, 3, @today) == "unpaid"
    assert OpenCharges.state(~D[2026-10-26], 3, @today) == "unpaid"
    assert OpenCharges.state(~D[2026-10-25], 3, @today) == "overdue"
  end
end
