"use client";

import { useTranslations } from "next-intl";
import { useEffect, useRef, useState } from "react";

import type { UndoItem } from "@/api/undo";
import { Layer } from "@/components/ui/Layer";
import { useStaffUndo } from "@/components/undo/staff-undo-context";

export type UndoSnack = {
  id: number;
  /** "done": an action (or a redo) with ↶; "undone": with ↷; "notice": words only. */
  kind: "done" | "undone" | "notice";
  item: UndoItem | null;
  /** What it says; the provider also hands these words to its live region. */
  text: string;
  duration: number;
};

/** The inverse of the theme: dark in the light theme, light in the dark one. */
const SURFACE = { background: "var(--text)", color: "var(--bg)" } as const;
/** The accent of the buttons on that surface, readable in both themes. */
const ACCENT = "color-mix(in srgb, var(--primary) 55%, var(--bg))";

// Focus from the keyboard (Tab) holds the time; a tap's focus does not.
function keyboardFocus(target: EventTarget): boolean {
  try {
    return target instanceof Element && target.matches(":focus-visible");
  } catch {
    return true;
  }
}

/**
 * ADR-860: the quiet bar at the bottom centre for 5″ after a staff action:
 * «✓ Κατέγραψε παρουσία · Μαρία Κ.  ↶ Αναίρεση». Pointer or focus on it
 * stops the time until they leave; a thin line shows what is left.
 */
export function UndoSnackbar({ snack, onExpire }: { snack: UndoSnack; onExpire: () => void }) {
  const t = useTranslations("StaffUndo");
  const { state, locked, busy, requestUndo, requestRedo, describe } = useStaffUndo();
  const [hovered, setHovered] = useState(false);
  const [focused, setFocused] = useState(false);
  const paused = hovered || focused;
  const remaining = useRef(snack.duration);
  const startedAt = useRef(0);
  const expire = useRef(onExpire);
  useEffect(() => {
    expire.current = onExpire;
  }, [onExpire]);

  useEffect(() => {
    remaining.current = snack.duration;
  }, [snack.id, snack.duration]);

  useEffect(() => {
    if (paused) return;
    startedAt.current = Date.now();
    const timer = setTimeout(() => expire.current(), remaining.current);
    return () => {
      clearTimeout(timer);
      remaining.current = Math.max(0, remaining.current - (Date.now() - startedAt.current));
    };
  }, [paused, snack.id]);

  const item = snack.item;
  const words = item ? describe(item) : "";
  const lockedUndo = snack.kind === "done" && (item?.kind === "finance" || locked);
  const showUndo = snack.kind === "done" && (lockedUndo || Boolean(state.undo));
  const showRedo = snack.kind === "undone" && Boolean(state.redo);

  return (
    <Layer hidesBottomNav={false}>
      {/* Not a live region itself: the provider's always-mounted one speaks. */}
      <div
        data-testid="undo-snackbar"
        className="fixed inset-x-3 z-(--z-toast) mx-auto flex max-w-[27.5rem] items-center gap-1.5 overflow-hidden rounded-2xl py-1.5 ps-3.5 pe-1.5 text-[13px] leading-snug shadow-[var(--shadow-lg)]"
        style={{ ...SURFACE, bottom: "calc(var(--bottom-float-inset, 0px) + 0.875rem)" }}
        // A mouse over it, or a finger on it, holds the time. A tap's
        // follow-up mouse events and focus never do: on a phone they would
        // hold it for good, since no pointer ever leaves.
        onPointerEnter={(event) => {
          if (event.pointerType === "mouse") setHovered(true);
        }}
        onPointerLeave={() => setHovered(false)}
        onTouchStart={() => setHovered(true)}
        onTouchEnd={() => setHovered(false)}
        onFocus={(event) => setFocused(keyboardFocus(event.target))}
        onBlur={(event) => {
          if (!event.currentTarget.contains(event.relatedTarget as Node | null)) setFocused(false);
        }}
      >
        <span className="min-w-0 flex-1 py-1.5 font-semibold">{snack.text}</span>
        {showUndo ? (
          <button
            type="button"
            onClick={() => requestUndo(item?.id)}
            disabled={busy}
            aria-label={lockedUndo ? t("lockedAria", { item: words }) : t("undoAria", { item: words })}
            className="flex h-8 shrink-0 items-center gap-1 rounded-xl px-2.5 font-bold outline-none focus-visible:ring-2 focus-visible:ring-[var(--focus-ring)] disabled:opacity-60"
            style={{ color: ACCENT }}
            data-testid="undo-snackbar-undo"
          >
            <span aria-hidden="true">{lockedUndo ? "🔒" : "↶"}</span>
            {t("undo")}
          </button>
        ) : null}
        {showRedo ? (
          <button
            type="button"
            onClick={() => requestRedo(item?.id)}
            disabled={busy}
            aria-label={t("redoAria", { item: words })}
            className="flex h-8 shrink-0 items-center gap-1 rounded-xl px-2.5 font-bold outline-none focus-visible:ring-2 focus-visible:ring-[var(--focus-ring)] disabled:opacity-60"
            style={{ color: ACCENT }}
            data-testid="undo-snackbar-redo"
          >
            <span aria-hidden="true">↷</span>
            {t("redo")}
          </button>
        ) : null}
        <i
          aria-hidden="true"
          key={snack.id}
          data-testid="undo-snackbar-time"
          data-paused={paused ? "true" : "false"}
          className="undo-countdown absolute inset-x-0 bottom-0 h-[3px]"
          style={{
            background: ACCENT,
            animationDuration: `${snack.duration}ms`,
            animationPlayState: paused ? "paused" : "running",
          }}
        />
      </div>
    </Layer>
  );
}
