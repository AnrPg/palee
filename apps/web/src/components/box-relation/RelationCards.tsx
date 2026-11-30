"use client";

import { useTranslations } from "next-intl";
import type { ReactNode } from "react";

import { BOX_RELATIONS, type BoxRelation } from "@/api/box-relations";

export type ProviderKindLike = string | null | undefined;

/**
 * ADR-871: the words of a relation follow the provider. A box says «Μέλος
 * box» / «Online αθλητής» / «Μέλος box και online αθλητής»; an independent
 * coach says «Από κοντά» / «Online αθλητής» / «Από κοντά και online». The
 * role stays `member` / `athlete`; only the label changes.
 */
export function relationKeys(relation: BoxRelation, kind: ProviderKindLike) {
  const coach = kind === "coach";
  switch (relation) {
    case "member":
      return { label: coach ? "coachMember" : "member", description: coach ? "coachMemberDescription" : "memberDescription" } as const;
    case "athlete":
      return { label: "athlete", description: coach ? "coachAthleteDescription" : "athleteDescription" } as const;
    default:
      return { label: coach ? "coachBoth" : "both", description: coach ? "coachBothDescription" : "bothDescription" } as const;
  }
}

/** «Μέλος box», «Από κοντά» … for one relation at one provider. */
export function useRelationLabel() {
  const t = useTranslations("TrainingRelation");
  return (relation: BoxRelation, kind: ProviderKindLike) => t(relationKeys(relation, kind).label);
}

const ICONS: Record<BoxRelation, ReactNode> = {
  // A building: you come to the box.
  member: (
    <path d="M4 20V9l8-5 8 5v11M9 20v-6h6v6M2 20h20" />
  ),
  // A phone with a programme: you train wherever you like.
  athlete: (
    <>
      <rect x="7" y="2" width="10" height="20" rx="2" />
      <path d="M10 7h4M10 11h4M10 15h2" />
    </>
  ),
  // Both.
  both: (
    <>
      <path d="M2 20V11l6-4 6 4v9M6 20v-4h4v4M1 20h14" />
      <rect x="16" y="6" width="6" height="12" rx="1.5" />
    </>
  ),
};

function RelationIcon({ relation }: { relation: BoxRelation }) {
  return (
    <svg aria-hidden="true" viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      {ICONS[relation]}
    </svg>
  );
}

/**
 * The three relations as cards (icon, name, one line on what it means), one
 * chosen. Online is greyed with «Δεν προσφέρεται ακόμη» where the provider
 * sells no online programming (ANR 2026-11-30, Q6).
 */
export function RelationCards({
  value,
  onChange,
  kind,
  offersOnline,
  legend,
  current,
}: {
  value: BoxRelation | null;
  onChange: (relation: BoxRelation) => void;
  kind: ProviderKindLike;
  offersOnline: boolean;
  legend: string;
  current?: BoxRelation | null;
}) {
  const t = useTranslations("TrainingRelation");
  return (
    <fieldset className="flex min-w-0 flex-col gap-2" data-testid="relation-cards">
      <legend className="sr-only">{legend}</legend>
      {BOX_RELATIONS.map((relation) => {
        const keys = relationKeys(relation, kind);
        const unavailable = relation !== "member" && !offersOnline;
        const chosen = value === relation;
        return (
          <label
            key={relation}
            className="flex min-w-0 items-start gap-3 rounded-2xl p-3 focus-within:outline focus-within:outline-2 focus-within:outline-offset-2"
            style={{
              outlineColor: "var(--primary)",
              background: chosen ? "color-mix(in srgb, var(--primary) 10%, var(--panel))" : "var(--panel-raised)",
              border: `1px solid ${chosen ? "var(--primary)" : "var(--border)"}`,
              opacity: unavailable ? 0.5 : 1,
              cursor: unavailable ? "not-allowed" : "pointer",
            }}
            data-testid={`relation-card-${relation}`}
          >
            <input
              type="radio"
              name="box-relation"
              value={relation}
              checked={chosen}
              disabled={unavailable}
              onChange={() => onChange(relation)}
              className="sr-only"
            />
            <span
              className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl"
              style={{ background: "var(--panel)", color: chosen ? "var(--primary)" : "var(--text-soft)" }}
            >
              <RelationIcon relation={relation} />
            </span>
            <span className="min-w-0 grow">
              <span className="flex flex-wrap items-center gap-2">
                <span className="font-bold" style={{ color: "var(--text)" }}>{t(keys.label)}</span>
                {current === relation ? (
                  <span className="rounded-full px-2 py-0.5 text-xs font-semibold" style={{ color: "var(--primary)", border: "1px solid var(--primary)" }}>
                    {t("current")}
                  </span>
                ) : null}
              </span>
              <span className="block text-sm" style={{ color: "var(--text-soft)" }}>
                {unavailable ? t("notOffered") : t(keys.description)}
              </span>
            </span>
          </label>
        );
      })}
    </fieldset>
  );
}
