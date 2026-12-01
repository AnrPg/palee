"use client";

import { useEffect, useState } from "react";
import { useLocale, useTranslations } from "next-intl";

import {
  cancellationWindowOf,
  staffCancelBooking,
  staffCancellationWindow,
  type CancellationWindow,
  type ScheduleBooking,
} from "@/api/schedule";
import { Dialog, DialogButton } from "@/components/ui/Dialog";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { localizeError } from "@/i18n/presentation";
import { useUiTranslations } from "@/i18n/ui";
import { zonedText } from "@/lib/zoned-time";

/** The cutoff in the unit the box set it in: whole hours, else minutes. */
export function cutoffUnit(minutes: number): {
  unit: "hours" | "minutes";
  count: number;
} {
  return minutes > 0 && minutes % 60 === 0
    ? { unit: "hours", count: minutes / 60 }
    : { unit: "minutes", count: minutes };
}

/**
 * ADR-904 (ANR, 2026-12-01): «Ακύρωση κράτησης» from a roster row. The
 * member's cancellation window is read first: before the cutoff it asks a
 * plain «Να ακυρωθεί;»; past it, it says that cancellations are not allowed
 * that close to the class and asks whether to override the rule. Either way
 * the visit goes back to the package, and an override is recorded in the
 * «Αρχείο ενεργειών». If the cutoff passes while the dialog is open, the
 * server refuses and the dialog turns into the override question.
 */
export function CancelBookingDialog({
  booking,
  name,
  accessToken,
  timeZone,
  onClose,
  onCancelled,
}: {
  booking: ScheduleBooking;
  name: string;
  accessToken: string;
  timeZone: string | null;
  onClose: () => void;
  onCancelled: () => void;
}) {
  const t = useTranslations("StaffClass");
  const i18n = useUiTranslations();
  const locale = useLocale();
  const [terms, setTerms] = useState<CancellationWindow | null>(null);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    staffCancellationWindow(accessToken, booking.id)
      .then((answer) => live && setTerms(answer))
      .catch((reason) => live && setError(localizeError(reason, i18n)));
    return () => {
      live = false;
    };
  }, [accessToken, booking.id, i18n]);

  const late = terms?.late === true;

  async function submit() {
    setSaving(true);
    setError(null);
    try {
      await staffCancelBooking(accessToken, booking.id, late);
      onCancelled();
      onClose();
    } catch (reason) {
      const passed = cancellationWindowOf(reason);
      if (passed) setTerms(passed);
      else setError(localizeError(reason, i18n));
    } finally {
      setSaving(false);
    }
  }

  let cutoff: string | null = null;
  if (late && typeof terms?.cutoff_minutes === "number") {
    const { unit, count } = cutoffUnit(terms.cutoff_minutes);
    cutoff = unit === "hours" ? t("cancelCutoffHours", { count }) : t("cancelCutoffMinutes", { count });
  }
  const deadline = late && terms?.deadline ? zonedText(terms.deadline, timeZone, locale, "time") : null;

  return (
    <Dialog
      onClose={onClose}
      dismissible={!saving}
      title={late ? t("cancelOverrideTitle") : t("cancelTitle")}
      size="md"
      variant="center"
      testId="class-cancel-booking-dialog"
      footer={
        <>
          <DialogButton tone="ghost" onClick={onClose} disabled={saving}>
            {t("cancelKeep")}
          </DialogButton>
          <DialogButton
            tone="danger"
            onClick={() => void submit()}
            disabled={saving || !terms}
            testId="class-cancel-booking-confirm"
          >
            {late ? t("cancelOverrideConfirm") : t("cancelConfirm")}
          </DialogButton>
        </>
      }
    >
      <div className="space-y-3 text-sm" style={{ color: "var(--text)" }}>
        {!terms && !error ? <p style={{ color: "var(--muted)" }}>{t("cancelChecking")}</p> : null}
        {terms && late ? (
          <p data-testid="class-cancel-booking-late">
            {cutoff
              ? deadline
                ? t("cancelOverrideRuleAt", { cutoff, time: deadline })
                : t("cancelOverrideRule", { cutoff })
              : t("cancelOverrideRulePlain")}
          </p>
        ) : null}
        {terms ? <p>{late ? t("cancelOverrideQuestion", { name }) : t("cancelQuestion", { name })}</p> : null}
        {terms ? (
          <p className="text-xs" style={{ color: "var(--muted)" }}>
            {late ? t("cancelOverrideNote") : t("cancelNote")}
          </p>
        ) : null}
        {error ? <ErrorNotice variant="field">{error}</ErrorNotice> : null}
      </div>
    </Dialog>
  );
}
