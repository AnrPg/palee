# ADR-1010: A club's «Μέλη» list follows the business's member-count setting
Date: 2026-12-04
Status: Accepted

## Context
ADR-890 lets a business hide how many clients it has (`show_member_count`,
off by default) and ADR-990 hid every club size while it is off. ADR-990 kept
the club «Μέλη» list itself visible to people inside the club. ANR
(2026-12-04): the list gives the size away too, because anyone in the club can
count its rows (screenshot: Milos method › Club › «Μέλη club», an online
athlete sees the whole list). If the box hides its count, the list must not
reveal it: show only the members you follow, and when you follow none of
them say «Κανένας από τους λογαριασμούς που ακολουθείς δεν είναι μέλος αυτού
του club.» A visitor who is not signed in sees no member.

## Decision
1. **The application service decides.** `Palee.Application.ClubMembers.list/3`
   (gym and open clubs, `GET /api/me/clubs/:id/members`) picks a `scope`:
   - `"all"` when the business shows its count, or when the reader is staff of
     the business that runs the club (owner, admin or coach: they see the size
     on their own screens anyway, ADR-997 any held role);
   - `"followed"` otherwise: the member ids are intersected with the reader's
     active follows *before* names and avatars are loaded, so the rows never
     leave the server and the work shrinks with them. Search (`q`) runs inside
     that set.
   The opt-out of the list («Κοινοποίηση & ορατότητα») still applies on top.
2. **Contract.** `CommunityMembersResponse.scope` (`all` | `followed`,
   required). `count` stays `null` while hidden (ADR-990).
3. **Web.** `MembersTab` says «Κανένας από τους λογαριασμούς που ακολουθείς δεν
   είναι μέλος αυτού του club.» for an empty `followed` list and a quiet
   «Βλέπεις μόνο τα μέλη που ακολουθείς.» above a non-empty one (12 locales).
   The box page side card shows the faces it gets and hides when empty, as
   before. Signed-out visitors never call the endpoint (it needs a session).

## Consequences
- With the setting off (the default), a club member who is not staff cannot
  count the club from its list.
- Turning the setting on brings the whole list back for everyone.
- Other places that list a business's people were audited in the same thread
  and reported to ANR for approval before any change.

## Implementation Notes
Tests: `show_member_count_test.exs` (following nobody → empty `followed`; one
follow → only that person; search stays inside; owner and coach get `all`;
setting on → `all` with the count), `MembersTab.test.tsx`.
