/**
 * «WOD σήμερα» starts closed on Box and on a coach's page (ANR 2026-12-02,
 * mockup wod-collapsed A): only the reveal button shows. Once opened it stays
 * open on this device for the rest of the day and closes again tomorrow.
 */
export const TODAY_REVEAL_KEY = "palee.box.todayOpenOn";

type Storage = Pick<globalThis.Storage, "getItem" | "setItem" | "removeItem">;

function storage(): Storage | null {
  try {
    return typeof window === "undefined" ? null : window.localStorage;
  } catch {
    return null;
  }
}

/** Whether the member opened today's workout earlier today (`day` is a local ISO date). */
export function readTodayOpen(day: string, store: Storage | null = storage()): boolean {
  try {
    return store?.getItem(TODAY_REVEAL_KEY) === day;
  } catch {
    return false;
  }
}

/** Remembers the choice for `day` only; closing forgets it. */
export function writeTodayOpen(day: string, open: boolean, store: Storage | null = storage()) {
  try {
    if (open) store?.setItem(TODAY_REVEAL_KEY, day);
    else store?.removeItem(TODAY_REVEAL_KEY);
  } catch {
    // Private mode or blocked storage: the card still opens, it just isn't remembered.
  }
}
