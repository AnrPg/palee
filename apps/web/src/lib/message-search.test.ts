import { describe, expect, it } from "vitest";

import { dayKey, dayName, isAtBottom, isNearTop, keptScrollTop, searchStep } from "@/lib/message-search";

describe("message search and scroll", () => {
  it("steps older with ↑ and newer with ↓, loading more past the end", () => {
    expect(searchStep(0, 3, "older", false)).toBe(1);
    expect(searchStep(2, 3, "older", false)).toBeNull();
    expect(searchStep(2, 3, "older", true)).toBe(3);
    expect(searchStep(0, 3, "newer", true)).toBeNull();
    expect(searchStep(2, 3, "newer", false)).toBe(1);
  });

  it("names days as today, yesterday or a date", () => {
    const now = new Date("2026-12-05T10:00:00Z");
    const words = { today: "Σήμερα", yesterday: "Χθες" };
    expect(dayKey("2026-12-05T23:30:00Z", "Europe/Athens")).toBe("2026-12-06");
    expect(dayName("2026-12-05", now, "el", words, "Europe/Athens")).toBe("Σήμερα");
    expect(dayName("2026-12-04", now, "el", words, "Europe/Athens")).toBe("Χθες");
    expect(dayName("2026-11-28", now, "en", words, "Europe/Athens")).toBe("Sat, November 28");
    expect(dayName("2025-11-28", now, "en", words, "Europe/Athens")).toBe("Fri, November 28, 2025");
  });

  it("keeps the reader in place when older messages arrive above", () => {
    expect(keptScrollTop(40, 1000, 1800)).toBe(840);
    expect(isNearTop(500)).toBe(true);
    expect(isNearTop(700)).toBe(false);
    expect(isAtBottom(880, 100, 1000)).toBe(true);
    expect(isAtBottom(500, 100, 1000)).toBe(false);
  });
});
