"use client";

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import Link from "next/link";
import { useTranslations } from "next-intl";

import { DOCUMENT_ISSUANCES, fetchFiscalIdentity, saveFiscalIdentity, type DocumentIssuance, type IdentityStatus } from "@/api/fiscal";
import { useSession } from "@/components/session-provider";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { adminHref, useOrganizationSlug } from "@/lib/organization-slug";

import { Card, hintStyle } from "./fiscal-ui";
import { FISCAL_IDENTITY_KEY } from "./identity-model";

/**
 * Settings › Οικονομικά «Τι παραστατικό εκδίδει το box» (ADR-830, mockup 2A):
 * receipts, invoices, both, or none from Palee. Saved on choosing. Before the
 * box's billing details exist it points there; a box that has not chosen yet
 * sees that Palee issues nothing until it does (ζ: no default is picked).
 */
export function DocumentIssuanceCard({ token: given, status }: { token?: string; status?: IdentityStatus }) {
  const t = useTranslations("Invoicing");
  const { tokens } = useSession();
  const token = given ?? tokens?.access_token ?? "";
  const slug = useOrganizationSlug();
  const queryClient = useQueryClient();
  // The billing details page hands its own answer down; Settings asks for it.
  const identity = useQuery({ queryKey: FISCAL_IDENTITY_KEY, enabled: Boolean(token) && !status, queryFn: () => fetchFiscalIdentity(token) });
  const save = useMutation({
    mutationFn: (issuance: DocumentIssuance) => saveFiscalIdentity(token, { document_issuance: issuance }),
    onSuccess: (data) => queryClient.setQueryData(FISCAL_IDENTITY_KEY, data),
  });

  const data = status ?? identity.data;
  if (!data) return identity.isError ? <ErrorNotice>{t("loadFailed")}</ErrorNotice> : null;

  const saved = data.identity;
  const current = save.isPending ? save.variables : (saved?.document_issuance ?? null);
  const greek = saved?.country_code === "GR";

  return (
    <Card testId="document-issuance">
      <div>
        <h2 className="text-base font-extrabold" style={{ color: "var(--text)" }}>{t("issuanceTitle")}</h2>
        <p className="mt-1 text-sm" style={hintStyle}>{greek ? t("issuanceIntroGreece") : t("issuanceIntro")}</p>
      </div>
      {!saved?.country_code ? (
        <Link
          href={adminHref("/admin/settings/billing", slug)}
          className="text-sm font-bold"
          style={{ color: "var(--primary-strong)" }}
          data-testid="document-issuance-needs-identity"
        >
          {t("issuanceNeedsIdentity")} ›
        </Link>
      ) : (
        <fieldset className="grid gap-2 sm:grid-cols-2" disabled={save.isPending}>
          <legend className="sr-only">{t("issuanceTitle")}</legend>
          {DOCUMENT_ISSUANCES.map((issuance) => {
            const checked = current === issuance;
            return (
              <label
                key={issuance}
                data-testid={`document-issuance-${issuance}`}
                className="flex cursor-pointer items-start gap-3 rounded-2xl p-4"
                style={{
                  background: "var(--panel-muted)",
                  border: `1px solid ${checked ? "var(--primary)" : "var(--border)"}`,
                }}
              >
                <input
                  type="radio"
                  name="document-issuance"
                  value={issuance}
                  checked={checked}
                  onChange={() => save.mutate(issuance)}
                />
                <span>
                  <span className="block text-sm font-semibold" style={{ color: "var(--text)" }}>{t(`issuance.${issuance}`)}</span>
                  <span className="mt-1 block text-xs leading-5" style={{ color: "var(--dim)" }}>{t(`issuanceHint.${issuance}`)}</span>
                </span>
              </label>
            );
          })}
        </fieldset>
      )}
      {saved?.country_code && !current ? (
        <p className="text-sm font-semibold" style={{ color: "var(--warning)" }} data-testid="document-issuance-unset">
          {t("issuanceUnset")}
        </p>
      ) : null}
      {save.isError ? <ErrorNotice>{t("saveFailed")}</ErrorNotice> : null}
    </Card>
  );
}
