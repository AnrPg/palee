# ADR-920: «Αρχείο WOD» and when members see a class's WOD
Date: 2026-12-01
Status: Accepted

## Context
ANR (2026-12-01): athletes see the WODs their coach gives them at once;
members of a box see a booked class's WOD only before the class, so nobody
books a class to read the WOD and then cancels. They lose it if they
cancel, staff remove them or mark them absent; they keep it if the box
cancels the class for everyone. Then (10:29 UTC): it is a package option.
Packages with unlimited visits (or online programming) see WODs always;
packages with counted visits see them once free cancellation ends.
The person's page reuses the coach's WOD library (folders, views, move).
Mockups: `member-vault-mockups-2026-12-01.html`; ANR's picks are saved in
the artifact's db (`picks/anr`, v4) and in project memory.

## Decision
* **Rule** (`Workouts.Domain.WodReveal`, pure). A package's
  `booking.wod_visibility` (`auto` default, `always`,
  `after_free_cancellation`; wizard › Προχωρημένα). `auto` = `always` for
  unlimited or no class visits, else `after_free_cancellation`. No
  package (a box without finance) = always (as ADR-551). With
  `after_free_cancellation` the content opens to a member with an
  approved place once free cancellation ends: the package's cutoff, else
  the box's default, else Palee's 30′ (`opens_at`). The package is the one
  in force on the class's day (`BookingTerms.wod_reveal/3`, pick 7β).
* **Losing it** (pick 10): own cancel or staff removal (the booking is
  deleted, so no place), or a staff mark `missed`, `cancelled`,
  `late_cancel`, `no_show`. A missing check-in alone takes nothing.
* **Class cancelled for everyone** (pick 11B): cancelling deletes the
  bookings, so `ChangeClassState` records who held a pending or approved
  place in `class_cancel_releases` (tenant). Those people see the WOD and
  keep it in their archive while the class stays cancelled (an undone
  cancel gives the places back instead).
* **Locked everywhere** (pick 9A). The schedule sends a locked class's
  WODs with id, name, type, types and families only, no `my_version`, and
  `wod_reveal: {state, opens_at}`. `/workouts/:id`, its scales and goals
  answer 403 `wod_not_open_yet` (`RequireWodReveal`, after
  `RequireWodAccess`) when the WOD belongs to classes and none is open for
  the member, unless it is in their own programme. Staff are never gated.
* **Archive** `GET /me/wod-archive` (`GetWodArchive`), across every
  provider: programme WODs at once, future too (pick 6A), and the WODs of
  classes the member held a place in and did not lose
  (`WodReveal.archived?/2`; an unlimited member who cancels sees the WOD
  in the schedule but it leaves the archive, pick 7α). Upcoming ones come
  locked with their time (pick 8). After a class with several WODs only
  the one done (their choice or their own «Παραλλαγή») stays; with none,
  all (pick 12B). Each item carries what the filters need: provider,
  class type, types, benchmark, done, PR (a record beaten on the day it
  was done), date.
* **Own arrangement** (account tables, `app.user_id` row security, in the
  personal-data export): `wod_archive_folders` (nested, icon),
  `wod_archive_placements` (item key → folder; a copy keeps the item in
  its automatic folder with a null folder row), `wod_archive_hidden`.
  Item keys: `class:<class>:<WOD>`, `assigned:<assignment>`. Endpoints:
  folders CRUD, `place` (move or copy, pick 4), `unplace`, `hide`
  (pick 5).
* **Web** «Αρχείο WOD» (en "WOD archive", button «Αρχείο»): automatic
  folders provider → month (pick 2A), one archive with status badges
  (pick 1A), filters on their own sheet with checkbox groups (pick 3, all
  of them), one «Διάταξη ▾» view switcher (Φάκελοι, Κάρτες, Λίστα).
  Every filter button in the app carries the funnel icon.
* No new push (pick 13A).

## Alternatives Considered
* A per-person delivery table fed by events: duplicates bookings and
  assignments, and drifts when they change. Computing from them is exact.
* A box-wide lead time (the first mockup's «1 ώρα πριν»): ANR tied it to
  the package and its cancellation cutoff instead.
* Marking bookings as released by a class cancel: cancelling deletes the
  bookings, so the fact needs its own row.

## Consequences
* A WOD reused by many classes is decided from its newest 40 classes.
* «Με PR» is credited by day, not by exercise: a record beaten on the day
  the WOD was done marks it.
