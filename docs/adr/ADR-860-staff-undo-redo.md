# ADR-860: Undo and redo for staff actions
Date: 2026-11-30
Status: Accepted

## Context

ANR asked (2026-11-30) for undo and redo on every action staff take in the
staff UI, except the finance pages, with a robust engine. The mockups
(`/mnt/project-files/milos/undo-redo/undo-redo-mockups-2026-11-30.html`)
were discussed and ANR picked:

1. A dark snackbar at the bottom centre for **5″** after each action (1A).
   Hovering or focusing it pauses the time.
2. Permanent access on phones: two small buttons at the bottom of the
   account menu, above «Αποσύνδεση», with the last action named below (2A).
3. Large screens: two faint ↶ ↷ icons in the top bar, left of the bell (3B),
   plus Ctrl/⌘+Z and Ctrl/⌘+Shift+Z outside text fields.
4. Icon + text, dark (inverse of the theme), small.
5. The menu reaches back over the **last 20 actions, up to 1 hour**.
6. Notices to members wait out the 5″; after that an undo asks first and
   sends a short correction.
7. Each person undoes **only their own** actions.
8. If someone else changed the same thing meanwhile, the undo is refused
   and says who changed what.
9. The engine lives on the **server** (commands with their inverse, a
   journal per person and box).
10. Existing non-finance undos join the new system.
11. Shop products are in, orders (money) are out.
12. After a finance action the undo button shows «🔒 Αναίρεση»; pressing it
    opens a popup that explains why money is not undone here and offers:
    open the member's finance (reverse or refund there), undo the previous
    non-finance action, or close.

The staff UI is Next.js calling the Phoenix JSON API through one function
(`apiRequest`); every mutating staff route already passes through
`RecordActivity` and is named in `PaleeWeb.RouteActivity` (ADR-760).

## Decision

### Server

* New context **`Palee.Undo`** owns `undo_entries` (RLS per tenant): one row
  per action a person may undo, with the activity key, a label, the
  operation that undoes it and the one that redoes it (`*_op` + `*_args`),
  `status` (`done`, `undoing`, `undone`, `redoing`, `discarded`,
  `dismissed`) and `expires_at` (1 hour). `kind = finance` rows mark a money
  action: never undone, they only drive the 🔒 popup.
* **`Palee.Undo.Domain.Stack`** (pure) decides what «Αναίρεση» and
  «Επανάληψη» reach: the newest `done` reversible entry; the most recently
  undone entry, as long as nothing newer was done (a new action discards
  the redo entries, as everywhere). Only the actor's own last 20 within 1
  hour count.
* **Offering.** A use case that can be undone calls `Palee.Undo.offer/1`
  during the request with the inverse and the redo operation (process
  dictionary, like `ActivityLog.note/1`). An offer counts only on its own
  route: the route key is `:reversible`, the offer names that key or none,
  and its operations are the ones the key lists; an offer of a use case
  reused inside another action, or two offers in one request, give nothing
  to undo (the inverse would be wrong or partial). Offers may add `subject`
  ids so a later change by someone else is found. **`PaleeWeb.Plugs.OfferUndo`** (in
  the staff pipelines) stores it after a 2xx and answers the header
  `x-palee-undo` (`{id, action, label, kind}`); the web client turns that
  header into the snackbar, so no screen has to know about undo. A finance
  route stores a `finance` row instead. Recording never changes the
  response: a row that cannot be written is logged.
* **Operations.** `Palee.Application.UndoOperations` is the allow-list of
  operation names and runs each through the same application services the
  screens use (same capabilities, branch scope, policies, realtime and
  activity log). An operation returns `{:ok, overrides}` (new ids when an
  inverse re-creates something), `{:error, :conflict}` when the thing is no
  longer as the action left it, or an error.
* **Running.** `Palee.Application.UndoStaffAction` runs every undo and
  redo as one database transaction (ANR, 2026-11-30): it claims the entry
  (a second tab claiming it waits, then finds it gone), checks that the
  person still holds one of the original route's capabilities (stored with
  the entry), runs the operation with offers switched off
  (`Palee.Undo.replaying/1`), and marks the entry. Whatever stops it takes
  back all it wrote, also halfway through an operation of many steps (a
  bulk role change, a class put back with its bookings). Effects that leave
  the database, realtime hints and in-process domain events, wait for the
  commit (`Palee.AfterCommit`) and are dropped on a rollback; notifications,
  push and Oban jobs are rows of the same transaction. A conflict discards
  the entry and names the last person who changed the same thing (from the
  activity log). A refusal that will not change (no right any more, gone,
  invalid; areas' own `*_not_found` / `*_forbidden` reasons are read as
  such) discards it too and answers `undo_refused`, and a run that raises
  discards it, so a broken entry never blocks the ones before it; a
  transient error (a lock held by another tab for over 2″, a deadlock, a
  timeout) leaves it as it was and answers `undo_busy`. A statement the
  database refuses (a name taken since) is a refusal, not a 500. An
  operation must not swallow an inner transaction's rollback: the whole
  undo is then refused, even if the operation went on and answered ok, so
  stores decide before writing and answer an error without rolling back.
  Best-effort analytics wait for the commit. `expect_id` names the entry
  the person sees (snackbar, menu); another on top answers `not_on_top`.
  Redo is gone once anything newer was done, even while the undo still ran.
  Passing over a money row happens only once the undo behind it went
  through. The undo request itself is recorded
  in the «Αρχείο ενεργειών» as `undo.undo` / `undo.redo` with the label,
  the subject and the person, in the area of the action it reached.
* **Catalog.** `PaleeWeb.RouteUndo` classifies every activity key:
  `:reversible`, `:finance`, `:never` (it reaches people or other systems:
  sending, door opening, exports) or `:pending` (not reversible yet).
  `RouteUndoTest` fails on a key without a class, and on a `:reversible`
  key whose operations are not in `UndoOperations`, so nothing new slips
  through unclassified.

### Web

* `apiRequest` reads `x-palee-undo` and raises `palee:undo-offered`.
* `StaffUndoProvider` keeps the server state (`GET /staff/undo`), shows the
  5″ snackbar, the 🔒 finance popup, the conflict and confirm notices, runs
  undo/redo (`POST /staff/undo`, `/staff/redo`), refreshes every query after
  one, and listens to Ctrl/⌘+Z outside text fields.
* `UndoMenuButtons` (account menu, phones) and `UndoBarIcons` (top bar,
  `sm` and up) read the same state.

## Rationale

The server is the only place that knows whether the thing changed since,
whether the person may still do it, and how to hold notices; a browser-only
history would duplicate every rule in every screen. Building on the
ADR-760 request hook keeps the screens untouched: an action becomes
undoable by adding its inverse in one use case and one catalog line.

## Alternatives Considered

* **Browser command history** (send the opposite request): no conflict
  detection, no rules, lost on refresh; rejected (ANR pick 11).
* **Generic row snapshots** restored by the undo engine: would write other
  contexts' tables and skip their rules and side effects (visits, trials,
  realtime); rejected by the hexagonal rules.
* **Writing the entry in the same transaction as the change**: needs every
  use case to thread the undo store through its transaction. Recording after
  the 2xx like ADR-760 fails safe (no undo offered) and is uniform.

## Consequences

* First operations: «Ήρθε» recorded / taken back, space archived /
  restored, coach notes created / edited / deleted. The other non-finance
  keys are `:pending` in `RouteUndo`, each waiting for its inverse; the
  catalog is the backlog.
* Held notices (pick 6): the use case that tells members holds the notice
  `Palee.Undo.hold_seconds/0` and offers `notice: true` (spaces are the
  first; class cancel follows with the classes area, through an Oban job
  that re-checks the class before announcing); undone after that, the operation gets `"notice_sent" => true` and
  sends the correction.
* «Ήρθε» recorded over another mark is undone by putting that mark back,
  only for a mark that keeps the visit used (missed, late cancel, a no-show
  the package does not waive): a cancellation or a waived no-show gave the
  visit back under a ledger key already spent, so no undo is offered.
  Recording or removing «Ήρθε», by hand or by undo, sets off what it always
  does (automations, webhooks, referral steps). A «Ήρθε» that started a
  package (or put one up for review) is not offered: the package is
  finance's.
* Finance: of 122 money-area keys, only the five `package_audience.*` keys
  (who sees which package) are reversible; they move no money and change
  no holdings. The list with reasons:
  `/mnt/project-files/milos/undo-redo/finance-undo-list-2026-11-30.md`.
* People imports keep their own 7-day undo on the import page: applying runs
  in a background job, so it is not a request-time action.
* A coach note deleted and brought back is a new note with the same text.

## Implementation Notes

* Migration `20271130170000_undo_entries` (with `capabilities`).
* Area contract (`Palee.Application.Undo.Area`): conflict means the thing is
  no longer as the action left it; `:not_found`/`:forbidden`/other errors
  end the entry; only `:timeout`/`:busy`/`:unavailable`/`:locked` put it
  back.
* Header `x-palee-undo` is exposed by the CORS plug.
