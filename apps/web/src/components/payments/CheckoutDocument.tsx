"use client";

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";
import { useState } from "react";

import { issuesInvoices } from "@/api/fiscal";
import { fetchMyBillingDetails, lookupMyBuyer, saveMyBillingDetails, type MyBillingDetails } from "@/api/my-payments";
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

export const myBillingDetailsKey = (slug: string) => ["me", "box", slug, "billing-details"] as const;

/** The member's billing details at one box, and which documents the box issues (ADR-830). */
export function useMyBillingDetails(slug: string) {
  const token = useSession().tokens?.access_token ?? null;
  return useQuery({
    queryKey: myBillingDetailsKey(slug),
    enabled: Boolean(token && slug),
    queryFn: () => fetchMyBillingDetails(token!, slug),
    staleTime: 60_000,
  });
}

/** A box that issues only invoices cannot take money from someone without billing details (ADR-830 β). */
export function checkoutBlocked(details: MyBillingDetails | undefined) {
  return details?.document_issuance === "invoices" && !details.profile;
}

/**
 * ADR-830 (mockup 3A) at checkout: a quiet line, «Παραστατικό: απόδειξη
 * (προεπιλογή) · Χρειάζομαι τιμολόγιο». «Χρειάζομαι τιμολόγιο» opens the
 * billing details, kept for the member's next payments at the box
 * (Προφίλ › Ρυθμίσεις › «Στοιχεία τιμολόγησης»). Shown only where the box
 * issues invoices.
 */
const LINK_CLASS = ["font-semibold", "underline-offset-2", "hover:underline"].join(" ");

export function CheckoutDocument({ slug }: { slug: string }) {
  const t = useTranslations("Invoicing");
  const i18n = useUiTranslations();
  const token = useSession().tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  const details = useMyBillingDetails(slug);
  const [open, setOpen] = useState(false);
  const [draft, setDraft] = useState<BuyerDraft | null>(null);
  const [tried, setTried] = useState(false);
  const save = useMutation({
    mutationFn: (buyer: BuyerDraft) => saveMyBillingDetails(token!, slug, buyerBody(buyer)),
    onSuccess: (data) => {
      queryClient.setQueryData(myBillingDetailsKey(slug), data);
      setOpen(false);
      setTried(false);
    },
  });

  const data = details.data;
  if (!data || !issuesInvoices(data.document_issuance)) return null;
  const profile = data.profile;
  const blocked = checkoutBlocked(data);
  const formOpen = open || blocked;
  const value = draft ?? buyerDraftOf(profile);
  const errors = { ...buyerErrorsFrom(save.error, (key) => t(key)), ...(tried ? missingBuyerFields(value) : {}) };
  const formMessage = buyerFormMessage(save.error, i18n);

  return (
    <div className="flex min-w-0 flex-col gap-2" data-testid="checkout-document">
      {formOpen ? (
        <div className="flex flex-col gap-3 rounded-2xl p-3" style={{ background: "var(--panel-muted)", border: "1px solid var(--border)" }}>
          <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>{blocked ? t("checkoutDetailsRequired") : t("invoiceTo")}</p>
          <BuyerDetailsFields
            value={value}
            onChange={setDraft}
            errors={errors}
            lookup={data.lookup ? (taxId) => lookupMyBuyer(token!, slug, taxId) : undefined}
          />
          <p className="text-xs" style={{ color: "var(--muted)" }}>{t("keptForNext")}</p>
          <div className="flex flex-wrap items-center gap-3">
            <button
              type="button"
              data-testid="checkout-document-save"
              disabled={save.isPending}
              onClick={() => {
                setTried(true);
                if (Object.keys(missingBuyerFields(value)).length === 0) save.mutate(value);
              }}
              className="min-h-10 rounded-full px-4 text-sm font-bold disabled:opacity-50"
              style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
            >
              {save.isPending ? t("saving") : t("useForInvoice")}
            </button>
            {!blocked ? (
              <button type="button" className={`text-sm ${LINK_CLASS}`} style={{ color: "var(--muted)" }} onClick={() => setOpen(false)}>
                {t("cancel")}
              </button>
            ) : null}
          </div>
          {formMessage ? <ErrorNotice variant="field">{formMessage}</ErrorNotice> : null}
        </div>
      ) : (
        <p className="text-xs" style={{ color: "var(--muted)" }}>
          {profile ? (
            <span data-testid="checkout-document-invoice">{t("checkoutInvoice", { name: profile.name ?? "", taxId: profile.tax_id ?? profile.vat_number ?? "" })}</span>
          ) : (
            <span data-testid="checkout-document-receipt">{t("checkoutReceipt")}</span>
          )}
          {" · "}
          <button type="button" className={LINK_CLASS} style={{ color: "var(--primary-strong)" }} onClick={() => setOpen(true)} data-testid="checkout-document-invoice-link">
            {profile ? t("changeDetails") : t("needInvoice")}
          </button>
        </p>
      )}
    </div>
  );
}
