"use client";

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";
import { useState } from "react";

import {
  deleteCorporateBillingDetails,
  fetchCorporateBillingDetails,
  issuesInvoices,
  lookupBuyer,
  saveCorporateBillingDetails,
  type BillingDetails,
} from "@/api/fiscal";
import {
  BuyerDetailsFields,
  buyerBody,
  buyerDraftOf,
  buyerErrorsFrom,
  buyerFormMessage,
  missingBuyerFields,
  type BuyerDraft,
} from "@/components/fiscal/BuyerDetailsFields";
import { useSession } from "@/components/session-provider";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { useUiTranslations } from "@/i18n/ui";

/**
 * ADR-830 δ: a corporate client's «Στοιχεία τιμολόγησης». Kept, its period
 * invoices are also the box's legal invoices (myDATA in Greece). Shown only
 * where the box issues invoices; without them the card says the period
 * invoices stay internal.
 */
export function CorporateBillingDetails({ clientId, companyName }: { clientId: string; companyName: string }) {
  const t = useTranslations("Invoicing");
  const i18n = useUiTranslations();
  const token = useSession().tokens?.access_token ?? "";
  const queryClient = useQueryClient();
  const key = ["admin", "fiscal", "buyers", "corporate-clients", clientId];
  const details = useQuery({ queryKey: key, enabled: Boolean(token), queryFn: () => fetchCorporateBillingDetails(token, clientId) });
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState<BuyerDraft | null>(null);
  const [tried, setTried] = useState(false);
  const done = (data: BillingDetails) => {
    queryClient.setQueryData(key, data);
    setEditing(false);
    setDraft(null);
    setTried(false);
  };
  const save = useMutation({ mutationFn: (buyer: BuyerDraft) => saveCorporateBillingDetails(token, clientId, buyerBody(buyer)), onSuccess: done });
  const remove = useMutation({ mutationFn: () => deleteCorporateBillingDetails(token, clientId), onSuccess: done });

  const data = details.data;
  if (!data || !issuesInvoices(data.document_issuance)) return null;
  const profile = data.profile;
  const value = draft ?? buyerDraftOf(profile ?? { name: companyName });
  const errors = { ...buyerErrorsFrom(save.error, (k) => t(k)), ...(tried ? missingBuyerFields(value) : {}) };
  const formMessage = buyerFormMessage(save.error ?? remove.error, i18n);

  return (
    <section className="space-y-2 rounded-2xl p-3" style={{ background: "var(--panel-muted)", border: "1px solid var(--border)" }} data-testid="corporate-billing-details">
      <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>{t("myDetailsTitle")}</p>
      {!editing ? (
        <p className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm" style={{ color: profile ? "var(--text)" : "var(--warning)" }}>
          <span>{profile ? t("corporateKept", { name: profile.name ?? "", taxId: profile.tax_id ?? profile.vat_number ?? "" }) : t("corporateMissing")}</span>
          <button type="button" className="font-semibold underline-offset-2 hover:underline" style={{ color: "var(--primary-strong)" }} onClick={() => setEditing(true)} data-testid="corporate-billing-edit">
            {profile ? t("changeDetails") : t("addDetails")}
          </button>
          {profile ? (
            <button type="button" disabled={remove.isPending} className="font-semibold underline-offset-2 hover:underline" style={{ color: "var(--danger)" }} onClick={() => remove.mutate()}>
              {t("removeDetails")}
            </button>
          ) : null}
        </p>
      ) : (
        <div className="space-y-3">
          <BuyerDetailsFields value={value} onChange={setDraft} errors={errors} lookup={data.lookup ? (taxId) => lookupBuyer(token, taxId) : undefined} />
          <div className="flex flex-wrap items-center gap-3">
            <button
              type="button"
              data-testid="corporate-billing-save"
              disabled={save.isPending}
              onClick={() => {
                setTried(true);
                if (Object.keys(missingBuyerFields(value)).length === 0) save.mutate(value);
              }}
              className="min-h-10 rounded-full px-4 text-sm font-bold disabled:opacity-50"
              style={{ background: "var(--primary)", border: "1px solid var(--primary)", color: "var(--primary-contrast)" }}
            >
              {save.isPending ? t("saving") : t("save")}
            </button>
            <button type="button" className="text-sm font-semibold" style={{ color: "var(--muted)" }} onClick={() => { setEditing(false); setDraft(null); }}>
              {t("cancel")}
            </button>
          </div>
        </div>
      )}
      {formMessage ? <ErrorNotice variant="field">{formMessage}</ErrorNotice> : null}
    </section>
  );
}
