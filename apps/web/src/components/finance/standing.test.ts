import { describe, expect, it } from "vitest";

import { daysBetween, standingParts, type Standing } from "./standing";

const base: Standing = { status: "active", grace_until: null, access_until: null, outstanding_cents: 0, unpaid_since: null };
const today = "2026-11-09";

describe("standingParts (ADR-595)", () => {
  it("says nothing for a member in good standing", () => {
    expect(standingParts(base, today)).toEqual([]);
    expect(standingParts(null, today)).toEqual([]);
  });

  it("tells what is owed, since when, and the grace with its days left", () => {
    expect(
      standingParts({ ...base, status: "unpaid", outstanding_cents: 5000, unpaid_since: "2026-10-29", grace_until: "2026-11-11" }, today),
    ).toEqual([
      { key: "lineOwedSince", cents: 5000, date: "2026-10-29" },
      { key: "lineGrace", date: "2026-11-11", days: 2 },
    ]);
  });

  it("shows a grace on its last day and drops one that has passed", () => {
    expect(standingParts({ ...base, grace_until: today }, today)).toEqual([{ key: "lineGrace", date: today, days: 0 }]);
    expect(standingParts({ ...base, grace_until: "2026-11-08" }, today)).toEqual([]);
  });

  it("tells a former member the package they kept and what they still owe", () => {
    expect(standingParts({ ...base, status: "leaving", access_until: "2026-11-28", outstanding_cents: 5000 }, today)).toEqual([
      { key: "linePackageUntil", date: "2026-11-28" },
      { key: "lineOwed", cents: 5000 },
    ]);
    expect(standingParts({ ...base, status: "former", access_until: "2026-11-01" }, today)).toEqual([]);
  });

  it("ADR-612: names a grace or free access the box gave", () => {
    expect(standingParts({ ...base, status: "overdue", grace_until: "2026-11-30", benefit: "grace" }, today)).toEqual([
      { key: "lineBoxGrace", date: "2026-11-30", days: 21 },
    ]);
    expect(standingParts({ ...base, status: "comped", grace_until: "2026-11-10", benefit: "free_access" }, today)).toEqual([
      { key: "lineBoxFree", date: "2026-11-10", days: 1 },
    ]);
  });

  it("counts days across a month end", () => {
    expect(daysBetween("2026-11-29", "2026-12-02")).toBe(3);
  });

  it("says the first package ends while others last longer or renew (ANR, 2026-12-05)", () => {
    const expiring = { ...base, status: "expiring", expiring_on: "2026-11-12" };
    expect(standingParts({ ...expiring, later_until: "2026-11-28" }, today)).toEqual([
      { key: "lineEndsFirst", date: "2026-11-12", later: "2026-11-28" },
    ]);
    expect(standingParts({ ...expiring, later_renews: true }, today)).toEqual([{ key: "lineEndsFirstRenews", date: "2026-11-12" }]);
    // One package only: its last day.
    expect(standingParts(expiring, today)).toEqual([]);
    expect(standingParts({ ...expiring, active_until: "2026-11-12" }, today)).toEqual([{ key: "lineActiveUntil", date: "2026-11-12" }]);
    // Not expiring: nothing, whatever the dates.
    expect(standingParts({ ...expiring, status: "active", later_until: "2026-11-28" }, today)).toEqual([]);
  });

  it("says until when a status holds or since when the member stopped (ANR, 2026-12-06)", () => {
    expect(standingParts({ ...base, active_until: "2026-12-24" }, today)).toEqual([{ key: "lineActiveUntil", date: "2026-12-24" }]);
    expect(standingParts({ ...base, renews: true }, today)).toEqual([{ key: "lineRenews" }]);
    expect(standingParts({ ...base, status: "expired", inactive_since: "2026-11-01" }, today)).toEqual([{ key: "lineInactiveSince", date: "2026-11-01" }]);
    // Owed money still follows the period.
    expect(standingParts({ ...base, status: "unpaid", active_until: "2026-12-24", outstanding_cents: 5000 }, today)).toEqual([
      { key: "lineActiveUntil", date: "2026-12-24" },
      { key: "lineOwed", cents: 5000 },
    ]);
    // A grace the box gave already gives the day.
    expect(standingParts({ ...base, status: "comped", active_until: "2026-11-10", grace_until: "2026-11-10", benefit: "free_access" }, today)).toEqual([
      { key: "lineBoxFree", date: "2026-11-10", days: 1 },
    ]);
  });
});
