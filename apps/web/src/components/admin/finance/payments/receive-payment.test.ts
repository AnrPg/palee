import { describe, expect, it } from "vitest";

import {
  choosePurpose,
  splitBody,
  splitShares,
  splitTotalCents,
  tickAllCharges,
  tickCharge,
  fieldForErrorCode,
  findPurpose,
  initialForm,
  missingFields,
  outcome,
  parseAmountCents,
  paymentPurposes,
  receiveBody,
} from "./receive-payment";

const profile = {
  invoices: [
    { id: "inv-late", invoice_number: "INV-2", status: "overdue", balance_due_cents: 2500, due_date: "2026-10-30" },
    { id: "inv-old", invoice_number: "INV-1", status: "partially_paid", balance_due_cents: 1000, due_date: "2026-10-01" },
    { id: "inv-paid", invoice_number: "INV-0", status: "paid", balance_due_cents: 0, due_date: "2026-09-01" },
    { id: "inv-draft", invoice_number: "INV-9", status: "draft", balance_due_cents: 4000, due_date: "2026-11-01" },
  ],
  package_subscriptions: [
    { id: "sub-1", status: "active", package_name: "Unlimited", price_cents_snapshot: 6000 },
    { id: "sub-2", status: "ended", package_name: "Old", price_cents_snapshot: 3000 },
  ],
};
const name = (subscription: Record<string, unknown>) => String(subscription.package_name ?? "");

describe("receive payment form", () => {
  it("offers all open charges together, then each oldest first, then active packages, then something else", () => {
    const purposes = paymentPurposes(profile, name);
    expect(purposes.map((p) => (p.kind === "other" || p.kind === "charges" ? p.kind : p.id))).toEqual([
      "charges",
      "inv-old",
      "inv-late",
      "sub-1",
      "other",
    ]);
  });

  it("with one open charge starts on it with what it still owes, in cash", () => {
    const single = { ...profile, invoices: profile.invoices.filter((invoice) => invoice.id !== "inv-late") };
    expect(paymentPurposes(single, name).some((purpose) => purpose.kind === "charges")).toBe(false);
    const form = initialForm(paymentPurposes(single, name));
    expect(form).toMatchObject({ purpose: "invoice:inv-old", amount: "10.00", method: "cash", paidOn: "" });
    expect(initialForm(paymentPurposes(profile, name))).toMatchObject({ purpose: "charges", amount: "", split: {} });
    expect(initialForm(paymentPurposes({}, name))).toMatchObject({ purpose: "other", amount: "" });
  });

  it("opened on one charge, pays that charge and leaves the amount for staff to type (ADR-784)", () => {
    const purposes = paymentPurposes(profile, name);
    expect(initialForm(purposes, "invoice:inv-late")).toMatchObject({ purpose: "invoice:inv-late", amount: "" });
    // A charge that is no longer open falls back to the usual start.
    expect(initialForm(purposes, "invoice:inv-paid")).toMatchObject({ purpose: "charges", amount: "" });
  });

  it("fills in what is owed when the purpose changes, and keeps a typed amount for something else", () => {
    const purposes = paymentPurposes(profile, name);
    const form = choosePurpose(initialForm(purposes), purposes, "package:sub-1");
    expect(form.amount).toBe("60.00");
    expect(choosePurpose({ ...form, amount: "12" }, purposes, "other").amount).toBe("12");
  });

  it("reads amounts with a comma or a dot and refuses anything that is not above zero", () => {
    expect(parseAmountCents("40")).toBe(4000);
    expect(parseAmountCents("40,50")).toBe(4050);
    expect(parseAmountCents(" 1.5 ")).toBe(150);
    for (const bad of ["", "0", "-3", "abc", "1.234", "1,2,3"]) expect(parseAmountCents(bad)).toBeNull();
  });

  it("previews the document the billing setup will issue", () => {
    const purposes = paymentPurposes(profile, name);
    expect(outcome("receipt", findPurpose(purposes, "invoice:inv-old"))).toBe("settles_invoice");
    expect(outcome("receipt", findPurpose(purposes, "package:sub-1"))).toBe("receipt");
    expect(outcome("invoice", findPurpose(purposes, "other"))).toBe("invoice");
    expect(outcome(undefined, findPurpose(purposes, "other"))).toBe("invoice");
  });

  it("names the fields to fix before sending", () => {
    const purposes = paymentPurposes(profile, name);
    const invoice = findPurpose(purposes, "invoice:inv-old");
    const base = initialForm(purposes, "invoice:inv-old");
    expect(missingFields({ ...base, amount: "10" }, invoice)).toEqual({});
    expect(missingFields({ ...base, amount: "11" }, invoice)).toEqual({ amount_cents: "amountAboveBalance" });
    expect(missingFields({ ...base, amount: "x" }, invoice)).toEqual({ amount_cents: "amountInvalid" });
    expect(missingFields({ ...base, amount: "10", purpose: "other", description: " " }, { kind: "other" })).toEqual({ description: "descriptionRequired" });
  });

  it("sends only what belongs to the chosen purpose", () => {
    const purposes = paymentPurposes(profile, name);
    const base = { ...initialForm(purposes, "invoice:inv-old"), amount: "10.00", method: "card_manual" as const, notes: " front desk " };
    expect(receiveBody(base, findPurpose(purposes, "invoice:inv-old"), "key-1")).toEqual({
      amount_cents: 1000,
      payment_method: "card_manual",
      paid_on: null,
      notes: "front desk",
      idempotency_key: "key-1",
      finance_invoice_id: "inv-old",
    });
    expect(receiveBody({ ...base, amount: "60" }, findPurpose(purposes, "package:sub-1"), "k")).toMatchObject({
      membership_package_subscription_id: "sub-1",
      amount_cents: 6000,
    });
    const other = receiveBody({ ...base, description: " Water ", chargeCategory: "product", paidOn: "2026-10-27" }, { kind: "other" }, "k");
    expect(other).toMatchObject({ description: "Water", charge_category: "product", paid_on: "2026-10-27" });
    expect(other).not.toHaveProperty("finance_invoice_id");
  });

  it("pays several ticked charges, each in full unless staff type less (ADR-786)", () => {
    const purposes = paymentPurposes(profile, name);
    const together = findPurpose(purposes, "charges");
    if (together.kind !== "charges") throw new Error("no charges purpose");
    const [old, late] = together.charges;
    expect(together.amountCents).toBe(3500);

    const base = initialForm(purposes);
    expect(missingFields(base, together)).toEqual({ split: "splitNone" });

    const ticked = tickCharge(tickCharge(base, late, true), old, true);
    expect(splitShares(ticked, together.charges).map((share) => [share.charge.id, share.amountCents])).toEqual([
      ["inv-old", 1000],
      ["inv-late", 2500],
    ]);
    const less = { ...ticked, split: { ...ticked.split, "inv-late": "5" } };
    expect(splitTotalCents(splitShares(less, together.charges))).toBe(1500);
    expect(missingFields(less, together)).toEqual({});
    expect(missingFields({ ...ticked, split: { ...ticked.split, "inv-late": "26" } }, together)).toEqual({ split: "splitAmountInvalid" });
    expect(tickCharge(ticked, old, false).split).toEqual({ "inv-late": "25.00" });
    expect(tickAllCharges(base, together.charges).split).toEqual({ "inv-old": "10.00", "inv-late": "25.00" });

    expect(splitBody({ ...less, notes: " desk " }, splitShares(less, together.charges), "key-9")).toEqual({
      allocations: [
        { finance_invoice_id: "inv-old", amount_cents: 1000 },
        { finance_invoice_id: "inv-late", amount_cents: 500 },
      ],
      payment_method: "cash",
      paid_on: null,
      notes: "desk",
      idempotency_key: "key-9",
    });
  });

  it("adds the «Κάρτα στο POS» surcharge and the card only for a card on the POS", () => {
    const purposes = paymentPurposes(profile, name);
    const base = { ...initialForm(purposes, "invoice:inv-old"), amount: "10.00", method: "card_manual" as const };
    const surcharge = { cents: 15, card: { commercial: true } };
    expect(receiveBody(base, findPurpose(purposes, "invoice:inv-old"), "k", surcharge)).toMatchObject({ surcharge_cents: 15, card: { commercial: true } });
    expect(receiveBody({ ...base, method: "cash" }, findPurpose(purposes, "invoice:inv-old"), "k", surcharge)).not.toHaveProperty("surcharge_cents");
    expect(receiveBody(base, findPurpose(purposes, "invoice:inv-old"), "k", { cents: 0, card: {} })).not.toHaveProperty("card");
  });

  it("puts an API refusal under the field it is about", () => {
    expect(fieldForErrorCode("payment_exceeds_invoice_balance")).toBe("amount_cents");
    expect(fieldForErrorCode("payment_purpose_required")).toBe("description");
    expect(fieldForErrorCode("invoice_already_paid")).toBe("purpose");
    expect(fieldForErrorCode("business_not_activated")).toBeNull();
  });
});
