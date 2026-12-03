# ADR-997: A check passes when any role the person holds passes it
Date: 2026-12-03
Status: Accepted

## Context
A person can hold several roles at a box (ADR-099/812): «Από κοντά και online» is `member` and `athlete`, a coach may also train as a member. Several checks read **one** role instead: the server's primary role (`membership.role`, `context.role`; `member` wins over `athlete`), the account's own role, or the web's surface role (`clientRole`: `athlete` wins over `member`). ANR (2026-12-03): "one can have several roles and relations and if at least one validates the server's check, it must succeed."

Found after ADR-995:
1. `RequestWorkoutAssignment` («Ζήτα προπόνηση») accepted only a primary role `athlete`.
2. `GetCoachingAthleteDrillDown` required the account role `athlete` and the primary role `athlete`.
3. `GetCalendarFeed` hid assigned WODs from anyone whose primary role is `member`, and decided classes on the primary role.
4. `TenantAssigneeRoles` / `AssignmentAudiencePolicy.classify` sorted assignees by the primary role, so a person who is both was programmed only through the member's day-WOD rule (a class visit), never through online programming.
5. `AuthorizeWorkoutExecutionSource` checked the primary role.
6. Web `AuthGuard` compared only the surface role, so a member-and-athlete was sent home from member pages (`/box/schedule/location`, `/workouts`).
7. Web `canOpenBoxSchedule` (Feed WOD banner) did the same.
8. A workout run's fallbacks sent an «Online αθλητής» only to `/workouts`, a members' page that sent them home.

## Decision
- **Server:** role checks read the membership's whole role set (`TenantAuthorization.roles/1`). `TenantAssigneeRoles` returns user id => roles. `AssignmentAudiencePolicy.classify/3` takes role lists and the source slot: for a personal WOD anyone with `athlete` is an athlete and those with both roles are also listed as `dual`; for a class variant anyone with `member` is a member. `AssignWorkout` grants a `dual` person online programming first, else the member's day-WOD class visit; when neither covers it, the programming refusal explains why. `may_execute_assignment?/1` takes a role list. The calendar feed keeps classes for anyone who may book (`BoxRelation.may_book?/1`) and lists assigned WODs for anyone with `athlete` (and staff).
- **Web:** `surfaceRolesHeld(membership, current)` is the current surface role plus every client role held; `AuthGuard` lets a person in when any of them is allowed. `canOpenBoxSchedule(role, heldRoles)` opens the schedule for anyone holding `member`. `workoutsHomeHref` sends a run back to `/workouts` for those who train in classes and to `/box/workouts` otherwise (`useEffectEvent`, so the run's effects never restart when the membership loads).

## Consequences
- Every new check must read the role set, never `membership.role` / `context.role` / `clientRole` alone. `membership.role` stays only as the display/primary role.
- Tests that change a membership's role must change `roles` too (the truth, ADR-812).
- Open: `UpdateAssignedWorkout` still requires online programming for every newly added person; adding a member who is covered only by class visits on edit is refused (it does not reserve a visit). Left as is; it needs the visit reservation on update.

## Implementation Notes
Tests: request_workout_assignment_test (both roles may ask; member only may not), admin_coaching_controller_test (drill-down of a member who is also an athlete), calendar_feed_controller_test (assigned WOD in the feed), personalized_member_programming_controller_test (both roles covered by class visits; refusal names programming), assignment_audience_policy_test, role-navigation.test.ts, WodCard.test.ts.
