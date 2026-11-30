// ADR-860: pure helpers for staff undo and redo (no React, no network).

import type { UndoItem } from "@/api/undo";

/** How long the snackbar stays after an action, an undo or a redo. */
export const SNACKBAR_MS = 5_000;
/** A notice without buttons (a conflict, a failure) stays a little longer. */
export const NOTICE_MS = 6_000;

/** The activity-log catalog key of an action ("attendance.record" → "actions.attendance.record"). */
export function actionMessageKey(action: string): string | null {
  return /^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$/.test(action) ? `actions.${action}` : null;
}

/** «Κατέγραψε παρουσία · Μαρία Κ.», or the action alone when there is no label. */
export function composeItemText(actionLabel: string, label: string | null | undefined) {
  const named = label?.trim();
  return named ? `${actionLabel} · ${named}` : actionLabel;
}

/** Whole minutes since `at`, never below 0; null when `at` is not a date. */
export function minutesSince(at: string, now: number = Date.now()): number | null {
  const time = new Date(at).getTime();
  if (!Number.isFinite(time)) return null;
  return Math.max(0, Math.floor((now - time) / 60_000));
}

type TargetLike = {
  tagName?: string;
  isContentEditable?: boolean;
  closest?: (selector: string) => unknown;
} | null;

/**
 * True when the key press belongs to a text field: there Ctrl+Z keeps undoing
 * the typing, never a saved action.
 */
export function isTextEntryTarget(target: EventTarget | TargetLike | null | undefined): boolean {
  if (!target || typeof target !== "object") return false;
  const element = target as Exclude<TargetLike, null>;
  const tag = (element.tagName ?? "").toUpperCase();
  if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT") return true;
  if (element.isContentEditable) return true;
  if (typeof element.closest === "function") {
    return Boolean(element.closest("[contenteditable]:not([contenteditable='false']), [role='textbox']"));
  }
  return false;
}

type ShortcutEvent = {
  key: string;
  ctrlKey: boolean;
  metaKey: boolean;
  shiftKey: boolean;
  altKey: boolean;
  target?: EventTarget | null;
  defaultPrevented?: boolean;
  isComposing?: boolean;
};

/**
 * Ctrl/⌘+Z → "undo"; Ctrl/⌘+Shift+Z and Ctrl+Y → "redo"; anything else, or
 * any press inside a text field, → null.
 */
export function undoShortcutOf(event: ShortcutEvent): "undo" | "redo" | null {
  if (event.defaultPrevented || event.isComposing || event.altKey) return null;
  if (!(event.ctrlKey || event.metaKey)) return null;
  if (isTextEntryTarget(event.target ?? null)) return null;
  const key = event.key.toLowerCase();
  if (key === "z") return event.shiftKey ? "redo" : "undo";
  if (key === "y" && event.ctrlKey && !event.metaKey && !event.shiftKey) return "redo";
  return null;
}

/** True when the press is an undo or redo shortcut this feature handles. */
export function isUndoShortcut(event: ShortcutEvent) {
  return undoShortcutOf(event) !== null;
}

/** The shortcut hint shown in tooltips ("Ctrl+Z" or "⌘Z"). */
export function shortcutLabel(kind: "undo" | "redo", mac: boolean) {
  if (mac) return kind === "undo" ? "⌘Z" : "⇧⌘Z";
  return kind === "undo" ? "Ctrl+Z" : "Ctrl+Shift+Z";
}

/** Where «Άνοιγμα στα Οικονομικά» goes: the member's finance tab, else Finance. */
export function financePath(item: Pick<UndoItem, "person_user_id"> | null | undefined) {
  return item?.person_user_id
    ? `/admin/users/${encodeURIComponent(item.person_user_id)}?tab=finance`
    : "/admin/finance";
}
