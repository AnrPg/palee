"use client";

import { useMutation, useQueries, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";
import { useState } from "react";

import { issuesInvoices } from "@/api/fiscal";
import { fetchMyBilling, MY_BILLING_QUERY_KEY, type BillingProvider } from "@/api/my-billing";
import {
  deleteMyBillingDetails,
  fetchMyBillingDetails,
  lookupMyBuyer,
  saveMyBillingDetails,
  type MyBillingDetails,
} from "@/api/my-payments";
import {
  BuyerDetailsFields,
  buyerBody,
  buyerDraftOf,
  buyerErrorsFrom,
  buyerFormMessage,
  missingBuyerFields,
  type BuyerDraft,
} from "@/components/fiscal/BuyerDetailsFields";
import { myBillingDetailsKey } from "@/components/payments/CheckoutDocument";
import { CollapsibleSection } from "@/components/profile/CollapsibleSection";
import { useSession } from "@/components/session-provider";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { useUiTranslations } from "@/i18n/ui";
import { useHasBillingProviders } from "@/lib/billing-providers";

/**
 * Προφίλ › Ρυθμίσεις › «Στοιχεία τιμολόγησης» (ADR-830, mockup 3A): the
 * billing details the member's invoices are issued to, one card per box that
 * issues invoices. Kept, the member's payments there get invoices; removed,
 * receipts. Hidden where no box of theirs issues invoices.
 */
export function MyBillingDetailsSection() {
  const t = useTranslations("Invoicing");
  const token = useSession().tokens?.access_token ?? null;
  const { hasBillingProviders: hasProviders } = useHasBillingProviders();
  const billing = useQuery({
    queryKey: MY_BILLING_QUERY_KEY,
    enabled: Boolean(token) && hasProviders,
    queryFn: () => fetchMyBilling(token!),
    staleTime: 60_000,
  });
  const providers = (billing.data?.providers ?? []).filter((provider) => provider.kind === "gym");
  const details = useQueries({
    queries: providers.map((provider) => ({
      queryKey: myBillingDetailsKey(provider.slug),
      enabled: Boolean(token),
      queryFn: () => fetchMyBillingDetails(token!, provider.slug),
      staleTime: 60_000,
    })),
  });
  const invoicing = providers
    .map((provider, index) => ({ provider, details: details[index]?.data }))
    .filter((entry): entry is { provider: BillingProvider; details: MyBillingDetails } => issuesInvoices(entry.details?.document_issuance));

  if (invoicing.length === 0) return null;

  return (
    <CollapsibleSection id="billing-details" title={t("myDetailsTitle")} description={t("myDetailsDescription")}>
      <div className="flex flex-col gap-4">
        {invoicing.map(({ provider, details: current }) => (
          <BoxBillingDetails key={provider.slug} slug={provider.slug} name={provider.name} details={current} showName={invoicing.length > 1} />
        ))}
      </div>
    </CollapsibleSection>
  );
}

function BoxBillingDetails({ slug, name, details, showName }: { slug: string; name: string; details: MyBillingDetails; showName: boolean }) {
  const t = useTranslations("Invoicing");
  const i18n = useUiTranslations();
  const token = useSession().tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  const [draft, setDraft] = useState<BuyerDraft | null>(null);
  const [tried, setTried] = useState(false);
  const value = draft ?? buyerDraftOf(details.profile);
  const done = (data: MyBillingDetails) => {
    queryClient.setQueryData(myBillingDetailsKey(slug), data);
    setDraft(null);
    setTried(false);
  };
  const save = useMutation({ mutationFn: () => saveMyBillingDetails(token!, slug, buyerBody(value)), onSuccess: done });
  const remove = useMutation({ mutationFn: () => deleteMyBillingDetails(token!, slug), onSuccess: done });
  const errors = { ...buyerErrorsFrom(save.error, (key) => t(key)), ...(tried ? missingBuyerFields(value) : {}) };
  const formMessage = buyerFormMessage(save.error ?? remove.error, i18n);

  return (
    <div className="flex flex-col gap-3" data-testid={`my-billing-details-${slug}`}>
      {showName ? <p className="text-sm font-bold" style={{ color: "var(--text)" }}>{name}</p> : null}
      <p className="text-xs" style={{ color: "var(--muted)" }}>
        {details.profile ? t("myDetailsKept") : details.document_issuance === "invoices" ? t("myDetailsRequired") : t("myDetailsNone")}
      </p>
      <BuyerDetailsFields
        value={value}
        onChange={setDraft}
        errors={errors}
        lookup={details.lookup ? (taxId) => lookupMyBuyer(token!, slug, taxId) : undefined}
      />
      <div className="flex flex-wrap items-center gap-3">
        <button
          type="button"
          data-testid="my-billing-details-save"
          disabled={save.isPending || (details.profile !== null && draft === null)}
          onClick={() => {
            setTried(true);
            if (Object.keys(missingBuyerFields(value)).length === 0) save.mutate();
          }}
          className="min-h-10 rounded-full px-4 text-sm font-bold disabled:opacity-50"
          style={{ background: "var(--primary)", border: "1px solid var(--primary)", color: "var(--primary-contrast)" }}
        >
          {save.isPending ? t("saving") : t("save")}
        </button>
        {details.profile ? (
          <button
            type="button"
            data-testid="my-billing-details-remove"
            disabled={remove.isPending}
            onClick={() => remove.mutate()}
            className="text-sm font-semibold underline-offset-2 hover:underline"
            style={{ color: "var(--danger)" }}
          >
            {t("removeDetails")}
          </button>
        ) : null}
        {save.isSuccess && draft === null ? <span className="text-sm" style={{ color: "var(--success)" }}>{t("saved")}</span> : null}
      </div>
      {formMessage ? <ErrorNotice variant="field">{formMessage}</ErrorNotice> : null}
    </div>
  );
}
