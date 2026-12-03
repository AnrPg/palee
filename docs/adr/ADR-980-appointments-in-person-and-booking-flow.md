# ADR-980: Appointments are for in-person clients; booking confirms, an empty list leads to the coach
Date: 2026-12-03
Status: Accepted

## Context
ANR (2026-12-03) saw two problems on Box › Ραντεβού:
1. An «Online αθλητής» only (ADR-871: the `athlete` client role without `member`) saw the «Ραντεβού» tile and tab, because they follow the package's capabilities (`book_pt_sessions`, `book_assessments`) and nothing else. An online athlete trains remotely on a personal programme; PT sessions and assessments are met in person.
2. When the coaches had published no slot the page said only «Δεν υπάρχουν διαθέσιμα ραντεβού… Έλεγξε ξανά σύντομα», with no way forward. When slots did exist, one tap on «Κράτηση» booked at once.

## Decision
- **Rule (domain):** `BoxRelation.may_book_appointments?/1`, the same people as classes (`may_book?/1`): staff and members yes, an online athlete only no, no client role left to the other checks.
- **Application:** `Palee.Application.AuthorizeAppointmentBooking` (`allowed?/2`, `check/2`) reads the client's roles at the box.
  - `BookAppointment` refuses with 422 `online_athlete_books_no_appointments`, also when staff book on the athlete's behalf (the client's relation decides, as for classes).
  - `ListOfferedAppointmentSlots` offers them nothing new; slots they booked before the change still show so they can cancel them.
- **Web:** `IN_PERSON_FEATURES` (`appointments`) in `components/client/entitlement.ts`; `hasFeature` / `entitledFeatures` take `{ inPerson }` (false for `onlineOnly(membership)`). The Box hub tiles (gym and coach layouts), the Box tab strip (TopNav) and the coach «Συνεδρίες» summary follow it. `FeatureGate` tells an online athlete who opens `/box/appointments` directly why it is not for them (not «not in your package») and links to the coach chat.
- **Booking flow:** «Κράτηση» opens an inline confirmation («Να κλειστεί αυτό το ραντεβού;» → «Ναι, κλείσ' το» / «Όχι τώρα»). With no open slot (and no filter narrowing the list) the card shows «Στείλε μήνυμα στον coach», which opens the box chat with topic `training` (routed to the person's coaches, ADR-282) and a prefilled ask for a time (`/b/:slug/chat?topic=training&draft=appointment`).

## Rationale
One rule in the domain, enforced by the server and mirrored by the web through the same role check it already uses for classes (`onlineOnly`), so no surface can drift. The empty state turns a dead end into the conversation that actually books a session.

## Consequences
- A client who is only an online athlete but holds a package with PT sessions cannot use them while the relation stays «Online αθλητής»; switching to «Μέλος box και online αθλητής» (Εγώ › Τα box και τα clubs μου) gives them back.
- Error code `online_athlete_books_no_appointments` has messages in all 12 locales.
