"use client";

import { useTranslations } from "next-intl";

import type { components } from "@/api/generated/schema";

export type CoachBadge = components["schemas"]["CoachBadge"];

/**
 * ADR-871 (ANR 2026-11-30): beside a person's name, «Ανεξάρτητος coach»
 * when they run their own practice and «Coach στο <box>» for each box they
 * coach at; someone who is both shows both. Nothing for anyone else.
 */
export function CoachBadges({ badge, className = "" }: { badge: CoachBadge | null | undefined; className?: string }) {
  const t = useTranslations("Social");
  if (!badge || (!badge.independent && badge.coach_at.length === 0)) return null;
  const labels = [
    ...(badge.independent ? [t("coachBadgeIndependent")] : []),
    ...badge.coach_at.map((box) => t("coachBadgeAt", { box })),
  ];
  return (
    <span className={`inline-flex min-w-0 flex-wrap items-center gap-1 ${className}`} data-testid="coach-badges">
      {labels.map((label) => (
        <span
          key={label}
          className="inline-flex max-w-full items-center truncate rounded-full px-2 py-0.5 text-[11px] font-bold"
          style={{ background: "color-mix(in srgb, var(--primary) 12%, transparent)", color: "var(--primary)" }}
        >
          {label}
        </span>
      ))}
    </span>
  );
}
