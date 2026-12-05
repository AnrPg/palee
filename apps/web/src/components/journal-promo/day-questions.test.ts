import { readdirSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";

import {
  DAY_ANSWER_EMOJI,
  DAY_QUESTIONS,
  DAY_STARTER_COUNT,
  dayQuestion,
} from "./day-questions";

const dir = resolve(__dirname, "../../../messages");
const locales = readdirSync(dir).filter((file) => file.endsWith(".json"));

describe("Journal card questions (ADR-1050)", () => {
  it("falls back to «How do you feel today?» for an unknown template", () => {
    expect(dayQuestion("day_sleep")).toBe("day_sleep");
    expect(dayQuestion("nope")).toBe("day_feel");
    expect(dayQuestion(null)).toBe("day_feel");
  });

  it("gives every question its own three faces", () => {
    for (const question of DAY_QUESTIONS)
      expect(new Set(DAY_ANSWER_EMOJI[question]).size).toBe(3);
  });

  it.each(locales)(
    "%s has three answers and the starters of every question",
    (file) => {
      const day = JSON.parse(readFileSync(resolve(dir, file), "utf8"))
        .JournalPromo.card.day;
      for (const question of DAY_QUESTIONS) {
        expect(day[question], `${file} ${question}`).toBeTruthy();
        expect(Object.keys(day.answers[question])).toEqual(["a1", "a2", "a3"]);
        expect(Object.keys(day.starters[question])).toHaveLength(
          DAY_STARTER_COUNT[question],
        );
        for (const text of [
          ...Object.values(day.answers[question]),
          ...Object.values(day.starters[question]),
        ]) {
          expect(String(text).trim()).not.toBe("");
        }
      }
    },
  );
});
