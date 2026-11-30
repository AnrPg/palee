"use client";

import type { ReactNode } from "react";
import { useTranslations } from "next-intl";

import type { WorkoutPreview } from "@/api/schedule";

/**
 * ADR-847 (ANR picks 2026-11-30, Q4 B): with two or more WODs, the class's
 * WODs sit above the WOD card, outside it, under «Διαθέσιμα WOD:»: one chip
 * per WOD picks which one the card shows, «Τώρα» marks the one the class
 * timer and the box screens follow. The same block on every surface that
 * shows a class's WODs (staff class page, member class page), so they look
 * alike; staff get the add buttons on their own line below (`actions`).
 */
export function ClassWodChips({
  workouts,
  viewedId,
  liveId = null,
  onView,
  actions,
  testId = "class-wod-chips",
}: {
  workouts: Pick<WorkoutPreview, "id" | "title">[];
  viewedId: string | null;
  liveId?: string | null;
  onView: (workoutId: string) => void;
  /** Staff only: «+ Πρόσθεσε έτοιμο WOD» and «+ Γράψε νέο WOD», below the chips. */
  actions?: ReactNode;
  testId?: string;
}) {
  const t = useTranslations("ClassWods");

  return (
    <div className="space-y-2" data-testid="class-wod-list">
      <p className="text-sm font-semibold" style={{ color: "var(--text)" }} id={`${testId}-title`}>
        {t("availableWods")}
      </p>
      <div role="group" aria-labelledby={`${testId}-title`} data-testid={testId} className="flex flex-wrap gap-2">
        {workouts.map((item) => {
          const viewed = item.id === viewedId;
          return (
            <button
              key={item.id}
              type="button"
              aria-pressed={viewed}
              data-testid="class-wod-chip"
              className={CLASS_WOD_CHIP}
              style={
                viewed
                  ? { background: "var(--text)", color: "var(--bg)" }
                  : { border: "1px solid var(--border-strong)", color: "var(--text-soft)" }
              }
              onClick={() => onView(item.id)}
            >
              <span className="max-w-[14rem] truncate">{item.title}</span>
              {item.id === liveId ? (
                <span
                  data-testid="class-wod-live"
                  className="rounded-full px-1.5 text-[0.65rem] font-black uppercase"
                  style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
                >
                  {t("now")}
                </span>
              ) : null}
            </button>
          );
        })}
      </div>
      {actions ? (
        <div className="border-t pt-3" style={{ borderColor: "var(--border)" }}>
          {actions}
        </div>
      ) : null}
    </div>
  );
}

export const CLASS_WOD_CHIP =
  "flex min-h-9 max-w-full items-center gap-1.5 whitespace-nowrap rounded-full px-3.5 text-sm font-semibold disabled:opacity-60";
