"use client";

import { useTranslations } from "next-intl";
import { useId, useState, type CSSProperties } from "react";

import { ApiError } from "@/api/client";
import type { BuyerBody, BuyerProfile } from "@/api/fiscal";
import { FieldError } from "@/components/ui/ErrorNotice";
import { fieldMessagesOf, localizeError, type UiTranslator } from "@/i18n/presentation";
import { fieldBorder, invalidFieldProps } from "@/lib/form-errors";

/**
 * ADR-830: «Στοιχεία τιμολόγησης» of a buyer (a member or a company), typed
 * at the desk, at checkout, in the member's settings, on a corporate client
 * and in «Μετατροπή σε τιμολόγιο». The ΑΦΜ comes first: where the box's AADE
 * registry is connected it fills in the rest. The server checks the tax
 * number against its country's rules.
 */

export const BUYER_FIELDS = ["tax_id", "name", "tax_office", "street", "building_number", "postal_code", "city", "email"] as const;
export type BuyerField = (typeof BUYER_FIELDS)[number];
export type BuyerDraft = Record<BuyerField, string>;
export type BuyerErrors = Partial<Record<BuyerField, string>>;

export const EMPTY_BUYER: BuyerDraft = {
  tax_id: "",
  name: "",
  tax_office: "",
  street: "",
  building_number: "",
  postal_code: "",
  city: "",
  email: "",
};

/** The form's values from kept billing details (or a registry answer). */
export function buyerDraftOf(profile: Partial<Record<string, unknown>> | BuyerProfile | null | undefined): BuyerDraft {
  const source = (profile ?? {}) as Record<string, unknown>;
  return Object.fromEntries(
    BUYER_FIELDS.map((field) => [field, typeof source[field] === "string" ? (source[field] as string) : ""]),
  ) as BuyerDraft;
}

/** What is sent: trimmed, empty fields left out (the server fills in the country). */
export function buyerBody(draft: BuyerDraft): BuyerBody {
  const body: Record<string, string> = {};
  for (const field of BUYER_FIELDS) {
    const value = draft[field].trim();
    if (value) body[field] = value;
  }
  return body as BuyerBody;
}

/** Required before sending; field → message key of `Invoicing`. */
export function missingBuyerFields(draft: BuyerDraft): BuyerErrors {
  const missing: BuyerErrors = {};
  for (const field of ["tax_id", "name", "street", "postal_code", "city"] as const) {
    if (!draft[field].trim()) missing[field] = "fieldRequired";
  }
  return missing;
}

/** The server's field reasons («required», «invalid», «too_long») as words under each field. */
export function buyerErrorsFrom(error: unknown, t: (key: string) => string): BuyerErrors {
  if (!(error instanceof ApiError) || error.status !== 422) return {};
  const errors: BuyerErrors = {};
  for (const [field, messages] of Object.entries(fieldMessagesOf(error.payload.errors))) {
    const name = (field === "vat_number" ? "tax_id" : field) as BuyerField;
    if (!(BUYER_FIELDS as readonly string[]).includes(name)) continue;
    const reason = messages[0];
    errors[name] = reason === "required" ? t("fieldRequired") : reason === "too_long" ? t("fieldTooLong") : name === "tax_id" ? t("taxIdInvalid") : t("fieldInvalid");
  }
  return errors;
}

/** A failure that is not about one field, in plain words (or nothing). */
export function buyerFormMessage(error: unknown, i18n: UiTranslator): string | null {
  if (!error) return null;
  if (error instanceof ApiError && error.status === 422 && Object.keys(fieldMessagesOf(error.payload.errors)).length > 0) return null;
  return localizeError(error, i18n);
}

const CONTROL: CSSProperties = { background: "var(--panel)", color: "var(--text)" };

export function BuyerDetailsFields({
  value,
  onChange,
  errors = {},
  lookup,
  greek = true,
}: {
  value: BuyerDraft;
  onChange: (next: BuyerDraft) => void;
  errors?: BuyerErrors;
  /** The ΑΦΜ look-up, when the box's AADE registry is connected. */
  lookup?: (taxId: string) => Promise<{ buyer: Record<string, unknown> }>;
  /** The box is in Greece: «ΑΦΜ» and «ΔΟΥ». */
  greek?: boolean;
}) {
  const t = useTranslations("Invoicing");
  const ids = useId();
  const [looking, setLooking] = useState<"idle" | "pending" | "failed">("idle");
  const set = (field: BuyerField, next: string) => onChange({ ...value, [field]: next });

  async function fill() {
    if (!lookup || !value.tax_id.trim()) return;
    setLooking("pending");
    try {
      const { buyer } = await lookup(value.tax_id.trim());
      const found = buyerDraftOf(buyer);
      onChange({ ...value, ...Object.fromEntries(Object.entries(found).filter(([, text]) => text)) });
      setLooking("idle");
    } catch {
      setLooking("failed");
    }
  }

  const input = (field: BuyerField, label: string, extra: { inputMode?: "numeric" | "email"; autoComplete?: string } = {}) => {
    const message = errors[field] ? (errors[field] === "fieldRequired" ? t("fieldRequired") : errors[field]) : null;
    const errorId = `${ids}-${field}`;
    return (
      <label className="block min-w-0 space-y-1">
        <span className="block text-xs font-semibold" style={{ color: "var(--muted)" }}>{label}</span>
        <input
          data-testid={`buyer-${field}`}
          className="w-full rounded-xl px-3 py-2.5 text-sm outline-none"
          style={{ ...CONTROL, border: fieldBorder(message) }}
          value={value[field]}
          maxLength={200}
          onChange={(event) => set(field, event.target.value)}
          {...extra}
          {...invalidFieldProps(message, errorId)}
        />
        <FieldError id={errorId}>{message}</FieldError>
      </label>
    );
  };

  return (
    <div className="grid gap-3" data-testid="buyer-details">
      <div className="flex items-end gap-2">
        <div className="min-w-0 flex-1">{input("tax_id", greek ? t("taxIdGreek") : t("taxId"), { inputMode: greek ? "numeric" : undefined })}</div>
        {lookup ? (
          <button
            type="button"
            data-testid="buyer-lookup"
            disabled={looking === "pending" || !value.tax_id.trim()}
            onClick={() => void fill()}
            className="mb-[2px] min-h-10 rounded-full px-3.5 text-sm font-bold disabled:opacity-50"
            style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
          >
            {looking === "pending" ? t("lookupPending") : t("lookup")}
          </button>
        ) : null}
      </div>
      {looking === "failed" ? (
        <p className="text-xs" style={{ color: "var(--warning)" }}>{t("lookupFailed")}</p>
      ) : null}
      {input("name", t("buyerName"), { autoComplete: "organization" })}
      {greek ? input("tax_office", t("taxOffice")) : null}
      <div className="grid grid-cols-[1fr_6rem] gap-2">
        {input("street", t("street"), { autoComplete: "address-line1" })}
        {input("building_number", t("buildingNumber"))}
      </div>
      <div className="grid grid-cols-[7rem_1fr] gap-2">
        {input("postal_code", t("postalCode"), { autoComplete: "postal-code" })}
        {input("city", t("city"), { autoComplete: "address-level2" })}
      </div>
      {input("email", t("invoiceEmail"), { inputMode: "email", autoComplete: "email" })}
    </div>
  );
}
