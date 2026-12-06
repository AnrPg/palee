/**
 * ADR-595: one status for a member, worked out once on the server and shown
 * alike to the member and to staff: a badge, and one line under it saying
 * what it means and until when (the package kept after leaving, what is
 * owed and since when, the last day of a grace).
 */

export type Standing = {
  status: string;
  grace_until: string | null;
  access_until: string | null;
  outstanding_cents: number;
  unpaid_since: string | null;
  /** ADR-612: the grace or free access the box gave; its last day is `grace_until`. */
  benefit?: "grace" | "free_access" | null;
  /** Expiring: the last day of the package that ends first (ANR, 2026-12-05). */
  expiring_on?: string | null;
  /** Expiring: the last day of the member's other packages that last longer. */
  later_until?: string | null;
  /** Expiring: one of the member's other packages renews. */
  later_renews?: boolean;
  /** ANR (2026-12-06): while the member trains, the last day of the package that lasts longest. */
  active_until?: string | null;
  /** While the member trains: a package renews, so there is no last day. */
  renews?: boolean;
  /** Expired, no package, cancelled or former: the first day without a package. */
  inactive_since?: string | null;
};

export type StandingPart =
  | { key: "lineEndsFirst"; date: string; later: string }
  | { key: "lineEndsFirstRenews"; date: string }
  | { key: "linePackageUntil"; date: string }
  | { key: "lineActiveUntil"; date: string }
  | { key: "lineRenews" }
  | { key: "lineInactiveSince"; date: string }
  | { key: "lineOwed"; cents: number }
  | { key: "lineOwedSince"; cents: number; date: string }
  | { key: "lineGrace" | "lineBoxGrace" | "lineBoxFree"; date: string; days: number };

/** The local calendar day of `now`, as `YYYY-MM-DD`. */
export function localDay(now: Date) {
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-${String(now.getDate()).padStart(2, "0")}`;
}

/** Whole days from `from` to `to` (both `YYYY-MM-DD`). */
export function daysBetween(from: string, to: string) {
  const day = (value: string) => {
    const [year, month, date] = value.slice(0, 10).split("-").map(Number);
    return Date.UTC(year, month - 1, date);
  };
  return Math.round((day(to) - day(from)) / 86_400_000);
}

/** The pieces of the line under the badge, in reading order; empty when there is nothing to add. */
export function standingParts(standing: Standing | null | undefined, today: string): StandingPart[] {
  if (!standing) return [];
  const parts: StandingPart[] = [];
  // ANR (2026-12-05): «Λήγει σύντομα» follows the package that ends first;
  // the line says the member holds others that last longer.
  const endsOn = standing.expiring_on?.slice(0, 10);
  if (standing.status === "expiring" && endsOn) {
    if (standing.later_renews) parts.push({ key: "lineEndsFirstRenews", date: endsOn });
    else if (standing.later_until) parts.push({ key: "lineEndsFirst", date: endsOn, later: standing.later_until.slice(0, 10) });
  }
  // ANR (2026-12-06): every status says until when it holds or since when
  // the member stopped, unless another piece of the line already gives the
  // day (the package that ends first, a grace the box gave).
  const grace = standing.grace_until?.slice(0, 10);
  const graceShown = Boolean(grace && grace >= today);
  const activeUntil = standing.active_until?.slice(0, 10);
  if (parts.length === 0 && !graceShown) {
    if (standing.renews) parts.push({ key: "lineRenews" });
    else if (activeUntil && activeUntil >= today) parts.push({ key: "lineActiveUntil", date: activeUntil });
  }
  const inactiveSince = standing.inactive_since?.slice(0, 10);
  if (inactiveSince) parts.push({ key: "lineInactiveSince", date: inactiveSince });
  const access = standing.access_until?.slice(0, 10);
  if ((standing.status === "leaving" || standing.status === "former") && access && access >= today) {
    parts.push({ key: "linePackageUntil", date: access });
  }
  if (standing.outstanding_cents > 0) {
    parts.push(
      standing.unpaid_since
        ? { key: "lineOwedSince", cents: standing.outstanding_cents, date: standing.unpaid_since.slice(0, 10) }
        : { key: "lineOwed", cents: standing.outstanding_cents },
    );
  }
  if (grace && graceShown) {
    const key = standing.benefit === "grace" ? "lineBoxGrace" : standing.benefit === "free_access" ? "lineBoxFree" : "lineGrace";
    parts.push({ key, date: grace, days: daysBetween(today, grace) });
  }
  return parts;
}
