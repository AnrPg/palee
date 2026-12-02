import { describe, expect, it } from "vitest";

import { readTodayOpen, TODAY_REVEAL_KEY, writeTodayOpen } from "./today-reveal";

function memoryStore() {
  const values = new Map<string, string>();
  return {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => void values.set(key, value),
    removeItem: (key: string) => void values.delete(key),
    values,
  };
}

describe("today's workout reveal", () => {
  it("starts closed", () => {
    expect(readTodayOpen("2026-12-02", memoryStore())).toBe(false);
  });

  it("stays open for the rest of the day once opened, and closes again tomorrow", () => {
    const store = memoryStore();
    writeTodayOpen("2026-12-02", true, store);
    expect(store.values.get(TODAY_REVEAL_KEY)).toBe("2026-12-02");
    expect(readTodayOpen("2026-12-02", store)).toBe(true);
    expect(readTodayOpen("2026-12-03", store)).toBe(false);
  });

  it("forgets the day when closed", () => {
    const store = memoryStore();
    writeTodayOpen("2026-12-02", true, store);
    writeTodayOpen("2026-12-02", false, store);
    expect(readTodayOpen("2026-12-02", store)).toBe(false);
  });

  it("never throws when storage is blocked", () => {
    const blocked = {
      getItem: () => {
        throw new Error("blocked");
      },
      setItem: () => {
        throw new Error("blocked");
      },
      removeItem: () => {
        throw new Error("blocked");
      },
    };
    expect(readTodayOpen("2026-12-02", blocked)).toBe(false);
    expect(() => writeTodayOpen("2026-12-02", true, blocked)).not.toThrow();
    expect(readTodayOpen("2026-12-02", null)).toBe(false);
  });
});
