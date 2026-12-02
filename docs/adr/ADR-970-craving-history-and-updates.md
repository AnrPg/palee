# ADR-970: Craving history, the craving card and «Δώσε ενημέρωση»
Date: 2026-12-02
Status: Accepted

## Context
ANR (2026-12-02): there was no way to see past cravings, and a new craving, an
existing one and the «Πώς πήγε;» push all opened the same form («Λιγούρα» /
«Αποθήκευση»). Nothing told the member whether they were logging a new craving
or updating one. The Ευεξία tile showed only the open cravings of the day; the
settled ones were only lines in the Journal, and the outcome was one field that
each answer overwrote.

Mockup: `/mnt/project-files/milos/cravings-ux/cravings-ux-mockups-2026-12-02.html`
(artifact R39H6xvx2d77SqfHmRC5wQ). ANR's picks: history A (its own screen from
the tile, with a 30-day summary line and every craving of the day on the tile),
existing craving A (card first, then «Δώσε ενημέρωση» / «Διόρθωσε στοιχεία»),
update B (one tap records it, a line can follow), a timeline of updates,
«Νέα λιγούρα» / «Κατέγραψε», «Ακόμα την έχω» asks once more, the push stays
discreet on the lock screen.

## Decision
- **Domain.** `craving_entries.updates` keeps every «Δώσε ενημέρωση» answer in
  order (`CravingUpdate`: id, at, outcome, note), at most 50. `CravingPolicy`
  decides an update (`give_update/4`), its follow-up (`follow_up/3`), a later
  note (`annotate_update/3`), the history filter and page size, and the
  summary (count, resisted, off plan, open, most frequent cause; ties in
  catalogue order). `follow_ups_sent` counts the «Πώς πήγε;» pushes: an
  «Ακόμα την έχω» after one went out re-arms it 20 minutes later while fewer
  than 2 went out; a settled outcome cancels a pending one. Each push has its
  own dedupe key (the first keeps the old key).
- **Use cases.** `GiveCravingUpdate` (`call/4`, `annotate/4`) and
  `GetCravingHistory` (`call/2`, `get/2`). `ChangeCraving` stays the correction;
  an outcome changed through it joins the timeline the same way, so an older
  client never leaves the timeline behind.
- **API.** `GET /me/wellness/cravings` (filter all|open|resisted|ate_off_plan,
  keyset cursor of the journal feed, limit ≤ 100, `summary_from`/`summary_to`
  for the first page), `GET /me/wellness/cravings/:id`,
  `POST /me/wellness/cravings/:id/updates`,
  `PATCH /me/wellness/cravings/:id/updates/:update_id` (the line only). Every
  craving carries `updates`.
- **Web.** Four distinct screens: «Νέα λιγούρα» (full form, «Κατέγραψε»), the
  craving card (facts, timeline, «Δώσε ενημέρωση» while open, «Διόρθωσε
  στοιχεία», delete behind ⋯), «Διόρθωση λιγούρας» (only what was logged,
  «Αποθήκευση αλλαγών»), and «Πώς πήγε;» (three large answers, one tap saves;
  then an optional line, «Δοκίμασε τώρα» and «Χρειάζομαι στήριξη» when still
  open). «Ιστορικό λιγούρας» opens from the tile. The push link
  `?craving=<id>` reads that craving on its own: open → «Πώς πήγε;», settled →
  its card.

## Rationale
The updates live inside the craving row (jsonb, embedded schema) rather than a
table of their own: a craving's updates are never read without it, so row
security, export, erase, soft delete and the coach's rung all cover them with no
new policy, tenancy audit or personal-data catalogue entry, and a page of the
history is one indexed query on `(user_id, occurred_at)`. The 50-update check
keeps the row bounded.

## Alternatives Considered
- A `craving_updates` table: more joins and a second set of RLS, tenancy and
  catalogue entries for data that is never read alone.
- History as a Journal filter or day-by-day on the tile: ANR picked a screen of
  its own.
- Update with a separate «Δώσε ενημέρωση» button (mockup A): ANR picked one tap.

## Consequences
- Settled cravings from before this ADR get one update from `outcome_at`; sent
  follow-ups count as one.
- The «Πώς πήγε;» push may now come twice for one craving, never more.

## Implementation Notes
Migration `20271202150000_craving_updates`. Ecto ignores a plain struct with a
known id in `put_embed`, so kept updates are changed as changesets.
