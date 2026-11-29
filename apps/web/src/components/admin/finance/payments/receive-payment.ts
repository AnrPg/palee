import type { FinanceRecord } from "@/api/finance";
import { issuesInvoices, type DocumentIssuance } from "@/api/fiscal";
import { buyerBody, missingBuyerFields, type BuyerDraft } from "@/components/fiscal/BuyerDetailsFields";

/**
 * ADR-222: «Είσπραξη», money a client handed over at the desk. These are the
 * pure parts of the form: what the money can be for, what it pre-fills, what
 * the box's billing setup will issue and the body sent to
 * `POST /admin/finance/members/:id/payments/receive`.
 */

export const PAYMENT_METHODS = ["cash", "card_manual", "bank_transfer", "other"] as const;
export type PaymentMethod = (typeof PAYMENT_METHODS)[number];

export type InvoicePurpose = { kind: "invoice"; id: string; number: string; amountCents: number; status: string; description: string };

export type PaymentPurpose =
  | InvoicePurpose
  /** ADR-786: one payment for several open charges, a share per ticked charge. */
  | { kind: "charges"; charges: InvoicePurpose[]; amountCents: number }
  | { kind: "package"; id: string; name: string; amountCents: number }
  | { kind: "other" };

/** The document a payment leaves behind; the API decides, this only previews it. */
export type PaymentOutcome = "settles_invoice" | "receipt" | "invoice";

export type ReceivePaymentForm = {
  purpose: string;
  amount: string;
  method: PaymentMethod;
  paidOn: string;
  description: string;
  chargeCategory: string;
  notes: string;
  /** ADR-786: the ticked charges and the amount typed for each (charge id → amount). */
  split: Record<string, string>;
};

export type ReceivePaymentField = "purpose" | "amount_cents" | "payment_method" | "description" | "split";

const OPEN_INVOICE_STATUSES = new Set(["issued", "partially_paid", "overdue"]);

function text(record: FinanceRecord | null | undefined, key: string) {
  const value = record?.[key];
  return value === null || value === undefined ? "" : String(value);
}

function cents(record: FinanceRecord | null | undefined, key: string) {
  const value = record?.[key];
  return typeof value === "number" ? value : Number(value ?? 0) || 0;
}

function invoiceDescription(invoice: FinanceRecord) {
  const lines = ((invoice.lines as FinanceRecord[] | undefined) ?? []).map((line) => text(line, "description")).filter(Boolean);
  return lines.length ? lines.join(" · ") : text(invoice, "notes");
}

/**
 * What the money can be for: with two or more open charges, first all of
 * them together (ADR-786, staff tick which ones it pays); then each open
 * invoice (oldest first, the one to settle first), then their active πακέτα
 * συνδρομής, then anything else staff describe.
 */
export function paymentPurposes(
  profile: FinanceRecord | null | undefined,
  packageName: (subscription: FinanceRecord) => string,
): PaymentPurpose[] {
  const invoices = ((profile?.invoices as FinanceRecord[] | undefined) ?? [])
    .filter((invoice) => OPEN_INVOICE_STATUSES.has(text(invoice, "status")) && cents(invoice, "balance_due_cents") > 0)
    .sort((a, b) => text(a, "due_date").localeCompare(text(b, "due_date")))
    .map<PaymentPurpose>((invoice) => ({
      kind: "invoice",
      id: text(invoice, "id"),
      number: text(invoice, "invoice_number") || text(invoice, "id"),
      amountCents: cents(invoice, "balance_due_cents"),
      status: text(invoice, "status"),
      description: invoiceDescription(invoice),
    }));

  const packages = ((profile?.package_subscriptions as FinanceRecord[] | undefined) ?? [])
    .filter((subscription) => text(subscription, "status") === "active")
    .map<PaymentPurpose>((subscription) => ({
      kind: "package",
      id: text(subscription, "id"),
      name: packageName(subscription),
      amountCents: cents(subscription, "price_cents_snapshot"),
    }));

  const charges = invoices as InvoicePurpose[];
  const together: PaymentPurpose[] =
    charges.length >= 2 ? [{ kind: "charges", charges, amountCents: charges.reduce((sum, charge) => sum + charge.amountCents, 0) }] : [];

  return [...together, ...invoices, ...packages, { kind: "other" }];
}

export function purposeValue(purpose: PaymentPurpose): string {
  if (purpose.kind === "other" || purpose.kind === "charges") return purpose.kind;
  return `${purpose.kind}:${purpose.id}`;
}

export function findPurpose(purposes: PaymentPurpose[], value: string): PaymentPurpose {
  return purposes.find((purpose) => purposeValue(purpose) === value) ?? { kind: "other" };
}

/** «12,50» or «12.50» → 1250; null when it is not an amount above zero. */
export function parseAmountCents(value: string): number | null {
  const normalized = value.trim().replace(/\s/g, "").replace(",", ".");
  if (!/^\d+(\.\d{1,2})?$/.test(normalized)) return null;
  const amount = Math.round(Number(normalized) * 100);
  return amount > 0 ? amount : null;
}

export function amountInput(amountCents: number): string {
  return amountCents > 0 ? (amountCents / 100).toFixed(2) : "";
}

/**
 * A fresh form: the first purpose (the oldest open invoice, if any) and cash.
 * Opened on one charge (ADR-784), that charge is the purpose and the amount
 * starts empty: staff type what is handed over now or press «Εξόφληση όλου».
 */
export function initialForm(purposes: PaymentPurpose[], chosen?: string): ReceivePaymentForm {
  const picked = chosen ? purposes.find((purpose) => purposeValue(purpose) === chosen) : undefined;
  const first = picked ?? purposes[0] ?? { kind: "other" };
  return {
    purpose: purposeValue(first),
    amount: picked || first.kind === "other" || first.kind === "charges" ? "" : amountInput(first.amountCents),
    method: "cash",
    paidOn: "",
    description: "",
    chargeCategory: "",
    notes: "",
    split: {},
  };
}

/** Picking a purpose fills in what is owed for it. */
export function choosePurpose(form: ReceivePaymentForm, purposes: PaymentPurpose[], value: string): ReceivePaymentForm {
  const purpose = findPurpose(purposes, value);
  return {
    ...form,
    purpose: value,
    amount: purpose.kind === "other" ? form.amount : purpose.kind === "charges" ? "" : amountInput(purpose.amountCents),
  };
}

/** ADR-786: ticking a charge fills in all it still owes; unticking drops it. */
export function tickCharge(form: ReceivePaymentForm, charge: InvoicePurpose, on: boolean): ReceivePaymentForm {
  const split = { ...form.split };
  if (on) split[charge.id] = amountInput(charge.amountCents);
  else delete split[charge.id];
  return { ...form, split };
}

/** «Τσέκαρε όλες»: every open charge, each in full. */
export function tickAllCharges(form: ReceivePaymentForm, charges: InvoicePurpose[]): ReceivePaymentForm {
  return { ...form, split: Object.fromEntries(charges.map((charge) => [charge.id, amountInput(charge.amountCents)])) };
}

export type SplitShare = { charge: InvoicePurpose; amountCents: number | null; valid: boolean };

/** The ticked charges, oldest due first, each with its amount and whether it is acceptable. */
export function splitShares(form: ReceivePaymentForm, charges: InvoicePurpose[]): SplitShare[] {
  return charges
    .filter((charge) => charge.id in form.split)
    .map((charge) => {
      const amountCents = parseAmountCents(form.split[charge.id] ?? "");
      return { charge, amountCents, valid: amountCents !== null && amountCents <= charge.amountCents };
    });
}

/** What the person hands over in all: the sum of the ticked shares. */
export function splitTotalCents(shares: SplitShare[]): number {
  return shares.reduce((sum, share) => sum + (share.valid && share.amountCents ? share.amountCents : 0), 0);
}

/** The body of `POST /admin/finance/members/:id/payments/receive-split`. */
export function splitBody(
  form: ReceivePaymentForm,
  shares: SplitShare[],
  idempotencyKey: string,
  fiscalDocument: FinanceRecord | null = null,
): FinanceRecord {
  const body: FinanceRecord = {
    allocations: shares.map((share) => ({ finance_invoice_id: share.charge.id, amount_cents: share.amountCents })),
    payment_method: form.method,
    paid_on: form.paidOn || null,
    notes: form.notes.trim() || null,
    idempotency_key: idempotencyKey,
  };
  if (fiscalDocument) body.fiscal_document = fiscalDocument;
  return body;
}

export function outcome(documentMode: string | null | undefined, purpose: PaymentPurpose): PaymentOutcome {
  if (purpose.kind === "invoice" || purpose.kind === "charges") return "settles_invoice";
  return documentMode === "receipt" ? "receipt" : "invoice";
}

/** What must be filled in before the form can be sent; field → message key. */
export function missingFields(form: ReceivePaymentForm, purpose: PaymentPurpose): Partial<Record<ReceivePaymentField, string>> {
  const missing: Partial<Record<ReceivePaymentField, string>> = {};
  if (purpose.kind === "charges") {
    const shares = splitShares(form, purpose.charges);
    if (shares.length === 0) missing.split = "splitNone";
    else if (shares.some((share) => !share.valid)) missing.split = "splitAmountInvalid";
    return missing;
  }
  const amountCents = parseAmountCents(form.amount);
  if (amountCents === null) missing.amount_cents = "amountInvalid";
  else if (purpose.kind === "invoice" && amountCents > purpose.amountCents) missing.amount_cents = "amountAboveBalance";
  if (purpose.kind === "other" && !form.description.trim()) missing.description = "descriptionRequired";
  return missing;
}

/** ADR-340: a card surcharge on «Κάρτα στο POS», with the card facts the law read. */
export type DeskSurcharge = { cents: number; card: Record<string, unknown> };

/**
 * ADR-830 (mockup 1A): the document this one payment leaves. `auto` follows
 * the box and the member's kept billing details; staff may give a receipt
 * once to a member who has them, or type billing details for an invoice
 * (and keep them for next time).
 */
export type DeskFiscal = { mode: "auto" | "receipt" | "invoice"; buyer: BuyerDraft; remember: boolean };

export type DeskDocument = "none" | "receipt" | "invoice" | "details_missing";

export function deskDocument(issuance: DocumentIssuance | null | undefined, hasProfile: boolean, fiscal: DeskFiscal): DeskDocument {
  if (issuance !== "receipts" && !issuesInvoices(issuance)) return "none";
  if (issuance === "receipts") return "receipt";
  if (fiscal.mode === "invoice") return "invoice";
  if (fiscal.mode === "receipt" && issuance === "receipts_and_invoices") return "receipt";
  if (hasProfile) return "invoice";
  return issuance === "invoices" ? "details_missing" : "receipt";
}

/** The `fiscal_document` of the body: nil follows the box and the member's billing details. */
export function fiscalDocumentRequest(issuance: DocumentIssuance | null | undefined, fiscal: DeskFiscal): FinanceRecord | null {
  if (!issuesInvoices(issuance)) return null;
  if (fiscal.mode === "invoice") return { kind: "invoice", buyer: buyerBody(fiscal.buyer), remember: fiscal.remember };
  if (fiscal.mode === "receipt" && issuance === "receipts_and_invoices") return { kind: "receipt" };
  return null;
}

/** Whether the payment can be recorded as far as its document goes. */
export function fiscalReady(issuance: DocumentIssuance | null | undefined, hasProfile: boolean, fiscal: DeskFiscal): boolean {
  const document = deskDocument(issuance, hasProfile, fiscal);
  if (document === "details_missing") return false;
  if (fiscal.mode === "invoice") return Object.keys(missingBuyerFields(fiscal.buyer)).length === 0;
  return true;
}

export function receiveBody(
  form: ReceivePaymentForm,
  purpose: PaymentPurpose,
  idempotencyKey: string,
  surcharge: DeskSurcharge | null = null,
  fiscalDocument: FinanceRecord | null = null,
): FinanceRecord {
  const body: FinanceRecord = {
    amount_cents: parseAmountCents(form.amount),
    payment_method: form.method,
    paid_on: form.paidOn || null,
    notes: form.notes.trim() || null,
    idempotency_key: idempotencyKey,
  };
  if (purpose.kind === "invoice") body.finance_invoice_id = purpose.id;
  if (purpose.kind === "package") body.membership_package_subscription_id = purpose.id;
  if (purpose.kind === "other") {
    body.description = form.description.trim();
    if (form.chargeCategory) body.charge_category = form.chargeCategory;
  }
  // Only a card on the box's own POS carries a surcharge (the API refuses it elsewhere).
  if (surcharge && surcharge.cents > 0 && form.method === "card_manual") {
    body.surcharge_cents = surcharge.cents;
    body.card = surcharge.card;
  }
  if (fiscalDocument) body.fiscal_document = fiscalDocument;
  return body;
}

/** The form field an API error belongs to, so its reason shows under it. */
export function fieldForErrorCode(code: string | undefined): ReceivePaymentField | null {
  switch (code) {
    case "invalid_payment_amount":
    case "payment_exceeds_invoice_balance":
      return "amount_cents";
    case "invalid_payment_method":
      return "payment_method";
    case "payment_purpose_required":
      return "description";
    case "invoice_already_paid":
    case "invoice_void":
    case "invoice_not_issued":
      return "purpose";
    default:
      return null;
  }
}
