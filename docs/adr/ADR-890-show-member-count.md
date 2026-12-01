# ADR-890: A business chooses whether visitors see how many clients it has
Date: 2026-12-01
Status: Accepted

## Context
ANR (2026-12-01) asked for a switch, off by default, that decides whether the
number of a business's people is shown publicly: on the box's public page and,
for an independent coach, on their card and profile. Until now no public answer
carried a count at all (the admin dashboard's `member_count` is staff-only), so
"shown normally when on" means adding the count to the public surfaces, guarded
by the switch.

An independent coach is an organization with `provider_kind: coach` (ADR-170):
it has the same settings screen, the same public page (`/b/:slug`) and the same
cards («Βρες» box search, «Γύρω μου») as a box. One setting covers both; only
the words change.

## Decision
1. **Storage.** `organization_settings.show_member_count boolean NOT NULL
   DEFAULT false`: a real column, not an entry of the free-form `settings` map,
   so the database can read it in a SQL function and the default is enforced
   for every existing and new business. Only
   `OrganizationSetting.public_page_changeset/2` writes it.
2. **What is counted** (ontology: never a bare «μέλος»):
   - a box (`gym`) counts its **box members**: active memberships holding the
     `member` role («μέλη box»);
   - an independent coach counts **every client**: active memberships holding
     `member` or `athlete` («πελάτες», in person and online);
   - staff-only roles, guests, suspended or revoked memberships and mock people
     of a demo business (`users.demo_organization_id`) never count.
3. **The database is the gate.** `palee_public_member_counts(uuid[])` (SECURITY
   DEFINER, pins only `search_path`) is the one way a count leaves the database
   for visitors. It answers only for active, live (not demo, ADR-184), published
   (ADR-142) businesses whose setting is on; the others are absent. A caller
   that forgets the setting still cannot leak a count. It is batched, so a list
   of cards costs one query.
4. **API.**
   - `GET/PATCH /api/org/:slug/admin/settings` gain a `public_page` section,
     `{show_member_count: boolean}` (needs `manage_settings`; a non-boolean is
     422 `invalid_public_page_settings`). The save is part of the settings undo
     (ADR-860).
   - The public box page (`GET /api/public/boxes/:slug`), the box search cards
     (`GET /api/box-search`) and the «Γύρω μου» box cards carry
     `member_count`: an integer when shown, `null` otherwise. The page's `box`
     and the «Γύρω μου» card also state `provider_kind`, which names the count.
   - Settings catalog: `public_page.show_member_count`, verdict **basic**.
5. **Web.** Ρυθμίσεις › «Δημόσια σελίδα» has the switch, saved as soon as it
   is flipped: «Εμφάνιση αριθμού μελών box στη δημόσια σελίδα» for a box,
   «Εμφάνιση αριθμού πελατών στη δημόσια σελίδα» for an independent coach. The
   count shows in the public page's header line and in the search and «Γύρω μου»
   card lines («# μέλη box» / «# πελάτες»), only when the API sends a number.

## Consequences
- No business shows a count until its owner or an admin turns it on.
- A future public surface gets the count by calling
  `Organizations.public_member_counts/1`; it cannot bypass the switch.
- The box website's «Αριθμοί κοινότητας» stats do not show the count yet; adding
  it there is a separate choice.
