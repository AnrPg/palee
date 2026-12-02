# ADR-960: Athletes read the workouts assigned to them
Date: 2026-12-02
Status: Accepted

## Context
An athlete (online programming only, no box membership) opened an assigned WOD in the «Αρχείο WOD» and saw «Δεν περιλαμβάνεται στο πακέτο συνδρομής σου». Their package was fine. `GET /org/:slug/workouts/:id` and `/scales` sat in the `member_or_admin` pipeline, which refuses the `athlete` role with a bare 403, and the web shows every 403 as "not in your package". The workout player (`fetchWorkout`) hit the same wall.

## Decision
- The two routes move to the `tenant_member` pipeline.
- `PaleeWeb.Plugs.RequireAthleteAssignment` runs first on them and calls `Palee.Application.AuthorizeAthleteWorkoutRead`: members and staff pass; someone who is only an athlete at the provider passes only when the workout is assigned to them (an active, not archived link). Otherwise 403 `forbidden`, as before.
- ADR-551 access (`RequireWodAccess`) and ADR-920 reveal (`RequireWodReveal`) still run after it.
- New port call `WorkoutStore.workout_assigned_to?(workout_id, athlete_id, :any | :personal)`, one `EXISTS` query. `ClassWodReveal` uses it (`:personal`) instead of listing three years of assignments per request.

## Rationale
Athletes still cannot browse the provider's library (the reason the pipeline excluded them), yet every surface that opens an assigned WOD by id works for them.

## Consequences
The leaderboard route stays members-only.
