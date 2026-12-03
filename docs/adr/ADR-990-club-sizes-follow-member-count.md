# ADR-990: Club sizes follow the business's member-count setting
Date: 2026-12-03
Status: Accepted

## Context
ADR-890 lets a business hide how many clients it has (`show_member_count`,
off by default), and its 2026-12-01 extension hid the box club's «Μέλη»
count. ANR (2026-12-03) reported that the number still leaks: a box that hides
its count (Milos Box) still shows «27 μέλη» on its clubs. Open clubs of a box
always carried `member_count` in every answer (public box page «Σχετικά»,
«Βρες», «Γύρω μου», the open club landing, and the club's «Μέλη» count), and
since most of their members are the box's members, a club's size gives the
box's size away.

An audit of every answer that carries a count of people found no other leak:
the public page and search/«Γύρω μου» box cards already go through
`palee_public_member_counts/1`; the admin dashboard's `member_count`, the slug
rename impact, staff community screens and challenge reports are staff-only;
member groups, PT squads, event attendees and class lists are chosen subsets
that do not reveal the business's size.

## Decision
1. **The database decides.** `palee_open_club_member_counts/1` (SECURITY
   DEFINER) now answers only for open clubs whose business has
   `show_member_count` on, so no caller can leak a size by forgetting a check.
   A shown club with nobody in it answers 0, so "hidden" (absent → `null`)
   and "empty" (0) stay apart.
2. **Staff keep their numbers in their own screens.** «Κοινότητα › Ανοιχτά
   clubs» counts in the gym's tenant scope through a new store call
   `staff_open_club_counts/2` (active and pending in one grouped query, which
   also removes a per-club read of pending requests).
3. **One in-app gate.** `palee_member_count_shown_ids/1` (SECURITY DEFINER)
   returns which businesses show their count, readable by anyone, so a member
   of an open club who belongs to another box gets the same answer staff
   would. `Organizations.member_count_shown?/1` (by organization id) replaces
   the context-based check; the club «Μέλη» count of both gym and open clubs
   uses it.
4. **Contract.** `CommunityOpenClub.member_count` is nullable; the web shows the
   count only when it is a number. The setting's hint (12 locales) now names
   open clubs.

## Consequences
- With the setting off (the default), no member-facing answer carries a club
  size; staff see it only in management screens.
- The members list of a club stays visible to people inside it (they could
  count its rows); it is an insider view, not a public figure, and ANR's
  ADR-890 choice kept it.
- Migration `20271203133000`.
