/**
 * Pure rules for searching messages and moving through a conversation
 * (ADR-1090): the search's pace, stepping through results, and the scroll
 * thresholds of auto-loading, the floating day and the «↓» button.
 */

/** Search starts at 2 characters, 250 ms after the last key (as the API's minimum). */
export const SEARCH_MIN_LENGTH = 2;
export const SEARCH_DEBOUNCE_MS = 250;
/** Older messages load before the reader reaches the top. */
export const LOAD_OLDER_WITHIN_PX = 600;
/** Within this of the end the view counts as at the newest message. */
export const AT_BOTTOM_WITHIN_PX = 120;

/**
 * The next result when stepping (results are newest first): «↑» goes to an
 * older one, «↓» to a newer one. Past the loaded ones only when more exist.
 */
export function searchStep(index: number, loaded: number, direction: "older" | "newer", more: boolean): number | null {
  if (direction === "newer") return index > 0 ? index - 1 : null;
  const next = index + 1;
  if (next < loaded) return next;
  return more && next === loaded ? next : null;
}

/** The local calendar day of a timestamp, as `YYYY-MM-DD`. */
export function dayKey(iso: string, timeZone?: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return "";
  const parts = new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).formatToParts(date);
  const get = (type: string) => parts.find((part) => part.type === type)?.value ?? "";
  return `${get("year")}-${get("month")}-${get("day")}`;
}

/** «Σήμερα», «Χθες» or the date, for the floating day. */
export function dayName(key: string, now: Date, locale: string, words: { today: string; yesterday: string }, timeZone?: string): string {
  if (!key) return "";
  const today = dayKey(now.toISOString(), timeZone);
  const yesterday = dayKey(new Date(now.getTime() - 86_400_000).toISOString(), timeZone);
  if (key === today) return words.today;
  if (key === yesterday) return words.yesterday;
  const [year, month, day] = key.split("-").map(Number);
  const date = new Date(Date.UTC(year, month - 1, day, 12));
  const sameYear = key.slice(0, 4) === today.slice(0, 4);
  return new Intl.DateTimeFormat(locale, { weekday: "short", day: "numeric", month: "long", ...(sameYear ? {} : { year: "numeric" }), timeZone: "UTC" }).format(date);
}

/** Where the view should be after older messages were put above it, so nothing jumps. */
export function keptScrollTop(previousTop: number, previousHeight: number, newHeight: number): number {
  return previousTop + Math.max(0, newHeight - previousHeight);
}

export function isNearTop(scrollTop: number): boolean {
  return scrollTop <= LOAD_OLDER_WITHIN_PX;
}

export function isAtBottom(scrollTop: number, clientHeight: number, scrollHeight: number): boolean {
  return scrollHeight - (scrollTop + clientHeight) <= AT_BOTTOM_WITHIN_PX;
}
