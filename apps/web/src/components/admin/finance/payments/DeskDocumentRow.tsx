"use client";

import { useTranslations } from "next-intl";

import type { BillingDetails } from "@/api/fiscal";
import { lookupBuyer } from "@/api/fiscal";
import { BuyerDetailsFields, buyerDraftOf, type BuyerErrors } from "@/components/fiscal/BuyerDetailsFields";

import { deskDocument, type DeskFiscal } from "./receive-payment";

/**
 * ADR-830 (mockup 1A) «Παραστατικό» at the desk: what this payment leaves.
 *
 *   * A member with billing details gets an invoice (their ΑΦΜ shown), with
 *     «Απόδειξη αυτή τη φορά» where the box also issues receipts.
 *   * Without them a receipt, with a quiet «Θέλει τιμολόγιο;» that opens the
 *     billing details form («Κράτα τα για επόμενες πληρωμές»).
 *   * A box that issues only invoices asks for the details first.
 */
const LINK_CLASS = ["text-sm", "font-semibold", "underline-offset-2", "hover:underline"].join(" ");

export function DeskDocumentRow({
  token,
  details,
  fiscal,
  onChange,
  errors,
  showMissing,
  canRemember = true,
}: {
  token: string;
  details: BillingDetails;
  fiscal: DeskFiscal;
  onChange: (next: DeskFiscal) => void;
  errors: BuyerErrors;
  showMissing: boolean;
  /** False for a walk-in (ADR-831): there is no one to keep the details on. */
  canRemember?: boolean;
}) {
  const t = useTranslations("Invoicing");
  const issuance = details.document_issuance;
  const profile = details.profile;
  const document = deskDocument(issuance, Boolean(profile), fiscal);
  if (document === "none" || issuance === "receipts") return null;

  const openForm = () => onChange({ ...fiscal, mode: "invoice", buyer: fiscal.buyer.tax_id ? fiscal.buyer : buyerDraftOf(profile), remember: canRemember && !profile });
  const linkStyle = { color: "var(--primary-strong)" };

  return (
    <div className="space-y-2" data-testid="desk-document">
      <p className="text-xs font-semibold uppercase tracking-[0.16em]" style={{ color: "var(--dim)" }}>{t("document")}</p>
      {fiscal.mode === "invoice" ? (
        <div className="space-y-3 rounded-2xl p-3" style={{ background: "var(--panel-muted)", border: "1px solid var(--border)" }}>
          <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>{t("invoiceTo")}</p>
          <BuyerDetailsFields
            value={fiscal.buyer}
            onChange={(buyer) => onChange({ ...fiscal, buyer })}
            errors={errors}
            lookup={details.lookup ? (taxId) => lookupBuyer(token, taxId) : undefined}
          />
          {canRemember ? (
            <label className="flex items-center gap-2 text-sm" style={{ color: "var(--text-soft)" }}>
              <input
                type="checkbox"
                data-testid="desk-document-remember"
                checked={fiscal.remember}
                onChange={(event) => onChange({ ...fiscal, remember: event.target.checked })}
              />
              {t("rememberDetails")}
            </label>
          ) : null}
          {issuance === "receipts_and_invoices" ? (
            <button type="button" className={LINK_CLASS} style={linkStyle} onClick={() => onChange({ ...fiscal, mode: "auto" })}>
              {t("backToReceipt")}
            </button>
          ) : null}
        </div>
      ) : document === "invoice" ? (
        <p className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm" style={{ color: "var(--text)" }}>
          <span data-testid="desk-document-invoice">{t("invoiceFor", { name: profile?.name ?? "", taxId: profile?.tax_id ?? profile?.vat_number ?? "" })}</span>
          <button type="button" className={LINK_CLASS} style={linkStyle} onClick={openForm}>{t("changeDetails")}</button>
          {issuance === "receipts_and_invoices" ? (
            <button type="button" className={LINK_CLASS} style={linkStyle} onClick={() => onChange({ ...fiscal, mode: "receipt" })} data-testid="desk-document-receipt-once">
              {t("receiptThisTime")}
            </button>
          ) : null}
        </p>
      ) : document === "details_missing" ? (
        <p className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm" style={{ color: showMissing ? "var(--danger)" : "var(--text)" }}>
          <span data-testid="desk-document-missing">{t("detailsRequired")}</span>
          <button type="button" className={LINK_CLASS} style={linkStyle} onClick={openForm}>{t("addDetails")}</button>
        </p>
      ) : (
        <p className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm" style={{ color: "var(--text)" }}>
          <span data-testid="desk-document-receipt">{t("receiptDefault")}</span>
          {profile && fiscal.mode === "receipt" ? (
            <button type="button" className={LINK_CLASS} style={linkStyle} onClick={() => onChange({ ...fiscal, mode: "auto" })}>
              {t("invoiceAsUsual")}
            </button>
          ) : (
            <button type="button" className={LINK_CLASS} style={linkStyle} onClick={openForm} data-testid="desk-document-want-invoice">
              {t("wantsInvoice")}
            </button>
          )}
        </p>
      )}
    </div>
  );
}
