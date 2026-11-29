import { describe, expect, it } from "vitest";

import { EMPTY_BUYER, buyerBody, buyerDraftOf, missingBuyerFields } from "@/components/fiscal/BuyerDetailsFields";

import { deskDocument, fiscalDocumentRequest, fiscalReady, initialForm, receiveBody, type DeskFiscal } from "./receive-payment";

// ADR-830 (mockup 1A): the document a desk payment leaves.
const auto: DeskFiscal = { mode: "auto", buyer: EMPTY_BUYER, remember: true };
const buyer = { ...EMPTY_BUYER, tax_id: "094014201", name: "Acme ΑΕ", street: "Οδός 1", postal_code: "10558", city: "Αθήνα" };

describe("deskDocument", () => {
  it("issues nothing when the box issues none or has not chosen", () => {
    expect(deskDocument("none", true, auto)).toBe("none");
    expect(deskDocument(null, true, auto)).toBe("none");
  });

  it("gives receipts only in a receipts box, whatever is asked", () => {
    expect(deskDocument("receipts", true, { ...auto, mode: "invoice" })).toBe("receipt");
  });

  it("both: an invoice to a member with billing details, a receipt once, a receipt otherwise", () => {
    expect(deskDocument("receipts_and_invoices", true, auto)).toBe("invoice");
    expect(deskDocument("receipts_and_invoices", true, { ...auto, mode: "receipt" })).toBe("receipt");
    expect(deskDocument("receipts_and_invoices", false, auto)).toBe("receipt");
    expect(deskDocument("receipts_and_invoices", false, { ...auto, mode: "invoice" })).toBe("invoice");
  });

  it("invoices only: billing details are needed first (β)", () => {
    expect(deskDocument("invoices", false, auto)).toBe("details_missing");
    expect(fiscalReady("invoices", false, auto)).toBe(false);
    expect(fiscalReady("invoices", false, { ...auto, mode: "invoice", buyer })).toBe(true);
    expect(fiscalReady("invoices", false, { ...auto, mode: "invoice", buyer: { ...buyer, city: " " } })).toBe(false);
    // A receipt «this time» is not offered where the box issues only invoices.
    expect(deskDocument("invoices", true, { ...auto, mode: "receipt" })).toBe("invoice");
  });
});

describe("fiscal_document in the body", () => {
  it("is left out when the box and the member's details decide", () => {
    expect(fiscalDocumentRequest("receipts_and_invoices", auto)).toBeNull();
    expect(fiscalDocumentRequest("receipts", { ...auto, mode: "invoice", buyer })).toBeNull();
    const body = receiveBody(initialForm([{ kind: "other" }]), { kind: "other" }, "key", null, null);
    expect(body).not.toHaveProperty("fiscal_document");
  });

  it("asks for a receipt once, or an invoice to typed details (kept when asked)", () => {
    expect(fiscalDocumentRequest("receipts_and_invoices", { ...auto, mode: "receipt" })).toEqual({ kind: "receipt" });
    const request = fiscalDocumentRequest("invoices", { mode: "invoice", buyer: { ...buyer, email: "  " }, remember: false });
    expect(request).toEqual({ kind: "invoice", buyer: buyerBody(buyer), remember: false });
    expect(request?.buyer).not.toHaveProperty("email");
    const body = receiveBody(initialForm([{ kind: "other" }]), { kind: "other" }, "key", null, request);
    expect(body.fiscal_document).toEqual(request);
  });
});

describe("billing details form", () => {
  it("fills in from a profile and asks for the fields an invoice needs", () => {
    expect(buyerDraftOf({ name: "Acme", tax_id: "1", city: null }).name).toBe("Acme");
    expect(Object.keys(missingBuyerFields(EMPTY_BUYER)).sort()).toEqual(["city", "name", "postal_code", "street", "tax_id"]);
    expect(missingBuyerFields(buyer)).toEqual({});
  });
});
