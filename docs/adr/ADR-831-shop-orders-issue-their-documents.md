# ADR-831: Shop orders issue their receipt or invoice, and refunds their credit note
Date: 2026-11-29
Status: Accepted

## Context
ANR (2026-11-29): «make the shop give receipts/invoices automatically for
the right workflow and be fully connected to the financials system
robustly; it is important legally and operationally».

Every shop payment already went through Finance (`OrderMoney.settle/4`:
a stream invoice and payment, source `shop_order`, ADR-190) and every
refund through a Finance reversal, but no fiscal document was issued: staff
could only type the number of a receipt issued elsewhere
(`fiscal_receipt_ref`). Package payments issue theirs since ADR-262, and
ADR-830 lets the box choose receipts, invoices, both or none from Palee.

## Decision
- **One rule for all sales.** `Palee.Application.Shop.OrderDocuments`
  issues the order's document with `Fiscal.issue/4` the way ADR-830 says
  (`DocumentChoice`): the box's `document_issuance`, the buyer's kept
  billing details, and what the desk asked for this sale. Nothing is
  issued while the box's billing details are incomplete, when it chose
  «Όχι από το Palee» or has not chosen, or when staff already typed the
  number of a document issued elsewhere.
- **Every way an order is paid**: the desk sale («Ταμείο»), money taken at
  the desk or at pickup, the online card capture, the provider's checkout
  page (ADR-246) and Tap to Pay (ADR-249, its card surcharge on the same
  receipt as lines that follow the sale's taxes, ADR-264).
- **The document**: the order's lines with the tax category of the sale
  (line snapshot) and the exemption reason of the variant, else the
  product; discounts stay on their lines; the issue date and payment method
  are those of the order's Finance payment (online payments: `online`).
  Source `shop_order` / the order id; key `shop-order:<order id>`.
- **Refunds** credit it (`product_return`), by the amount given back, one
  credit note per Finance reversal (`shop-refund:<reversal id>`). A receipt
  turned into an invoice (ADR-830 γ) is credited through the invoice.
- **Linked to Finance**: the document's number goes on the order and on its
  Finance invoice (`fiscal_receipt_ref`), so the order drawer
  («Παραστατικό»), the member's order answer and Finance's records carry it;
  the document itself is in Οικονομικά › Παραστατικά (source `shop_order`).
- **Robust**: issuing runs after the payment or refund commits and never
  undoes money; a failure is logged and the hourly `ShopOrderSweepJob`
  issues what payments of the last two days are missing (documents and
  credit notes), idempotently. Payments from before the box's billing
  details last changed are left alone, so turning issuing on never issues
  documents for sales the box already handled elsewhere.
- **Invoices only (ADR-830 β)**: a member without billing details cannot
  pay: the desk sale, payment at the desk or at pickup, an online order paid
  online and the provider's checkout answer 409 `billing_details_required`
  before money moves; the member's cart shows the billing details form and
  keeps «Παραγγελία» disabled. Walk-ins are exempt (a receipt, or an
  invoice when staff type a company's details).
- **The desk's «Παραστατικό»**: the ADR-830 row (`DeskDocumentRow`) in the
  Ταμείο and in «Παραλαβή» when money is taken: receipt by default, invoice
  to the member's kept details, «Απόδειξη αυτή τη φορά», «Θέλει τιμολόγιο;»
  with «Κράτα τα για επόμενες πληρωμές» (not for walk-ins). The body's
  `fiscal_document` is kept on the order (`shop_orders.fiscal_request`), so
  the hourly retry issues the same document. The shop's staff
  (`manage_shop`, `sell_shop`) read a member's billing details and the ΑΦΜ
  look-up; `GET /admin/fiscal/buyers/walk-in` answers which documents a
  walk-in's sale leaves.
- **The member's cart** shows the ADR-830 checkout line («Παραστατικό:
  απόδειξη (προεπιλογή) · Χρειάζομαι τιμολόγιο»).

## Consequences
- Migration `20271129150000_shop_order_fiscal_request` (a nullable map on
  `shop_orders`; no new table).
- myDATA transmission of the documents is the existing outbox (ADR-243),
  only where the box connected it; otherwise the documents download for the
  accountant as before.
- Shop documents of payments older than two days that failed to issue are
  not retried automatically; they show in Οικονομικά without a number and
  staff can type one.
