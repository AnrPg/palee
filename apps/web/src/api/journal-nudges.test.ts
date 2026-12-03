import { describe, expect, it } from "vitest";

import { journalSummaryOf, type JournalSummary } from "./journal-nudges";

const streak: JournalSummary["streak"] = { goal: 3, pass_available: true, passes_used: [], this_week: 1, weeks: 2 };
const week: JournalSummary["week"] = {
  active_days: 1,
  check_ins: 0,
  entries: 1,
  notes: 1,
  posts: 0,
  prs: 0,
  starts_on: "2026-11-30",
  workouts: 0,
};

describe("journalSummaryOf", () => {
  it("keeps a whole summary as it is", () => {
    const memories: JournalSummary["memories"] = [
      { ago: "month", date: "2026-11-03", note: { id: "n-1", topic: "thought", body: "Felt strong", written_at: "2026-11-03T08:00:00Z" } },
    ];
    expect(journalSummaryOf({ streak, week, memories })).toEqual({ streak, week, memories });
  });

  it("shows no card for an answer without the streak or the week", () => {
    expect(journalSummaryOf({})).toBeNull();
    expect(journalSummaryOf(null)).toBeNull();
    expect(journalSummaryOf({ streak })).toBeNull();
    expect(journalSummaryOf({ week })).toBeNull();
  });

  it("reads missing memories as none", () => {
    expect(journalSummaryOf({ streak, week })?.memories).toEqual([]);
  });
});
