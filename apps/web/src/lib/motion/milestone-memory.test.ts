import { describe, expect, it } from "vitest";

import { isNewMilestone } from "./milestone-memory";

function memoryStore() {
  const map = new Map<string, string>();
  return { getItem: (k: string) => map.get(k) ?? null, setItem: (k: string, v: string) => void map.set(k, v) };
}

describe("milestone memory", () => {
  it("only remembers the first value it sees (no cheer for old achievements)", () => {
    const store = memoryStore();
    expect(isNewMilestone("streak", 4, store)).toBe(false);
    expect(isNewMilestone("streak", 4, store)).toBe(false);
  });

  it("cheers a number that grew, once", () => {
    const store = memoryStore();
    isNewMilestone("streak", 4, store);
    expect(isNewMilestone("streak", 5, store)).toBe(true);
    expect(isNewMilestone("streak", 5, store)).toBe(false);
    expect(isNewMilestone("streak", 0, store)).toBe(false);
  });

  it("cheers a text value that changed (a new badge)", () => {
    const store = memoryStore();
    isNewMilestone("badge", "a", store);
    expect(isNewMilestone("badge", "b", store)).toBe(true);
    expect(isNewMilestone("badge", "b", store)).toBe(false);
  });

  it("stays quiet without storage or when storage throws", () => {
    expect(isNewMilestone("x", 1, null)).toBe(false);
    const broken = { getItem: () => { throw new Error("private mode"); }, setItem: () => undefined };
    expect(isNewMilestone("x", 2, broken)).toBe(false);
  });
});
