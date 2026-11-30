# ADR-871: The relation with a box: chosen, requested, and following the packages
Date: 2026-11-30
Status: Accepted

## Context
ANR (2026-11-30) asked for a surface where a person chooses how they train with a
box: an **online athlete** (personal programming from a coach, no visits) or a
**box member** (comes to the box and books classes), or both.

What already existed: a person's place in a box is their **box roles**
(`organization_memberships.roles`, ADR-217). Two of them are client roles:
`member` («Μέλος box») and `athlete` («Αθλητής», personal programming, ADR-216),
and a person may hold both. Staff change them from the profile and the ledger
(ADR-812). But nothing else followed: `AccessPolicy` gives both roles the same
rights, so an athlete saw the class schedule and «Κράτηση» like a member, the
person never saw their relation, and could not ask to change it.

ANR's final picks (2026-11-30) from the mockups
(`/mnt/project-files/milos/box-relation/box-relation-mockups-2026-11-30.html`):
1. Where it is chosen: in «Γίνε μέλος» (the sales page shows «Πώς θα
   προπονείσαι;» with the three relation cards when the box sells both class
   packages and online programming packages, and the choice narrows the
   packages shown) and in Εγώ › «Τα box και τα clubs μου», «Αλλαγή» per box.
2. Change: a request to staff, or at once when the active packages already
   cover it.
3. An online athlete sees no classes, booking or check-in at that box.
4. The relation follows the active packages (adds and removes), with a
   notification on every change; with no active package the last relation stays.
5. Moving to Online cancels bookings with a warning, plus a subtle «Ξεκίνα μετά
   τις κρατήσεις σου» that sets a start date.
6. A box without online programming shows the online card greyed, «Δεν
   προσφέρεται ακόμη».
7. Labels: «Μέλος box» / «Online αθλητής» / «Μέλος box και online αθλητής». The
   roles stay `member` / `athlete`; only the labels change.
8. Athlete keeps today's definition: whoever gets personal programming.

ANR's coach wording picks (2026-11-30, `provider-wording-mockups-2026-11-30.html`):
1. A coach's name reads «Νίκος Π. · Coach».
2. Relations with an independent coach: «Από κοντά» / «Online αθλητής» / «Από
   κοντά και online» (English: In person / Online athlete / In person and online).
3. The bottom-bar tab follows the provider being looked at: «Box» at a box,
   «Coach» for a box's online athlete and for an independent coach's client.
4. The coach CTA beside «Ακολούθησε»: «Κάνε τον coach σου» (English "Make them
   your coach").
5. The coach badge shows in people search (Βρες, Συνδέσεις), the personal
   profile, the person card, and next to the name in posts and comments.
6. Someone who is an independent coach and also a coach at a box gets two
   badges: «Ανεξάρτητος coach» and «Coach στο <box>».

## Decision
- **No new column for the relation.** The relation is a value read from the
  client roles: `BoxRelation` = `:member` (Μέλος box), `:athlete` (Online
  αθλητής), `:both` (Μέλος box και online αθλητής), or `nil` (no client role).
  It is written only through the role change path (`SetMembershipRole`), so the
  hierarchy, bookings, assignments, finance user type, broadcasts and the
  activity log stay one path. The role stays `athlete`; only its label in the
  relation surfaces is «Online αθλητής» (7B). The ontology definition of Athlete
  is unchanged (8).
- **What a relation lets one do.** Booking a class needs the `member` role or a
  staff role: an athlete-only client is refused with
  `online_athlete_books_no_classes` on every booking path (`SubmitBooking.write/4`,
  so member, staff placement and waitlist alike). The member app hides the class
  schedule, «Κράτηση» and check-in for an athlete-only relation (3A); the club,
  feed and WOD leaderboards stay the same for everyone. The package still
  decides what is allowed (visits, online programming), as before.
- **Leaving `member` cancels future bookings** (5). ADR-812 α kept them while
  the person stayed an athlete; an athlete-only relation books nothing, so they
  are cancelled and their visits released. The person (or staff) can instead
  have the change start after their last booked class (`starts_on`), and then
  the bookings stay.
- **Following the active packages** (4A). A package with the `book_classes`
  capability gives `member`; one with the `personal_programming` channel gives
  `athlete`; two active packages together can give both. The finance side keeps,
  per finance profile, the set of subscriptions active today (own and shared,
  `memberships.relation_basis`). Whenever that set changes
  (`refresh_entitlement_snapshot`, the single place every subscription write and
  the daily refresh pass through) it publishes `:client_packages_changed`; the
  Organizations side then sets the client roles to the packages' relation and
  tells the person: «Τώρα που ενεργοποιήθηκε X, η σχέση σου με το box είναι Y».
  With no active package the last relation stays. A relation staff set by hand
  holds until the set of active packages changes again. Staff roles and the
  guest role are never touched. Existing profiles are baselined by the migration
  (their current set is stored, nothing changes on deploy).
- **The person's own change** (2). From «Γίνε μέλος» (the sales page asks
  «Πώς θα προπονείσαι;» with the three relation cards when the box sells both
  class packages and online programming packages; the choice narrows the
  packages to those that fit) and from Εγώ › «Τα box και τα clubs μου» (per
  box, «Αλλαγή»). When the active packages already cover the relation
  asked for, it applies at once; otherwise it becomes a request
  (`box_relation_requests`, one open per person and box) that staff with
  `manage_memberships` accept or decline. A request can carry `starts_on`
  (start after the last booked class): an accepted request waits until that day
  (`scheduled`) and an hourly job applies it.
- **Boxes without online programming** (6): the «Online αθλητής» card shows
  greyed with «Δεν προσφέρεται ακόμη» and cannot be chosen. A box offers it when
  one of its packages that is not archived has the `personal_programming`
  channel.
- **Words with an independent coach.** The same relation reads «Από κοντά»
  (`member`), «Online αθλητής» (`athlete`), «Από κοντά και online» (`both`). A
  coach's name reads «Νίκος Π. · Coach». The bottom-bar tab is «Box» at a box
  and «Coach» for a box's online athlete and for an independent coach's client.
  Beside «Ακολούθησε» a coach's profile offers «Κάνε τον coach σου».
- **Coach badges.** People search (Βρες, Συνδέσεις), the personal profile, the
  person card and the name in posts and comments show the person's coach
  badges: «Ανεξάρτητος coach» for an independent coach and «Coach στο <box>»
  for each published box where they are a coach; one person can have both.
- **Notifications:** `box_relation_changed` (to the person; packages, accepted
  request or staff), `box_relation_requested` (to staff with
  `manage_memberships`), `box_relation_request_declined` (to the person).

## Rationale
A second "type" field would disagree with the roles, the problem ADR-812 just
removed. Reading the relation from the roles keeps one truth, and the role
change path already owns everything that must happen when a client role comes or
goes. Hooking the package sync at `refresh_entitlement_snapshot` catches every
subscription write (there are dozens) and the daily date-driven changes (a
package starting or ending) without listing them.

## Alternatives Considered
- A `relation` column on `organization_memberships`: rejected (two truths).
- Computing the relation from the packages at read time only: rejected; staff
  lists, analytics and permissions read roles, and ANR wants a message on each
  change, which needs a stored "last" value.
- Database triggers on subscriptions: rejected; the store already funnels every
  change through one function, and triggers would duplicate the "active today"
  rule (gym-local day, shared subscriptions) in SQL.

## Consequences
- ADR-812 α changes: dropping «Μέλος box» while staying an athlete now cancels
  future bookings (unless the change starts after them). The ledger preview
  says so.
- A person who buys only an online programming package at a box they were a
  member of becomes an online athlete when it activates and their class
  bookings are cancelled; the message says so.
- Independent coaches (ADR-170) get the same relation with their own words
  («Από κοντά» / «Online αθλητής» / «Από κοντά και online»).

## Implementation Notes
- Migration `20271130210000_box_relation.exs`: `memberships.relation_basis`
  (baselined), `box_relation_requests` (tenant + owner-read RLS, as ADR-552),
  notification types. The new table is in `Tenancy.Audit`, `TenantDataPolicy`
  and the personal data catalog.
- Public packages carry `relation_grants` (`member` / `athlete`) and
  `provider_kind`, which the «Πώς θα προπονείσαι;» step uses to narrow them.
- Staff answer requests at Μέλη (card «Θέλουν άλλη σχέση»), route
  `/api/org/<slug>/admin/relation-requests`, needs `manage_memberships`.
- Person endpoints: `/api/me/box-relations`. The hourly `ApplyBoxRelationsJob`
  applies scheduled (accepted, `starts_on`) changes.
- Coach badges come from the SQL security-definer function
  `palee_coach_badges` (migration `20271130220000`), counting only published
  boxes. The API field `coach_badge {independent, coach_at[]}` is on
  `PeopleSearchPerson`, `FollowPerson`, `PersonProfile`, `PersonCard.person`
  and `CommunityAuthor`.
