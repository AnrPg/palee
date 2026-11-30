"use client";

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import {
  decideRelationRequest,
  fetchStaffRelationRequests,
  STAFF_RELATION_REQUESTS_KEY,
  type StaffBoxRelationRequest,
} from "@/api/box-relations";
import { useRelationLabel } from "@/components/box-relation/RelationCards";
import { clientErrorMessage } from "@/components/client/errors";
import { useSession } from "@/components/session-provider";
import { PersonAvatar } from "@/components/social/PersonAvatar";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { useUiTranslations } from "@/i18n/ui";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { SPARK_GO_STYLE } from "@/lib/spark";

/**
 * ADR-871: Μέλη › «Θέλουν να αλλάξουν σχέση». Clients who asked for another
 * relation with the box (Μέλος box, Online αθλητής, both) that their
 * packages do not cover yet; accept or decline each. Shown only while
 * someone waits.
 */
export function RelationRequestsCard({ providerKind, onDecided }: { providerKind?: string | null; onDecided?: () => void }) {
  const t = useTranslations("TrainingRelation");
  const { tokens } = useSession();
  const token = tokens?.access_token ?? "";
  const requests = useQuery({
    queryKey: STAFF_RELATION_REQUESTS_KEY,
    queryFn: () => fetchStaffRelationRequests(token),
    enabled: Boolean(token),
  });
  const rows = requests.data ?? [];
  if (rows.length === 0) return null;

  return (
    <section
      aria-labelledby="relation-requests-title"
      className="flex flex-col gap-3 rounded-2xl p-4"
      style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
      data-testid="relation-requests"
    >
      <h2 id="relation-requests-title" className="text-base font-bold" style={{ color: "var(--text)" }}>
        {t("staffTitle", { count: rows.length })}
      </h2>
      <ul className="flex flex-col gap-2">
        {rows.map((request) => (
          <RelationRequestRow key={request.id} request={request} providerKind={providerKind} onDecided={onDecided} />
        ))}
      </ul>
    </section>
  );
}

function RelationRequestRow({
  request,
  providerKind,
  onDecided,
}: {
  request: StaffBoxRelationRequest;
  providerKind?: string | null;
  onDecided?: () => void;
}) {
  const t = useTranslations("TrainingRelation");
  const tUi = useUiTranslations();
  const locale = useUiLocale();
  const label = useRelationLabel();
  const { tokens } = useSession();
  const queryClient = useQueryClient();
  const decide = useMutation({
    mutationFn: (decision: "accept" | "decline") => decideRelationRequest(tokens!.access_token, request.id, decision),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: STAFF_RELATION_REQUESTS_KEY });
      onDecided?.();
    },
  });
  const name = request.person?.nickname ?? t("staffSomeone");
  const asked = new Intl.DateTimeFormat(locale, { dateStyle: "medium" }).format(new Date(request.requested_at));
  const to = label(request.to_relation, providerKind);
  const from = request.from_relation ? label(request.from_relation, providerKind) : null;
  const starts = request.starts_on
    ? new Intl.DateTimeFormat(locale, { dateStyle: "medium", timeZone: "UTC" }).format(new Date(`${request.starts_on}T00:00:00Z`))
    : null;

  return (
    <li className="flex flex-col gap-2 rounded-xl p-3 sm:flex-row sm:items-center" style={{ background: "var(--panel-muted)" }}>
      <span className="flex min-w-0 flex-1 items-center gap-3">
        <PersonAvatar name={name} url={request.person?.avatar_url} personId={request.person?.id} size={36} />
        <span className="min-w-0">
          <span className="block truncate text-sm font-bold" style={{ color: "var(--text)" }}>{name}</span>
          <span className="block text-xs" style={{ color: "var(--text-soft)" }}>
            {from ? t("staffChange", { from, to }) : t("staffWants", { to })}
          </span>
          <span className="block truncate text-xs" style={{ color: "var(--dim)" }}>
            {[t("staffAsked", { date: asked }), starts ? t("staffStarts", { date: starts }) : null].filter(Boolean).join(" · ")}
          </span>
        </span>
      </span>
      <span className="flex flex-wrap justify-end gap-2">
        <button
          type="button"
          disabled={decide.isPending}
          onClick={() => decide.mutate("decline")}
          className="min-h-10 flex-1 rounded-xl px-3 text-sm font-semibold disabled:opacity-50 sm:flex-none"
          style={{ border: "1px solid var(--border)", color: "var(--text)" }}
          aria-label={t("staffDeclineNamed", { name })}
        >
          {t("staffDecline")}
        </button>
        <button
          type="button"
          disabled={decide.isPending}
          onClick={() => decide.mutate("accept")}
          className="min-h-10 flex-1 rounded-xl px-3 text-sm font-bold disabled:opacity-50 sm:flex-none"
          style={SPARK_GO_STYLE}
          aria-label={t("staffAcceptNamed", { name })}
        >
          {t("staffAccept")}
        </button>
      </span>
      {decide.error ? <ErrorNotice>{clientErrorMessage(decide.error, tUi)}</ErrorNotice> : null}
    </li>
  );
}
