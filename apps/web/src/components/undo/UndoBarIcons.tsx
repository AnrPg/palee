"use client";

import { useTranslations } from "next-intl";

import { useStaffUndo } from "@/components/undo/staff-undo-context";
import { shortcutLabel } from "@/lib/staff-undo";

const ICON =
  "grid h-8 w-8 place-items-center rounded-full text-base leading-none outline-none transition-colors hover:bg-[var(--border)] focus-visible:ring-2 focus-visible:ring-[var(--focus-ring)] disabled:pointer-events-none disabled:opacity-30";

/**
 * ADR-860: ↶ ↷ in the top bar from `sm` up, faint until there is something
 * to undo or redo; their titles name the action and the shortcut.
 */
export function UndoBarIcons() {
  const t = useTranslations("StaffUndo");
  const { enabled, state, locked, busy, mac, requestUndo, requestRedo, describe } = useStaffUndo();
  if (!enabled) return null;

  const undoItem = state.finance ?? state.undo;
  const undoTitle = undoItem
    ? t(locked ? "lockedAria" : "undoTitle", { item: describe(undoItem), shortcut: shortcutLabel("undo", mac) })
    : t("nothingToUndo");
  const redoTitle = state.redo
    ? t("redoTitle", { item: describe(state.redo), shortcut: shortcutLabel("redo", mac) })
    : t("nothingToRedo");

  return (
    <div className="hidden shrink-0 items-center sm:flex" role="group" aria-label={t("group")} data-testid="undo-bar">
      <button
        type="button"
        className={ICON}
        style={{ color: "var(--dim)" }}
        onClick={() => requestUndo(state.undo?.id)}
        disabled={!undoItem || busy}
        title={undoTitle}
        aria-label={undoTitle}
        data-testid="undo-bar-undo"
      >
        <span aria-hidden="true">{locked ? "🔒" : "↶"}</span>
      </button>
      <button
        type="button"
        className={ICON}
        style={{ color: "var(--dim)" }}
        onClick={() => requestRedo(state.redo?.id)}
        disabled={!state.redo || busy}
        title={redoTitle}
        aria-label={redoTitle}
        data-testid="undo-bar-redo"
      >
        <span aria-hidden="true">↷</span>
      </button>
    </div>
  );
}
