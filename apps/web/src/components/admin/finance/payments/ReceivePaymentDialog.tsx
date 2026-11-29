"use client";

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";
import { useCallback, useId, useMemo, useRef, useState, type CSSProperties, type ReactNode } from "react";

import { MoneyConfirmDialog, useMoneyConfirmation } from "@/components/admin/finance/shared/MoneyConfirm";
import { ApiError } from "@/api/client";
import {
  fetchFinanceMember,
  getInvoiceUploadUrl,
  receiveFinancePayment,
  receiveFinanceSplitPayment,
  type FinanceRecord,
  type ReceivedPayment,
  type ReceivedSplitPayment,
} from "@/api/finance";
import { fetchMemberBillingDetails } from "@/api/fiscal";
import { fetchAdminSettings } from "@/api/settings";
import { EMPTY_BUYER, buyerErrorsFrom, missingBuyerFields, type BuyerErrors } from "@/components/fiscal/BuyerDetailsFields";
import { ChargeCategorySelect } from "@/components/admin/finance/shared/ChargeCategorySelect";
import { useSession } from "@/components/session-provider";
import { DateInput } from "@/components/ui/DateInput";
import { Dialog, DialogButton } from "@/components/ui/Dialog";
import { ErrorNotice, FieldError } from "@/components/ui/ErrorNotice";
import { Select } from "@/components/ui/Select";
import { localizeError } from "@/i18n/presentation";
import { useUiTranslations } from "@/i18n/ui";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { fieldBorder, invalidFieldProps } from "@/lib/form-errors";

import type { DeskCardKind } from "@/components/admin/payments/card-surcharge";

import { DeskDocumentRow } from "./DeskDocumentRow";
import { DeskSurchargeQuestion } from "./DeskSurchargeQuestion";
import { downloadExportDocument, receiptDocument } from "./receipt-pdf";
import {
  PAYMENT_METHODS,
  amountInput,
  choosePurpose,
  deskDocument,
  fieldForErrorCode,
  findPurpose,
  fiscalDocumentRequest,
  fiscalReady,
  initialForm,
  missingFields,
  outcome,
  parseAmountCents,
  paymentPurposes,
  purposeValue,
  receiveBody,
  splitBody,
  splitShares,
  splitTotalCents,
  tickAllCharges,
  tickCharge,
  type DeskFiscal,
  type InvoicePurpose,
  type DeskSurcharge,
  type PaymentPurpose,
  type ReceivePaymentField,
  type ReceivePaymentForm,
} from "./receive-payment";

const CONTROL: CSSProperties = { background: "var(--panel)", color: "var(--text)" };

function subscriptionName(subscription: FinanceRecord) {
  return String(subscription.package_name ?? subscription.package_code_snapshot ?? subscription.package_family_snapshot ?? "");
}

/**
 * ADR-222: «Καταγραφή πληρωμής». Staff record money a client handed over and
 * get the document the box's billing setup calls for. Opened from the
 * client's ledger row and from their finance panel.
 */
export function ReceivePaymentDialog({
  userId,
  nickname,
  onClose,
  chargeId,
}: {
  userId: string;
  nickname: string;
  onClose: () => void;
  /**
   * ADR-784 (ANR pick 2β): opened from one charge's «Πληρωμή». The money goes
   * to that charge; the amount starts empty so staff type what is handed over
   * now, and «Εξόφληση όλου» fills in what is left.
   */
  chargeId?: string;
}) {
  const t = useTranslations("ReceivePayment");
  const tInvoicing = useTranslations("Invoicing");
  const i18n = useUiTranslations();
  const uiLocale = useUiLocale();
  const { tokens } = useSession();
  const token = tokens?.access_token ?? "";
  const queryClient = useQueryClient();
  const ids = useId();

  const profileQuery = useQuery({
    queryKey: ["admin", "finance", "member-profile", userId],
    enabled: Boolean(token && userId),
    queryFn: () => fetchFinanceMember(token, userId),
  });
  const settingsQuery = useQuery({
    queryKey: ["admin", "settings"],
    enabled: Boolean(token),
    queryFn: () => fetchAdminSettings(token),
  });
  // ADR-830: which documents the box issues and the member's billing details.
  const billingQuery = useQuery({
    queryKey: ["admin", "fiscal", "buyers", "users", userId],
    enabled: Boolean(token && userId),
    queryFn: () => fetchMemberBillingDetails(token, userId),
  });
  const [fiscal, setFiscal] = useState<DeskFiscal>({ mode: "auto", buyer: EMPTY_BUYER, remember: true });
  const issuance = billingQuery.data?.document_issuance ?? null;
  const hasProfile = Boolean(billingQuery.data?.profile);

  const purposes = useMemo(() => paymentPurposes(profileQuery.data, subscriptionName), [profileQuery.data]);
  const [draft, setDraft] = useState<ReceivePaymentForm | null>(null);
  const form = draft ?? initialForm(purposes, chargeId ? `invoice:${chargeId}` : undefined);
  const purpose = findPurpose(purposes, form.purpose);
  const documentMode = settingsQuery.data?.finance.document_mode;
  // One key per payment being entered: a retry or a double press records it once.
  const [idempotencyKey] = useState(() => crypto.randomUUID());
  const [checked, setChecked] = useState(false);
  const [received, setReceived] = useState<ReceivedPayment | null>(null);
  const [splitReceived, setSplitReceived] = useState<ReceivedSplitPayment | null>(null);
  // ADR-340: «Τι κάρτα έδωσε;» for «Κάρτα στο POS»; «Δεν ξέρω» adds nothing.
  const [cardKind, setCardKind] = useState<DeskCardKind>("unknown");
  const [surcharge, setSurcharge] = useState<DeskSurcharge | null>(null);
  const onSurcharge = useCallback((next: DeskSurcharge | null) => setSurcharge(next), []);
  // ADR-786: one payment for several ticked charges; the total adds itself up.
  const shares = purpose.kind === "charges" ? splitShares(form, purpose.charges) : [];
  const amountCents = purpose.kind === "charges" ? splitTotalCents(shares) || null : parseAmountCents(form.amount);

  const money = (cents: number, currency = "EUR") =>
    new Intl.NumberFormat(uiLocale, { style: "currency", currency }).format(cents / 100);

  const mutation = useMutation({
    mutationFn: async (): Promise<{ kind: "split"; split: ReceivedSplitPayment } | { kind: "single"; received: ReceivedPayment }> =>
      purpose.kind === "charges"
        ? {
            kind: "split",
            split: (await receiveFinanceSplitPayment(token, userId, splitBody(form, shares, idempotencyKey, fiscalDocumentRequest(issuance, fiscal)))).split,
          }
        : {
            kind: "single",
            received: (await receiveFinancePayment(token, userId, receiveBody(form, purpose, idempotencyKey, surcharge, fiscalDocumentRequest(issuance, fiscal))))
              .received,
          },
    onSuccess: async (result) => {
      if (result.kind === "split") setSplitReceived(result.split);
      else setReceived(result.received);
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ["admin", "finance"] }),
        queryClient.invalidateQueries({ queryKey: ["admin", "dashboard"] }),
        queryClient.invalidateQueries({ queryKey: ["admin", "analytics"] }),
        queryClient.invalidateQueries({ queryKey: ["admin", "users", userId, "finance"] }),
        queryClient.invalidateQueries({ queryKey: ["admin", "fiscal"] }),
      ]);
    },
  });

  const update = (patch: Partial<ReceivePaymentForm>) => setDraft({ ...form, ...patch });

  // ADR-214: the reason sits under the field it belongs to; anything else is
  // one notice inside the dialog.
  const missing = checked ? missingFields(form, purpose) : {};
  const errorCode = mutation.error instanceof ApiError ? mutation.error.payload.code : undefined;
  const errorField = mutation.error ? fieldForErrorCode(errorCode) : null;
  // In a split the shares hold the amounts and the charges, so their reasons sit there.
  const serverField = purpose.kind === "charges" && (errorField === "amount_cents" || errorField === "purpose") ? "split" : errorField;
  const serverMessage = mutation.error ? localizeError(mutation.error, i18n) : null;
  const fieldMessage = (field: ReceivePaymentField) =>
    (missing[field] ? t(missing[field]!) : null) ?? (serverField === field ? serverMessage : null);
  const buyerServerErrors = buyerErrorsFrom(mutation.error, (key) => tInvoicing(key));
  const formMessage = mutation.error && !serverField && Object.keys(buyerServerErrors).length === 0 ? serverMessage : null;
  const buyerErrors: BuyerErrors = {
    ...buyerServerErrors,
    ...(checked && fiscal.mode === "invoice" ? missingBuyerFields(fiscal.buyer) : {}),
  };

  // ADR-795: «Έλαβες πραγματικά τα χρήματα;» unless skipped for today.
  const confirmation = useMoneyConfirmation("record_payment");
  const [confirming, setConfirming] = useState(false);

  function submit() {
    setChecked(true);
    if (Object.keys(missingFields(form, purpose)).length > 0) return;
    if (!fiscalReady(issuance, hasProfile, fiscal)) return;
    if (confirmation.ask) setConfirming(true);
    else mutation.mutate();
  }

  if (received) {
    return <ReceivedView received={received} nickname={nickname} money={money} onClose={onClose} />;
  }

  if (splitReceived) {
    return <SplitReceivedView split={splitReceived} nickname={nickname} money={money} onClose={onClose} />;
  }

  if (confirming) {
    return (
      <MoneyConfirmDialog
        kind="record_payment"
        amount={money(amountCents ?? 0)}
        detail={<p>{nickname} · {t(`method_${form.method}`)}</p>}
        wayOut={
          purpose.kind === "package"
            ? { text: t("confirmPackageWayOut", { name: purpose.name || t("packageFallback") }), action: t("confirmPackageWayOutAction"), onChoose: onClose }
            : undefined
        }
        pending={mutation.isPending}
        onBack={() => setConfirming(false)}
        onConfirm={() => {
          setConfirming(false);
          mutation.mutate();
        }}
      />
    );
  }

  const purposeLabel = (option: PaymentPurpose) => {
    if (option.kind === "charges") return t("purposeCharges", { count: option.charges.length, amount: money(option.amountCents) });
    if (option.kind === "invoice") return t("purposeInvoice", { number: option.number, amount: money(option.amountCents) });
    if (option.kind === "package") return t("purposePackage", { name: option.name || t("packageFallback"), amount: money(option.amountCents) });
    return t("purposeOther");
  };
  const next = outcome(documentMode, purpose);
  const fiscalNext = deskDocument(issuance, hasProfile, fiscal);

  return (
    <Dialog
      onClose={onClose}
      title={t("title")}
      description={nickname}
      size="md"
      variant="center"
      dismissible={!mutation.isPending}
      testId="receive-payment"
      onSubmit={(event) => {
        event.preventDefault();
        submit();
      }}
      error={formMessage ? <ErrorNotice variant="field">{formMessage}</ErrorNotice> : null}
      footerStart={
        <p className="text-xs leading-5" style={{ color: "var(--dim)" }} data-testid="receive-payment-outcome">
          {purpose.kind === "charges"
            ? t("outcomeSplit")
            : next === "settles_invoice" && purpose.kind === "invoice"
            ? t("outcomeSettlesInvoice", { number: purpose.number })
            : fiscalNext === "receipt"
              ? tInvoicing("outcomeFiscalReceipt")
              : fiscalNext === "invoice"
                ? tInvoicing("outcomeFiscalInvoice")
                : next === "receipt"
                  ? t("outcomeReceipt")
                  : t("outcomeInvoice")}
        </p>
      }
      footer={
        <DialogButton type="submit" tone="primary" disabled={mutation.isPending || profileQuery.isLoading}>
          {mutation.isPending ? t("saving") : t("save")}
        </DialogButton>
      }
    >
      {profileQuery.isLoading ? (
        <p className="text-sm" style={{ color: "var(--dim)" }}>{i18n("loading33ce417")}</p>
      ) : (
        <div className="space-y-4">
          <FormRow label={t("purpose")} errorId={`${ids}-purpose`} error={fieldMessage("purpose")}>
            <Select
              aria-label={t("purpose")}
              className="w-full rounded-xl px-3 py-2.5 text-sm"
              style={{ ...CONTROL, border: fieldBorder(fieldMessage("purpose")) }}
              value={purposeValue(purpose)}
              onValueChange={(value) => setDraft(choosePurpose(form, purposes, value))}
              {...invalidFieldProps(fieldMessage("purpose"), `${ids}-purpose`)}
            >
              {purposes.map((option) => (
                <option key={purposeValue(option)} value={purposeValue(option)}>
                  {purposeLabel(option)}
                </option>
              ))}
            </Select>
          </FormRow>

          {purpose.kind === "other" ? (
            <>
              <FormRow label={t("description")} errorId={`${ids}-description`} error={fieldMessage("description")}>
                <input
                  aria-label={t("description")}
                  className="w-full rounded-xl px-3 py-2.5 text-sm outline-none"
                  style={{ ...CONTROL, border: fieldBorder(fieldMessage("description")) }}
                  value={form.description}
                  maxLength={500}
                  onChange={(event) => update({ description: event.target.value })}
                  {...invalidFieldProps(fieldMessage("description"), `${ids}-description`)}
                />
              </FormRow>
              <FormRow label={i18n("admChargeCategory")}>
                <ChargeCategorySelect
                  className="w-full rounded-xl px-3 py-2.5 text-sm"
                  style={{ ...CONTROL, border: "1px solid var(--border)" }}
                  value={form.chargeCategory}
                  onChange={(chargeCategory) => update({ chargeCategory })}
                />
              </FormRow>
            </>
          ) : null}

          {purpose.kind === "charges" ? (
            <SplitCharges
              charges={purpose.charges}
              form={form}
              money={money}
              error={fieldMessage("split")}
              errorId={`${ids}-split`}
              onChange={setDraft}
            />
          ) : (
          <FormRow label={t("amount")} errorId={`${ids}-amount`} error={fieldMessage("amount_cents")}>
            <input
              aria-label={t("amount")}
              className="w-full rounded-xl px-3 py-2.5 text-sm outline-none"
              style={{ ...CONTROL, border: fieldBorder(fieldMessage("amount_cents")) }}
              inputMode="decimal"
              value={form.amount}
              onChange={(event) => update({ amount: event.target.value })}
              {...invalidFieldProps(fieldMessage("amount_cents"), `${ids}-amount`)}
            />
            {purpose.kind !== "other" && purpose.amountCents > 0 ? (
              <button
                type="button"
                className="mt-2 rounded-full px-3.5 py-2 text-sm font-semibold"
                style={{ background: "transparent", color: "var(--text)", border: "1px solid var(--border)" }}
                onClick={() => update({ amount: amountInput(purpose.amountCents) })}
                data-testid="receive-payment-full"
              >
                {t("payInFull", { amount: money(purpose.amountCents) })}
              </button>
            ) : null}
          </FormRow>
          )}

          <FormRow label={t("method")} errorId={`${ids}-method`} error={fieldMessage("payment_method")}>
            <div role="radiogroup" aria-label={t("method")} className="flex flex-wrap gap-2">
              {PAYMENT_METHODS.map((method) => {
                const on = form.method === method;
                return (
                  <button
                    key={method}
                    type="button"
                    role="radio"
                    aria-checked={on}
                    onClick={() => update({ method })}
                    className="rounded-full px-3.5 py-2 text-sm font-semibold"
                    style={
                      on
                        ? { background: "var(--primary)", color: "var(--primary-contrast)", border: "1px solid var(--primary)" }
                        : { background: "transparent", color: "var(--text-soft)", border: "1px solid var(--border)" }
                    }
                  >
                    {t(`method_${method}`)}
                  </button>
                );
              })}
            </div>
          </FormRow>

          {form.method === "card_manual" && amountCents !== null && purpose.kind !== "charges" ? (
            <DeskSurchargeQuestion amountCents={amountCents} currency="EUR" kind={cardKind} onKind={setCardKind} onSurcharge={onSurcharge} />
          ) : null}

          <FormRow label={t("paidOn")} hint={t("paidOnHint")}>
            <DateInput
              aria-label={t("paidOn")}
              className="w-full rounded-xl px-3 py-2.5 text-sm"
              style={{ ...CONTROL, border: "1px solid var(--border)" }}
              value={form.paidOn}
              onValueChange={(paidOn) => update({ paidOn })}
            />
          </FormRow>

          {billingQuery.data ? (
            <DeskDocumentRow
              token={token}
              details={billingQuery.data}
              fiscal={fiscal}
              onChange={setFiscal}
              errors={buyerErrors}
              showMissing={checked}
            />
          ) : null}

          <FormRow label={t("notes")}>
            <input
              aria-label={t("notes")}
              className="w-full rounded-xl px-3 py-2.5 text-sm outline-none"
              style={{ ...CONTROL, border: "1px solid var(--border)" }}
              value={form.notes}
              onChange={(event) => update({ notes: event.target.value })}
            />
          </FormRow>
        </div>
      )}
    </Dialog>
  );
}

/**
 * ADR-786 (ANR pick B): the open charges, oldest due first. Ticking one
 * fills in all it still owes; staff may type less. The total is the sum.
 */
function SplitCharges({
  charges,
  form,
  money,
  error,
  errorId,
  onChange,
}: {
  charges: InvoicePurpose[];
  form: ReceivePaymentForm;
  money: (cents: number) => string;
  error: string | null;
  errorId: string;
  onChange: (form: ReceivePaymentForm) => void;
}) {
  const t = useTranslations("ReceivePayment");
  const shares = splitShares(form, charges);
  const total = splitTotalCents(shares);
  const owed = charges.reduce((sum, charge) => sum + charge.amountCents, 0);

  return (
    <FormRow label={t("splitLabel")} errorId={errorId} error={error}>
      <div className="space-y-2" data-testid="receive-payment-split">
        {charges.map((charge) => {
          const ticked = charge.id in form.split;
          const share = shares.find((item) => item.charge.id === charge.id);
          const name = charge.description || charge.number;
          return (
            <div
              key={charge.id}
              className="flex flex-wrap items-center gap-3 rounded-xl px-3 py-2.5"
              style={{ background: "var(--panel-muted)", border: "1px solid var(--border)" }}
              data-testid="receive-payment-split-row"
            >
              <label className="flex min-w-0 flex-1 cursor-pointer items-center gap-3">
                <input
                  type="checkbox"
                  className="h-4 w-4 shrink-0"
                  style={{ accentColor: "var(--primary)" }}
                  checked={ticked}
                  onChange={(event) => onChange(tickCharge(form, charge, event.target.checked))}
                  data-testid="receive-payment-split-tick"
                />
                <span className="min-w-0">
                  <span className="block text-sm font-semibold" style={{ color: "var(--text)", overflowWrap: "anywhere" }}>{name}</span>
                  <span className="block text-xs" style={{ color: "var(--dim)" }}>
                    {charge.description ? `${charge.number} · ` : ""}
                    {t("splitOwed", { amount: money(charge.amountCents) })}
                  </span>
                </span>
              </label>
              {ticked ? (
                <input
                  aria-label={t("splitShareAmount", { name })}
                  className="w-28 rounded-xl px-3 py-2 text-end text-sm outline-none"
                  style={{ ...CONTROL, border: fieldBorder(share && !share.valid ? "invalid" : null) }}
                  inputMode="decimal"
                  value={form.split[charge.id] ?? ""}
                  onChange={(event) => onChange({ ...form, split: { ...form.split, [charge.id]: event.target.value } })}
                  aria-invalid={share && !share.valid ? true : undefined}
                  data-testid="receive-payment-split-amount"
                />
              ) : null}
            </div>
          );
        })}
        <div className="flex flex-wrap items-center justify-between gap-2">
          <button
            type="button"
            className="rounded-full px-3.5 py-2 text-sm font-semibold"
            style={{ background: "transparent", color: "var(--text)", border: "1px solid var(--border)" }}
            onClick={() => onChange(tickAllCharges(form, charges))}
            data-testid="receive-payment-split-all"
          >
            {t("splitAll", { amount: money(owed) })}
          </button>
          <p className="text-sm" style={{ color: "var(--text)" }} data-testid="receive-payment-split-total">
            {t("splitTotal", { amount: money(total) })}
          </p>
        </div>
      </div>
    </FormRow>
  );
}

function FormRow({
  label,
  hint,
  error,
  errorId,
  children,
}: {
  label: string;
  hint?: string;
  error?: string | null;
  errorId?: string;
  children: ReactNode;
}) {
  return (
    <div className="space-y-1.5">
      <p className="text-xs font-semibold uppercase tracking-[0.16em]" style={{ color: "var(--dim)" }}>{label}</p>
      {children}
      {hint && !error ? <p className="text-xs" style={{ color: "var(--dim)" }}>{hint}</p> : null}
      {errorId ? <FieldError id={errorId}>{error}</FieldError> : null}
    </div>
  );
}

/** ADR-786: what one payment for several charges left, a document per charge. */
function SplitReceivedView({
  split,
  nickname,
  money,
  onClose,
}: {
  split: ReceivedSplitPayment;
  nickname: string;
  money: (cents: number, currency?: string) => string;
  onClose: () => void;
}) {
  const t = useTranslations("ReceivePayment");
  const [open, setOpen] = useState<ReceivedPayment | null>(null);

  if (open) return <ReceivedView received={open} nickname={nickname} money={money} onClose={() => setOpen(null)} />;

  return (
    <Dialog
      onClose={onClose}
      title={t("splitDoneTitle", { amount: money(split.amount_cents), count: split.received.length })}
      description={nickname}
      size="md"
      variant="center"
      testId="receive-payment-split-done"
      footer={
        <DialogButton tone="primary" onClick={onClose}>
          {t("done")}
        </DialogButton>
      }
    >
      <div className="space-y-2">
        {split.replayed ? <p className="text-sm" style={{ color: "var(--dim)" }}>{t("alreadyRecorded")}</p> : null}
        {split.received.map((received) => {
          const balance = Number(received.invoice.balance_due_cents ?? 0);
          return (
            <div
              key={String(received.payment.id)}
              className="flex flex-wrap items-center justify-between gap-3 rounded-2xl p-3"
              style={{ background: "var(--panel-muted)", border: "1px solid var(--border)" }}
              data-testid="receive-payment-split-done-row"
            >
              <div className="min-w-0">
                <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>
                  {received.document_type === "receipt"
                    ? t("doneReceipt", { reference: received.reference })
                    : t("doneInvoice", { reference: received.reference })}
                  {" · "}
                  {money(received.amount_cents, received.currency)}
                </p>
                <p className="text-xs" style={{ color: balance > 0 ? "var(--danger)" : "var(--success)" }}>
                  {balance > 0 ? t("stillDue", { amount: money(balance) }) : t("settled")}
                </p>
              </div>
              <DialogButton onClick={() => setOpen(received)}>{t("splitOpenDocument")}</DialogButton>
            </div>
          );
        })}
      </div>
    </Dialog>
  );
}

export function ReceivedView({
  received,
  nickname,
  money,
  onClose,
}: {
  received: ReceivedPayment;
  nickname: string;
  money: (cents: number, currency?: string) => string;
  onClose: () => void;
}) {
  const t = useTranslations("ReceivePayment");
  const i18n = useUiTranslations();
  const uiLocale = useUiLocale();
  const { tokens } = useSession();
  const token = tokens?.access_token ?? "";
  const fileRef = useRef<HTMLInputElement>(null);
  const [attach, setAttach] = useState<"idle" | "uploading" | "done" | "failed">("idle");
  const method = String(received.payment.payment_method ?? "other");
  const balance = Number(received.invoice.balance_due_cents ?? 0);

  async function downloadReceipt() {
    await downloadExportDocument(
      receiptDocument(
        received,
        uiLocale,
        {
          receipt: i18n("featureReceipt"),
          documentTitle: i18n("featureReceiptDocumentTitle", { reference: received.reference }),
          paymentReceived: i18n("featurePaymentReceived"),
          reference: i18n("featureReference"),
          date: i18n("featureDate"),
          amountReceived: i18n("featureAmountReceived"),
          package: i18n("package7431e3d"),
          payment: i18n("featurePayment"),
          purpose: i18n("featurePurpose"),
          method: i18n("featureMethod"),
          status: i18n("featureStatus"),
          paid: i18n("featurePaid"),
          footer: i18n("featureReceiptFooter"),
        },
        t(`method_${method}`),
      ),
    );
  }

  async function attachInvoice(file: File) {
    setAttach("uploading");
    try {
      const { upload_url, content_type } = await getInvoiceUploadUrl(
        token,
        String(received.invoice.id),
        file.name,
        file.type || "application/octet-stream",
      );
      const response = await fetch(upload_url, { method: "PUT", headers: { "Content-Type": content_type }, body: file });
      setAttach(response.ok ? "done" : "failed");
    } catch {
      setAttach("failed");
    } finally {
      if (fileRef.current) fileRef.current.value = "";
    }
  }

  const isReceipt = received.document_type === "receipt";

  return (
    <Dialog
      onClose={onClose}
      title={t("doneTitle", { amount: money(received.amount_cents, received.currency) })}
      description={nickname}
      size="md"
      variant="center"
      testId="receive-payment-done"
      footer={
        <DialogButton tone="primary" onClick={onClose}>
          {t("done")}
        </DialogButton>
      }
    >
      <div className="space-y-4">
        {received.replayed ? (
          <p className="text-sm" style={{ color: "var(--dim)" }}>{t("alreadyRecorded")}</p>
        ) : null}
        <div className="rounded-2xl p-4 space-y-1" style={{ background: "var(--panel-muted)", border: "1px solid var(--border)" }}>
          <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>
            {isReceipt ? t("doneReceipt", { reference: received.reference }) : t("doneInvoice", { reference: received.reference })}
          </p>
          <p className="text-xs" style={{ color: balance > 0 ? "var(--danger)" : "var(--success)" }}>
            {balance > 0 ? t("stillDue", { amount: money(balance) }) : t("settled")}
          </p>
          <p className="text-xs" style={{ color: "var(--dim)" }}>{t(`method_${method}`)}</p>
        </div>
        {isReceipt ? (
          <DialogButton onClick={() => void downloadReceipt()}>{t("downloadReceipt")}</DialogButton>
        ) : (
          <div className="space-y-2">
            <p className="text-xs leading-5" style={{ color: "var(--dim)" }}>{t("attachHint")}</p>
            <input
              ref={fileRef}
              type="file"
              accept="image/*,.pdf"
              className="sr-only"
              aria-hidden="true"
              tabIndex={-1}
              onChange={(event) => {
                const file = event.target.files?.[0];
                if (file) void attachInvoice(file);
              }}
            />
            <DialogButton disabled={attach === "uploading"} onClick={() => fileRef.current?.click()}>
              {attach === "uploading" ? t("attaching") : attach === "done" ? t("attached") : t("attachInvoice")}
            </DialogButton>
            {attach === "failed" ? <ErrorNotice variant="field">{t("attachFailed")}</ErrorNotice> : null}
          </div>
        )}
      </div>
    </Dialog>
  );
}
