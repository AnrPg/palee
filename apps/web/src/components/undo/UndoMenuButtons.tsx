"use client";

import { useTranslations } from "next-intl";

import { useStaffUndo } from "@/components/undo/staff-undo-context";
import { minutesSince } from "@/lib/staff-undo";

const BUTTON =
  "flex h-8 items-center justify-center gap-1 rounded-xl px-2 text-[13px] font-semibold outline-none transition-colors hover:bg-[var(--border)] focus-visible:ring-2 focus-visible:ring-[var(--focus-ring)] disabled:pointer-events-none disabled:opacity-40";

/**
 * ADR-860: on phones, undo and redo stay at the bottom of the account menu
 * (above «Αποσύνδεση»), with the newest action and how long ago under them.
 */
export function UndoMenuButtons({ onDone }: { onDone: () => void }) {
  const t = useTranslations("StaffUndo");
  const { enabled, state, locked, busy, requestUndo, requestRedo, describe } = useStaffUndo();
  if (!enabled) return null;

  const undoItem = state.finance ?? state.undo;
  const minutes = undoItem ? minutesSince(undoItem.at) ?? 0 : 0;
  const caption = !undoItem
    ? t("noneYet")
    : locked
      ? t("lastFinance", { item: describe(undoItem) })
      : t("last", { item: describe(undoItem), minutes });

  return (
    <div className="border-t px-3 py-2 sm:hidden" style={{ borderColor: "var(--border)" }} data-testid="undo-menu">
      <div className="grid grid-cols-2 gap-1.5" role="group" aria-label={t("group")}>
        <button
          type="button"
          className={BUTTON}
          style={{ background: "var(--panel-muted)", color: "var(--text)" }}
          disabled={!undoItem || busy}
          aria-label={undoItem ? t(locked ? "lockedAria" : "undoAria", { item: describe(undoItem) }) : t("nothingToUndo")}
          onClick={() => {
            onDone();
            requestUndo(state.undo?.id);
          }}
          data-testid="undo-menu-undo"
        >
          <span aria-hidden="true">{locked ? "🔒" : "↶"}</span>
          {t("undo")}
        </button>
        <button
          type="button"
          className={BUTTON}
          style={{ background: "var(--panel-muted)", color: "var(--text)" }}
          disabled={!state.redo || busy}
          aria-label={state.redo ? t("redoAria", { item: describe(state.redo) }) : t("nothingToRedo")}
          onClick={() => {
            onDone();
            requestRedo(state.redo?.id);
          }}
          data-testid="undo-menu-redo"
        >
          <span aria-hidden="true">↷</span>
          {t("redo")}
        </button>
      </div>
      <p className="mt-1.5 truncate text-xs" style={{ color: "var(--dim)" }} title={caption}>
        {caption}
      </p>
    </div>
  );
}
