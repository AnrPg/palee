import { describe, expect, it } from "vitest";

import type { BillingDetails } from "@/api/fiscal";
import { deskDocument, type DeskFiscal } from "@/components/admin/finance/payments/receive-payment";
import { EMPTY_BUYER } from "@/components/fiscal/BuyerDetailsFields";

import { walkInDetails } from "./ShopDocumentRow";

const auto: DeskFiscal = { mode: "auto", buyer: EMPTY_BUYER, remember: false };
const details = (document_issuance: BillingDetails["document_issuance"]) => ({ document_issuance, lookup: false, profile: null }) as BillingDetails;

describe("a walk-in's document at the shop desk (ADR-831)", () => {
  it("gets a receipt where the box issues only invoices, with an invoice on request", () => {
    const walkIn = walkInDetails(details("invoices"));
    expect(walkIn.document_issuance).toBe("receipts_and_invoices");
    expect(deskDocument(walkIn.document_issuance, false, auto)).toBe("receipt");
    expect(deskDocument(walkIn.document_issuance, false, { ...auto, mode: "invoice" })).toBe("invoice");
  });

  it("follows the box otherwise", () => {
    expect(walkInDetails(details("receipts")).document_issuance).toBe("receipts");
    expect(walkInDetails(details("none")).document_issuance).toBe("none");
    // A member without billing details still has to give them first.
    expect(deskDocument("invoices", false, auto)).toBe("details_missing");
  });
});
