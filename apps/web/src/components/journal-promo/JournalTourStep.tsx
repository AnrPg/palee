"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";

import { QuickJournalEntry } from "@/components/journal-promo/QuickJournalEntry";

/**
 * ADR-1000, step 2 of the member and athlete tours (ANR copy 1): «Journal»
 * on one line, «Η ιστορία σου, WOD με WOD» under it, what it is for and
 * where it lives, then the first page written right here. Privacy is one
 * small line.
 */
export function JournalTourStep() {
  const t = useTranslations("JournalPromo");
  const [writing, setWriting] = useState(false);

  return (
    <div className="mt-5" data-testid="tour-journal">
      <h2 id="tour-step-title" className="truncate text-2xl font-bold" style={{ color: "var(--text)" }}>
        {t("tour.title")}
      </h2>
      <p className="mt-0.5 text-sm font-semibold" style={{ color: "var(--primary)" }}>
        {t("tour.subtitle")}
      </p>
      {writing ? (
        <div className="mt-4">
          <QuickJournalEntry question={t("tour.question")} hint={t("tour.questionHint")} />
        </div>
      ) : (
        <>
          <p id="tour-step-body" className="mt-3 text-sm leading-6" style={{ color: "var(--text-soft)" }}>
            {t("tour.body")}
          </p>
          <ul className="mt-2 list-disc space-y-1 ps-5 text-sm leading-6" style={{ color: "var(--text-soft)" }}>
            <li>{t("tour.point1")}</li>
            <li>{t("tour.point2")}</li>
            <li>{t("tour.point3")}</li>
          </ul>
          <p className="mt-3 text-[13px]" style={{ color: "var(--muted)" }}>
            {t.rich("tour.where", { b: (chunks) => <b style={{ color: "var(--text)" }}>{chunks}</b> })}
          </p>
          <button
            type="button"
            onClick={() => setWriting(true)}
            className="mt-4 min-h-11 w-full rounded-2xl text-sm font-semibold"
            style={{ background: "var(--primary)", color: "var(--primary-contrast, var(--bg))" }}
            data-testid="tour-journal-write"
          >
            {t("tour.cta")}
          </button>
        </>
      )}
      <p className="mt-3 text-xs" style={{ color: "var(--dim)" }}>{t("tour.privacy")}</p>
    </div>
  );
}
