import type { FeelValue } from "@/api/class-moments";

/**
 * ADR-1050 (ANR 2026-12-05): each question of the Journal card has answers
 * of its own, in its own words and faces, and its own starter phrases. The
 * value kept is still 1, 2 or 3 (as the class feel), so the Journal reads
 * every answer the same way. Labels live in `JournalPromo.card.day.answers`
 * and `JournalPromo.card.day.starters`.
 */
export const DAY_QUESTIONS = ["day_feel", "day_sleep", "day_goal", "day_body", "day_win", "day_grateful", "day_plan"] as const;
export type DayQuestion = (typeof DAY_QUESTIONS)[number];

export const DAY_ANSWER_EMOJI: Record<DayQuestion, readonly [string, string, string]> = {
  day_feel: ["😕", "🙂", "🔥"],
  day_sleep: ["🥱", "🙂", "🔋"],
  day_goal: ["😬", "🎯", "🔥"],
  day_body: ["🤕", "🙂", "💪"],
  day_win: ["🙂", "👍", "🎉"],
  day_grateful: ["🙂", "😊", "🙏"],
  day_plan: ["🧘", "🏃", "🔥"],
};

/** How many starter phrases each question has (`s1`…`sN`). */
export const DAY_STARTER_COUNT: Record<DayQuestion, number> = {
  day_feel: 3,
  day_sleep: 3,
  day_goal: 2,
  day_body: 3,
  day_win: 2,
  day_grateful: 2,
  day_plan: 2,
};

export const DAY_ANSWER_VALUES: readonly FeelValue[] = [1, 2, 3];

/** The server's template for today's card, or «Πώς νιώθεις σήμερα;». */
export function dayQuestion(template: string | null | undefined): DayQuestion {
  return (DAY_QUESTIONS as readonly string[]).includes(template ?? "") ? (template as DayQuestion) : "day_feel";
}
