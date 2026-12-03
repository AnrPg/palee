import { describe, expect, it } from "vitest";

import { athleteIdFrom, upcomingMondays } from "@/components/platform/PlatformWeeklyThemes";

describe("weekly themes page helpers", () => {
  it("lists this week's Monday and the Mondays after it", () => {
    expect(upcomingMondays(new Date(2026, 11, 3), 3)).toEqual(["2026-11-30", "2026-12-07", "2026-12-14"]);
    expect(upcomingMondays(new Date(2026, 11, 6), 1)).toEqual(["2026-11-30"]);
    expect(upcomingMondays(new Date(2026, 10, 30), 1)).toEqual(["2026-11-30"]);
  });

  it("reads the athlete id from a profile link or a bare id", () => {
    const id = "3f2b6c1e-8a4d-4e2b-9c1f-0a1b2c3d4e5f";
    expect(athleteIdFrom(`https://palee.app/people/${id.toUpperCase()}`)).toBe(id);
    expect(athleteIdFrom(id)).toBe(id);
    expect(athleteIdFrom("not a link")).toBeNull();
  });
});
