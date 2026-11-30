"use client";

import type { ReactNode } from "react";
import { useTranslations } from "next-intl";

import { SPARK_CREATE_STYLE } from "@/lib/spark";

const BUTTON =
  "flex min-h-9 items-center whitespace-nowrap rounded-full px-3.5 text-sm font-semibold disabled:opacity-60";

/**
 * ADR-847 (ANR, 2026-11-30): the two ways to add one more WOD to a class or a
 * day, named so they never read alike: «+ Πρόσθεσε έτοιμο WOD» picks one that
 * exists, the green «+ Γράψε νέο WOD» writes a new one. They are about the
 * list, so they sit above the WOD cards, never inside a WOD's own menu.
 */
export function WodAddButtons({
  onAdd,
  onCreateNew,
  disabled = false,
  addLabel,
  testIdPrefix,
}: {
  onAdd: () => void;
  onCreateNew: () => void;
  disabled?: boolean;
  /** What «+ Πρόσθεσε έτοιμο WOD» adds to, for screen readers. */
  addLabel?: string;
  testIdPrefix: string;
}) {
  const t = useTranslations("ClassWods");
  const tSchedule = useTranslations("Schedule");

  return (
    <div className="flex flex-wrap gap-2" data-testid={`${testIdPrefix}-add-row`}>
      <button
        type="button"
        disabled={disabled}
        data-testid={`${testIdPrefix}-add-more`}
        aria-label={addLabel}
        className={BUTTON}
        style={{ border: "1px dashed var(--border-strong)", color: "var(--text-soft)" }}
        onClick={onAdd}
      >
        {t("addWodChip")}
      </button>
      <button
        type="button"
        disabled={disabled}
        data-testid={`${testIdPrefix}-create-new`}
        className={BUTTON}
        style={SPARK_CREATE_STYLE}
        onClick={onCreateNew}
      >
        + {tSchedule("wodPickerNew")}
      </button>
    </div>
  );
}

/**
 * ADR-847 (ANR pick Q1 C): with a single WOD, a title row above the WOD card
 * with the add buttons on its end side; on a narrow screen they wrap below
 * the title instead of squeezing it.
 */
export function WodListHeader({ title, actions, testId }: { title: ReactNode; actions: ReactNode; testId?: string }) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2" data-testid={testId}>
      <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>
        {title}
      </p>
      {actions}
    </div>
  );
}
