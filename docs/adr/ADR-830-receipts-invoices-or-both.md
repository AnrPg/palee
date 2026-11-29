# ADR-830: What documents the box issues: receipts, invoices, both, or none from Palee
Date: 2026-11-29
Status: Accepted

## Context
ANR asked (2026-11-28) for a setting under Ρυθμίσεις › Οικονομικά to choose
whether the box issues receipts, invoices or both, and what "both" should
mean.

Before this, every payment issued a fiscal **receipt** without a buyer
(`PaymentDocuments.issue`, myDATA 11.2) once the box's billing details
(ADR-240) were complete. The fiscal layer could already build invoices
(`FiscalDocumentPolicy`, myDATA 2.x, Peppol) and look up a Greek ΑΦΜ
(`FiscalRegistry`, ADR-265), but nothing issued them. Corporate period
invoices (ADR-098) stayed Finance's own. And the older
`finance.document_mode` (receipt | invoice) was labelled «Τρόπος έκδοσης
παραστατικών / Απλές αποδείξεις / Τιμολόγια», although it only chooses the
Finance workflow (paid at once, or charge and collect later): a naming clash.

ANR picked from the mockups
(`/mnt/project-files/milos/fiscal-document-kinds/receipts-invoices-setting-mockups-2026-11-28.html`)
1A, 2A, 3A and every small decision α–ζ.

## Decision
- **The setting.** `fiscal_business_identities.document_issuance`:
  `receipts`, `invoices`, `receipts_and_invoices` or `none` («Όχι από το
  Palee»); nil means not chosen. Palee issues nothing for nil or `none`
  (ε). Existing identities were set to `receipts` (ζ: nothing changes for
  them); a new box chooses, with nothing pre-picked, on the card «Τι
  παραστατικό εκδίδει το box» (Settings › Οικονομικά and the billing details
  page, option cards, 2A). The explainer says Palee issues and sends to
  myDATA only if the box chooses it, otherwise everything downloads in one
  click for the accountant.
- **What "both" means (1A).** `Fiscal.Domain.DocumentChoice` (pure): a
  receipt by default; an invoice when the buyer has billing details (kept, or
  typed for this payment). Staff may give a receipt once to a buyer who has
  them («Απόδειξη αυτή τη φορά»).
- **Invoices only (β).** A payment cannot start without the buyer's billing
  details: the desk (`ReceiveFinancePayment`, package request collect), the
  online package purchase, invoice payment and Tap to Pay answer 409
  `billing_details_required` before any money moves. Walk-ins with no member
  are exempt. Money a provider already took (an automatic renewal of someone
  who removed their details) still gets a document: a receipt.
- **Billing details («Στοιχεία τιμολόγησης») of a buyer.** New table
  `fiscal_buyer_profiles`, one per member (`user_id`) or corporate client
  (`corporate_client_id`) per box, with RLS. `BuyerProfilePolicy` checks name,
  address and a tax or VAT number (country rules of `TaxId`, the seller's
  country by default); field errors come back as `validation_failed`.
  - Staff: `GET/PUT/DELETE /admin/fiscal/buyers/users/:user_id` and
    `/corporate-clients/:id`, `GET /admin/fiscal/buyers/lookup/:tax_id`
    (AADE registry, 30/min).
  - The member (3A): `GET/PUT/DELETE /api/org/:slug/me/billing-details` and
    its look-up (10/min), in Προφίλ › Ρυθμίσεις › «Στοιχεία τιμολόγησης» (one
    card per box that issues invoices) and at checkout through the quiet line
    «Παραστατικό: απόδειξη (προεπιλογή) · Χρειάζομαι τιμολόγιο», which keeps
    them for the next payments.
  - Each answer carries `document_issuance` and `lookup` (registry
    connected), so screens show billing details only where invoices exist.
  - Details can be saved only in a box that issues invoices
    (`invoices_not_issued`).
- **Desk.** `fiscal_document` in the receive and collect bodies:
  `{kind: "receipt"}` or `{kind: "invoice", buyer, remember}`; nil follows the
  box and the kept details. The dialog's «Παραστατικό» row shows what will be
  issued and the footer says it.
- **«Μετατροπή σε τιμολόγιο» (γ).** `POST /admin/fiscal/documents/:id/invoice`
  with `buyer`: in one transaction the receipt is credited in full (reason
  `invoice_requested`, keys `conversion-credit:<id>`) and an invoice with the
  same lines, payment method and source is issued (`converted:<id>`), both
  today in the box's time zone. Repeating it returns the same pair; a receipt
  with a credit note already is refused (`receipt_already_credited`). The
  document panel shows «Μετατροπή σε τιμολόγιο» (`convertible`) with a
  confirmation, and on the receipt «Αντικαταστάθηκε από το τιμολόγιο …»
  (`replaced_by`). Credits of the original money follow the invoice
  (`Fiscal.current_document/2`).
- **Corporate clients (δ).** `CorporateDocuments`: when the box issues
  invoices and the client's billing details are kept, each corporate invoice
  is also issued as a legal invoice on credit (`corporate-invoice:<id>`, one
  line: package, period, seats × unit price); voiding it credits it
  (`billing_error`). Without details the period invoice stays internal and the
  client card says so.
- **α.** `finance.document_mode` is «Πώς καταγράφεται η είσπραξη»:
  «Εξοφλείται αμέσως» / «Χρέωση και είσπραξη αργότερα», now an advanced
  setting (`SettingsCatalog` :advanced) under «Προχωρημένα».
- Activity log: `fiscal.buyer_save`, `fiscal.buyer_delete`,
  `fiscal.convert_to_invoice` (sensitive, in the owner digest).
- Data: `fiscal_buyer_profiles` is in `Tenancy.Audit`, the fiscal
  `TenantDataPolicy` and the personal data catalog (the member's own rows).

## Consequences
- Shop orders do not go through `PaymentDocuments` and keep their own flow.
- Tap to Pay follows the member's kept details (no per-payment choice).
- myDATA classification of invoices (2.x/1.x, credit 5.1) is the existing
  `MyDataInvoice` mapping; no new transmission code.
- Online invoice requests are always kept on the member (no one-off invoice
  online); staff can convert a receipt afterwards.
