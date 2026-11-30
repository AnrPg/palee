"use client";

import Link from "next/link";
import { useTranslations } from "next-intl";

import type { UndoItem } from "@/api/undo";
import { Dialog } from "@/components/ui/Dialog";
import { useUndoItemText } from "@/components/undo/staff-undo-context";
import { adminHref, useOrganizationSlug } from "@/lib/organization-slug";
import { financePath } from "@/lib/staff-undo";

const OPTION = "flex min-h-11 w-full flex-col justify-center rounded-2xl px-4 py-2 text-start text-sm font-semibold";

/**
 * ADR-860: «🔒 Αναίρεση» on a money action. Money is corrected only in
 * Finance (a reverse entry with a reason), so this explains why and offers
 * the member's finance, the undo of the action before it, or closing.
 */
export function FinanceUndoDialog({
  item,
  previous,
  onUndoPrevious,
  onClose,
}: {
  item: UndoItem;
  previous: UndoItem | null;
  onUndoPrevious: () => void;
  onClose: () => void;
}) {
  const t = useTranslations("StaffUndo");
  const describe = useUndoItemText();
  const slug = useOrganizationSlug();

  // The standard modal layer: dialogs portal into <body>, so one opened over
  // another modal (a class sheet) stacks above it (globals.css layering scale).
  return (
    <Dialog onClose={onClose} title={t("financeTitle")} size="sm" variant="sheet" testId="finance-undo-dialog">
      <p className="text-sm leading-6" style={{ color: "var(--text-soft)" }}>
        {t("financeBody", { item: describe(item) })}
      </p>
      <div className="mt-4 flex flex-col gap-2">
        <Link
          href={adminHref(financePath(item), slug)}
          onClick={onClose}
          className={OPTION}
          style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
          data-testid="finance-undo-open"
        >
          {t("financeOpen")}
          <small className="text-xs font-medium opacity-85">{t("financeOpenHint")}</small>
        </Link>
        {previous ? (
          <button
            type="button"
            onClick={onUndoPrevious}
            className={OPTION}
            style={{ background: "var(--panel-raised)", color: "var(--text)", border: "1px solid var(--border)" }}
            data-testid="finance-undo-previous"
          >
            {t("financePrevious")}
            <small className="text-xs font-medium" style={{ color: "var(--dim)" }}>
              {describe(previous)}
            </small>
          </button>
        ) : null}
        <button
          type="button"
          onClick={onClose}
          className={OPTION}
          style={{ background: "transparent", color: "var(--text-soft)" }}
          data-testid="finance-undo-close"
        >
          {t("financeClose")}
        </button>
      </div>
    </Dialog>
  );
}
