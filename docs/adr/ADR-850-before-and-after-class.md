# ADR-850: Before & after class («Πριν & μετά το τμήμα»)
Date: 2026-11-30
Status: Accepted (builds on TD-105 self check-in, ADR-118 training log, ADR-199 notification categories, ADR-600 push tags)

## Context
The product owner asked (2026-11-30) for two pushes around every booked class, shown on the lock screen too:
5′ before, a motivating check-in prompt when the person has not checked in yet; after the class, a one-tap «Πώς πήγε;» that lands in the Journal and invites a few words.
A self check-in must show to staff as done, and both pushes must be easy to turn off. Mockups with alternatives were reviewed; the picks are below.

## Decision
- **5′ before** (`class_starting_soon`, picks 1C, 2): only to approved member seats with no attendance mark, before the start. Title rotates per seat («Hey pal, σε 5′ ξεκινάμε 💪» / «Σήμερα μετράει 🔥» / «Πάμε για PR!»), body «{class} σε 5′.» + «Είσαι στο box; Κάνε check-in με ένα πάτημα.». Buttons «Check-in» (the member's own check-in, `CheckInToClass`, same window and rules) and «Αργώ λίγο» (`class_member_late` to the class's coach, else to everyone who may plan the schedule; once per person and class).
- **15′ after the end** (`class_how_did_it_go`, picks 3, 4A, 5, 7, 8, 9): sent with or without check-in and never changes attendance; not sent when staff marked the person as not there (missed, cancelled, late_cancel, no_show), or when the person already answered or logged the class (a log or a finished run). «Μπράβο που ήρθες» only with a check-in. Three buttons 😕 Δύσκολα / 🙂 Καλά / 🔥 Τέλεια; the answer is a Journal mood note of the class (`journal_notes.feel` 1..3 + `scheduled_class_id`, topic `mood`, one live per person and class). The follow-up offers «Γράψε πώς πήγε».
- **One place, two ways in** (pick 6B + ANR 2026-11-30): «Γράψε πώς πήγε» and the notification's tap open the Journal at `?log_class=<class>`: the class's training-log entry (new, or the logged one) whose first row is the same three faces, with RPE optional and four starters («Τι πήγε καλά;», «Τι θα κάνω αλλιώς;», «Πώς ένιωσα;», «Τι με δυσκόλεψε;») in a full grid above the comment. The finish wizard of a class run (timer «Τέλος») starts with the same question (`/executions/:id/class-feel`); a run that is not of a class or an answered class skips it.
- **Lock-screen buttons without a session**: each push carries a token signed with the endpoint secret (salt `class-moment-action`) naming moment, box, class, seat and person, with its own end (before: the class's end; after: 24 h). `POST /api/public/class-moments/actions` (rate limited, no auth) does only what the token's buttons say and answers what the phone shows next; the service worker replaces the notification with it (same tag) and opens Palee when anything fails. Browsers that show fewer buttons than offered (`Notification.maxActions`) show none, and a tap opens Palee.
- **Sweep**: `ClassMomentsJob` every minute; each run looks 3′ back, and the dedupe key (moment, class, person, start) makes overlaps harmless and gives a moved class new pushes.
- **Settings** (pick 10A): two categories `class_before` and `class_after` (bell + push), first in Εγώ › Ρυθμίσεις › Ειδοποιήσεις under «Πριν & μετά το τμήμα». `class_member_late` belongs to the staff category.
- **Staff** (pick 11A): the roster answers `attendance_source` (self / scan / staff) and `attendance_marked_at`; under the name «Check-in από την εφαρμογή · HH:MM» in the box's clock. «✓ Ήρθε» still takes a mark back, but asks first when the member checked in themselves.

## Consequences
- Migration `20271130140000_class_moments` (reversible): two columns, a check constraint and a partial unique index on `journal_notes`; three notification types.
- Push texts are in all 12 gettext catalogues; web texts in all 12 message catalogues.
- Native apps (FCM/APNs) get the pushes without buttons; a tap opens the url (TD-850).
