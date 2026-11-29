# ADR-786: One payment for several open charges
Date: 2026-11-29
Status: Accepted

## Context
After ADR-784 the general «+ Πληρωμή» paid one charge at a time, so a person who owed three
charges and paid at once needed three recordings. ANR asked for mockups
(`/mnt/project-files/milos/member-finance-profile/split-payment-mockups-2026-11-29.html`) and
picked B: staff tick the charges, the total adds itself up; the charge that fell due first goes
first; one document per charge; the dialog shows this in every general «+ Πληρωμή» when two or
more charges are open; each line's own «Πληρωμή» stays as it is.

## Decision
- `POST /admin/finance/members/:id/payments/receive-split` (take_payments, activity
  `payment.receive`) takes `allocations` (charge id + amount), the payment method, date, notes,
  `fiscal_document` and one `idempotency_key`.
- `Finance.Domain.PaymentSplit` checks every share before any money is recorded: the charge is
  the person's own and open, the amount is above zero and at most what it still owes, no charge
  twice, at most 50. Shares are recorded oldest due first (same day: made first).
- `Application.ReceiveFinancePaymentSplit` records each share through `ReceiveFinancePayment`,
  so each settles its charge and leaves its own document (receipt or invoice per ADR-830).
  Each share's key is the request's key plus the charge id: sending the request again records
  only what is missing and replays the rest. A card surcharge is not offered in a split.
- Web: `ReceivePaymentDialog` adds the purpose «Οφειλές · N χρεώσεις · X» first when two or more
  charges are open. Ticking a charge fills in all it owes; staff may type less; «Τσέκαρε όλες»;
  the total is the sum. The result lists each document with its own «Παραστατικό».

## Consequences
- More money than the ticked charges owe cannot be entered (the total is the sum), so ANR's
  answer «extra goes to credit» has nothing to apply to yet. Taking extra money as credit would
  need its own document and accounting decision.
- If one share fails after earlier ones were recorded (e.g. a fiscal provider error), the error
  shows and the same request can be sent again safely.
