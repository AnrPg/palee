/**
 * Which milestones a person has already been cheered for, per device. A
 * streak, a reached weekly goal or a new badge is celebrated once, the first
 * time a screen shows it, and never for what was already there before this
 * device started remembering (so the first visit after an update is calm).
 */
export type MilestoneStore = Pick<Storage, "getItem" | "setItem">;

const PREFIX = "palee.milestone.";

function defaultStore(): MilestoneStore | null {
  try {
    return typeof window === "undefined" ? null : window.localStorage;
  } catch {
    return null;
  }
}

/**
 * Remembers `value` under `key` and says whether it is worth a celebration:
 * a number that grew, or a text value that changed, compared with what this
 * device saw before. With nothing remembered yet it only remembers.
 */
export function isNewMilestone(key: string, value: number | string, store: MilestoneStore | null = defaultStore()): boolean {
  if (!store) return false;
  let previous: string | null = null;
  try {
    previous = store.getItem(PREFIX + key);
    store.setItem(PREFIX + key, String(value));
  } catch {
    return false;
  }
  if (previous === null) return false;
  if (typeof value === "number") {
    const before = Number(previous);
    return Number.isFinite(before) && value > before;
  }
  return previous !== value;
}
