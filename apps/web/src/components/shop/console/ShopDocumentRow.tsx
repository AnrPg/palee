"use client";

import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";
import { useState } from "react";

import { fetchMemberBillingDetails, fetchWalkInBillingDetails, type BillingDetails } from "@/api/fiscal";
import { DeskDocumentRow } from "@/components/admin/finance/payments/DeskDocumentRow";
import { deskDocument, fiscalDocumentRequest, fiscalReady, type DeskFiscal } from "@/components/admin/finance/payments/receive-payment";
import { EMPTY_BUYER, buyerErrorsFrom, missingBuyerFields, type BuyerErrors } from "@/components/fiscal/BuyerDetailsFields";
import { useSession } from "@/components/session-provider";

const START: DeskFiscal = { mode: "auto", buyer: EMPTY_BUYER, remember: true };

/**
 * ADR-831: a walk-in has no billing details to keep and is exempt from
 * «only invoices» (the law still wants a document for their money): their
 * sale gets a receipt unless staff type the company's details.
 */
export function walkInDetails(details: BillingDetails): BillingDetails {
  return details.document_issuance === "invoices" ? { ...details, document_issuance: "receipts_and_invoices" } : details;
}

/**
 * The shop desk's «Παραστατικό» (ADR-831, the ADR-830 row of the finance
 * desk): what the sale leaves for the member, or the walk-in (`userId`
 * null), the body's `fiscal_document`, and whether the sale may go ahead.
 */
export function useShopDocument(userId: string | null, enabled = true) {
  const token = useSession().tokens?.access_token ?? "";
  const query = useQuery({
    queryKey: ["admin", "fiscal", "buyers", userId ? "users" : "walk-in", userId ?? ""],
    enabled: Boolean(token) && enabled,
    queryFn: () => (userId ? fetchMemberBillingDetails(token, userId) : fetchWalkInBillingDetails(token)),
    staleTime: 30_000,
    // Staff without the fiscal pages see no row; the box's rule still applies.
    retry: false,
  });
  const [fiscal, setFiscal] = useState<DeskFiscal>(START);
  const [checked, setChecked] = useState(false);
  const details = query.data ? (userId ? query.data : walkInDetails(query.data)) : null;
  const issuance = details?.document_issuance ?? null;
  const hasProfile = Boolean(details?.profile);

  return {
    token,
    details,
    fiscal,
    setFiscal,
    checked,
    walkIn: !userId,
    /** The document this sale leaves, as the footer says it. */
    document: details ? deskDocument(issuance, hasProfile, fiscal) : ("none" as const),
    request: details ? fiscalDocumentRequest(issuance, fiscal) : null,
    /** Marks the attempt; false while billing details are missing or incomplete. */
    ready: () => {
      setChecked(true);
      return details ? fiscalReady(issuance, hasProfile, fiscal) : true;
    },
    reset: () => {
      setFiscal(START);
      setChecked(false);
    },
  };
}

export type ShopDocument = ReturnType<typeof useShopDocument>;

/** The row itself, under the payment method; nothing where the box issues only receipts or nothing from Palee. */
export function ShopDocumentRow({ document, error }: { document: ShopDocument; error: unknown }) {
  const t = useTranslations("Invoicing");
  if (!document.details) return null;
  const errors: BuyerErrors = {
    ...buyerErrorsFrom(error, (key) => t(key)),
    ...(document.checked && document.fiscal.mode === "invoice" ? missingBuyerFields(document.fiscal.buyer) : {}),
  };
  return (
    <DeskDocumentRow
      token={document.token}
      details={document.details}
      fiscal={document.fiscal}
      onChange={document.setFiscal}
      errors={errors}
      showMissing={document.checked}
      canRemember={!document.walkIn}
    />
  );
}
