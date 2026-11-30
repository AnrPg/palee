"use client";

import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";
import { useState } from "react";

import {
  cancelBoxRelationRequest,
  changeBoxRelation,
  dropsClasses,
  MY_BOX_RELATIONS_KEY,
  type BoxRelation,
  type BoxRelationOutcome,
  type MyBoxRelation,
} from "@/api/box-relations";
import { clientErrorMessage } from "@/components/client/errors";
import { useSession } from "@/components/session-provider";
import { Dialog } from "@/components/ui/Dialog";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { useUiTranslations } from "@/i18n/ui";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { SPARK_GO_STYLE } from "@/lib/spark";

import { RelationCards, useRelationLabel } from "./RelationCards";

function formatDay(locale: string, day: string) {
  // A calendar day, shown as itself whatever the device's time zone.
  return new Intl.DateTimeFormat(locale, { dateStyle: "medium", timeZone: "UTC" }).format(new Date(`${day}T00:00:00Z`));
}

/**
 * Εγώ › Τα box και τα clubs μου › «Αλλαγή» (ADR-871): the person picks how
 * they train with one box. It changes at once when their active packages
 * cover it, otherwise the box gets a request. Dropping the classes warns
 * that bookings get cancelled, with a quiet «Ξεκίνα μετά τις κρατήσεις
 * σου» that waits for the last one.
 */
export function RelationSheet({ box, onClose }: { box: MyBoxRelation; onClose: () => void }) {
  const t = useTranslations("TrainingRelation");
  const tUi = useUiTranslations();
  const locale = useUiLocale();
  const label = useRelationLabel();
  const { tokens } = useSession();
  const token = tokens?.access_token ?? "";
  const queryClient = useQueryClient();
  const kind = box.organization.provider_kind;
  const name = box.organization.name;
  const [choice, setChoice] = useState<BoxRelation>(box.relation);
  const [afterBookings, setAfterBookings] = useState(false);
  const [outcome, setOutcome] = useState<{ outcome: BoxRelationOutcome; box: MyBoxRelation | null } | null>(null);

  const settle = async () => {
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: MY_BOX_RELATIONS_KEY }),
      queryClient.invalidateQueries({ queryKey: ["organization-memberships"] }),
    ]);
  };
  const change = useMutation({
    mutationFn: () => changeBoxRelation(token, box.organization.slug, choice, afterBookings),
    onSuccess: async (response) => {
      setOutcome(response);
      await settle();
    },
  });
  const cancel = useMutation({
    mutationFn: () => cancelBoxRelationRequest(token, box.organization.slug),
    onSuccess: settle,
  });
  const error = change.error ?? cancel.error;
  const request = box.request;
  const drops = dropsClasses(box.relation, choice);

  if (outcome) {
    const shown = outcome.box?.request?.starts_on ?? null;
    return (
      <Dialog onClose={onClose} title={t("sheetTitle", { box: name })} size="sm" variant="sheet" testId="relation-sheet">
        <div className="flex flex-col gap-3">
          <p role="status" className="text-sm" style={{ color: "var(--text)" }} data-testid="relation-outcome">
            {outcome.outcome === "changed"
              ? t("outcomeChanged", { relation: label(choice, kind) })
              : outcome.outcome === "scheduled" && shown
                ? t("outcomeScheduled", { relation: label(choice, kind), date: formatDay(locale, shown) })
                : t("outcomeRequested")}
          </p>
          <button
            type="button"
            onClick={onClose}
            className="min-h-11 rounded-2xl px-4 text-sm font-bold"
            style={{ border: "1px solid var(--border)", color: "var(--text)" }}
          >
            {t("done")}
          </button>
        </div>
      </Dialog>
    );
  }

  return (
    <Dialog onClose={onClose} title={t("sheetTitle", { box: name })} size="sm" variant="sheet" testId="relation-sheet">
      <div className="flex min-w-0 flex-col gap-3">
        {request ? (
          <div className="flex flex-col gap-2 rounded-2xl p-3" style={{ background: "var(--panel-raised)" }} data-testid="relation-request">
            <p className="text-sm" style={{ color: "var(--text)" }}>
              {request.status === "scheduled" && request.starts_on
                ? t("requestScheduled", { relation: label(request.to_relation, kind), date: formatDay(locale, request.starts_on) })
                : t("requestWaiting", { relation: label(request.to_relation, kind) })}
            </p>
            <button
              type="button"
              disabled={cancel.isPending}
              onClick={() => cancel.mutate()}
              className="min-h-10 self-start rounded-xl px-3 text-sm font-semibold disabled:opacity-50"
              style={{ border: "1px solid var(--border)", color: "var(--text)" }}
            >
              {t("cancelRequest")}
            </button>
          </div>
        ) : (
          <>
            <RelationCards
              value={choice}
              onChange={(relation) => {
                setChoice(relation);
                setAfterBookings(false);
              }}
              kind={kind}
              offersOnline={box.offers_online}
              current={box.relation}
              legend={t("chooseLegend", { box: name })}
            />
            {drops ? (
              <div className="flex flex-col gap-1" data-testid="relation-drops-classes">
                <p className="text-sm" style={{ color: "var(--amber)" }}>
                  {afterBookings && box.after_bookings_on
                    ? t("startsAfterBookings", { date: formatDay(locale, box.after_bookings_on) })
                    : t(kind === "coach" ? "dropsSessionsWarning" : "dropsClassesWarning")}
                </p>
                {box.after_bookings_on ? (
                  <button
                    type="button"
                    onClick={() => setAfterBookings((value) => !value)}
                    className="self-start text-xs underline"
                    style={{ color: "var(--dim)" }}
                    aria-pressed={afterBookings}
                    data-testid="relation-after-bookings"
                  >
                    {afterBookings ? t("startNow") : t("startAfterBookings")}
                  </button>
                ) : null}
              </div>
            ) : null}
            <p className="text-xs" style={{ color: "var(--dim)" }}>{t("howItChanges")}</p>
            <button
              type="button"
              disabled={change.isPending || choice === box.relation}
              onClick={() => change.mutate()}
              className="min-h-11 rounded-2xl px-4 text-sm font-extrabold disabled:opacity-50"
              style={SPARK_GO_STYLE}
              data-testid="relation-save"
            >
              {t("save")}
            </button>
          </>
        )}
        {error ? <ErrorNotice>{clientErrorMessage(error, tUi)}</ErrorNotice> : null}
      </div>
    </Dialog>
  );
}
