# ADR-995: «Not in your package» only for package refusals, and it names the service
Date: 2026-12-03
Status: Accepted

## Context
ANR (2026-12-03) opened Journal › Πρόοδος and Box › Coach with a test package that includes every service and still saw «Δεν περιλαμβάνεται στο πακέτο συνδρομής σου», twice, with no word on *what* was not included.

1. Both cards came from `GET /api/org/:slug/landing` (the Progress overview and «Τελευταία από τον coach» read it). The route sat in the `member_or_admin` pipeline, which refuses a person whose only client role is `athlete` («Online αθλητής»). The 403 `forbidden` was a role refusal, not a package one.
2. The web `QueryProblem` showed `NotIncluded` for **every** 403 (`isNotEntitledError` = status 403), so any role or access refusal read as «not in your package» (the same trap as ADR-960).
3. `NotIncluded` had one fixed title and body, so the person could not tell their box what to add.

## Decision
- **API:** `GET /landing`, `POST /landing/leaderboard-opt-in`, `GET /me/executions/:id/workout-snapshot` and `GET /me/training-log/entries/:id/workout-snapshot` move to the `tenant_member` pipeline. The landing payload is per person and the snapshot reads are own-only (`WorkoutSnapshotStore.own_snapshot_id`), so every client role may read them.
- **Web:** `isNotEntitledError` is true only for a 403 whose code is in `NOT_IN_PACKAGE_CODES` (`finance_capability_not_included`, `finance_channel_not_included`, `finance_allowance_not_included`, `finance_entitlement_plan_missing`). Every other 403 shows its own error message (`clientErrorMessage`).
- **Card:** `NotIncluded({ feature, capabilities })` shows the feature's name as its title (the page title: «Πρόοδος», «Coaching», «Βίντεο κατ' απαίτηση», «Ραντεβού»), then «Δεν περιλαμβάνεται στο πακέτο συνδρομής σου», then «Ζήτα από το box σου να προσθέσει στο πακέτο σου: …» listing the package wizard options that unlock it (`pkgField…` labels, joined with the locale's "or"). `FeatureGate` passes its feature; `QueryProblem` passes the capability the 403 names (`params.capability`) when it is a client one. Without either, the old generic card stays.

## Rationale
The server already says why it refuses; the web now reads the code instead of the status. Naming the wizard option is exactly what the person needs to ask for, and it reuses the labels staff see, so both sides speak the same words.

## Alternatives Considered
- Keep `/landing` members-only and hide the cards for athletes: athletes do have streaks, PRs and coach messages, so hiding them would drop real data.
- A separate «role» card: an ordinary error message already explains a role refusal.

## Consequences
- Any future capability gate shows a named card for free if it returns `finance_capability_not_included` with `params.capability`.
- A new client capability needs an entry in `CAPABILITY_LABEL_KEYS` (TypeScript enforces it through `Record<ClientCapability, …>`).

## Implementation Notes
- Tests: `landing_controller_test.exs` (athlete-only person reads the landing and opts in), `entitlement.test.ts` (role 403 is not "not in package"; capability → feature).
- New UI key `clNotIncludedAsk` in all 12 locales.
