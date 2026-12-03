# ADR-998: One rule for giving a person a WOD, on every path
Date: 2026-12-03
Status: Accepted

## Context
ANR (2026-12-03): "fix it everywhere for similar cases where one workflow works but another does not. It should work uniformly for all workouts if respective preconditions are satisfied."

The paths that give a person a WOD checked different things:
- `AssignWorkout` (new assignment): athletes online programming (ADR-225); members a booked class, a class visit or online programming (ADR-805); member+athlete either (ADR-997). It charged a touchpoint or a class visit.
- `UpdateAssignedWorkout` (people added on edit): online programming only, for every added person, even for a class variant; it charged nothing.
- `AssignWorkoutToAthletes` (library «Ανάθεση σε αθλητές»): online programming only, before filing the copies.
- `ProgramUserWorkout` (profile calendar): its own two checks, and the mode from the primary role.
- Reading around them used single roles too: `ListAthletes` (assignee picker), the coaching aggregates SQL (`membership.role = 'athlete'`), the staff training history (account role `athlete`), the coach drill-down (athletes only, though members get personal WODs), self-selection when starting a workout, and `PlaceMemberInClass.require_member`.

## Decision
- **`Palee.Application.AuthorizeWodDelivery`** holds the one rule and its charging:
  - `authorize(context, ids, date, source_slot_id)` and `grants(context, classified, slot, date)`: a class variant needs no grant (ADR-785); athlete only → online programming/PT; member only → `AuthorizeMemberDayWod` (booked class, class visit, else programming); both → programming first, else the member's rule.
  - `charges/5`, `reserve/2`, `finalize/4`, `release/3`: a class visit or a touchpoint, reserved before the write, consumed after, released if the write fails.
- Every path uses it: `AssignWorkout`, `UpdateAssignedWorkout` (added people are authorised **and charged** like on a new assignment; removing them still returns the visit), `AssignWorkoutToAthletes`, `ProgramUserWorkout` (`:athlete` and `:personal`).
- Role-set reads (ADR-997): `ListAthletes`, coaching aggregates (`'athlete' = ANY(membership.roles)`), `GetCoachingAthleteDrillDown` (any client: athlete or member), `GetAdminUserTrainingHistory` (assigned WODs for every client), self-selection, `PlaceMemberInClass`, `ProgramUserWorkout` mode.

## Consequences
- A refusal for the same person is the same on every path (e.g. `member_wod_not_covered` for a member without a class visit, also on edit).
- A member with online programming holds the athlete role too (ADR-871), so «Ανάθεση σε αθλητές» files their own copy, as for every athlete.
- New paths that give a WOD must call `AuthorizeWodDelivery`, never `AuthorizeProgramming` or `AuthorizeMemberDayWod` directly.

## Implementation Notes
Tests: group_wod_variations_controller_test (adding a member on edit uses a class visit and gets it back on removal), personalized_member_programming tests updated to the uniform refusal and copies.
