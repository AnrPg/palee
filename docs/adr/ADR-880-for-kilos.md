# ADR-880: For Kilos, a WOD scored by the load lifted
Date: 2026-12-01
Status: Accepted

## Context
ANR (2026-12-01) asked for a new kind of WOD, «For Kilos» («Για κιλά»), as a
peer of For Time everywhere For Time exists: the timer picker of a text
section, the text a coach writes, the structured editor, the runners, result
entry and leaderboards.

For Time lives in four places, each with its own vocabulary:
1. the text-section / free-text timer presets (ADR-180, ADR-571):
   `FREE_TEXT_TIMER_FORMATS` (web) and `TimerPresets.formats/0` (API);
2. the WOD formats read from a coach's text (ADR-650), built from 3;
3. the structured editor's flows (ADR-270, «Ροή»): `FLOWS` (web) and
   `StructuredPlan.Catalog` (API);
4. the older section formats (`SectionFormat`, `WorkoutDsl.Vocabulary`), still
   read by the timer sequence builder, the DSL, the assistant and old workouts.

Most of the code said `flow == "for_time"` where it meant "the clock counts
up to an optional cap and the section ends when its work is done".

## Decision
1. **For Kilos runs the For Time clock and is scored by load.** It counts up,
   takes the same optional rounds and time cap (and interruptions in the
   structured editor), and its score is the load lifted in kg, more is better.
   The clock never guesses it: the athlete types it after the workout.
2. **A first-class entry in all four vocabularies, next to For Time**:
   `for_kilos` as a timer preset, a WOD format, a structured flow (the seventh
   «Ροή») and a section format. Scores: `best_load` then `reps` (flow);
   `load`, `weight` (section format); `load` / kg (text-section metric).
3. **"Counts up" is a property, not a name.** Flows carry `clock: "up" |
   "down" | "none"` (`Catalog.count_up?/1`, web `countsUp`, `RunSequence.clock`,
   the clock read model's `count_up`); timer presets have
   `COUNT_UP_TIMER_FORMATS` / `isCountUpTimerFormat`. Runners, timelines,
   prescriptions and plan timers ask the property, so a future count-up flow
   needs no new branches. The Execution context reads it through the Workouts
   port (`PlanPrescriptions.clock/1`), never the Workouts domain directly.
4. **Scoring follows the existing load rules**: `ScoreRanking` and
   `PRDetector` already rank `load` highest first; the section score type is
   `load` (`ProgressSnapshotter.final_score_type/2`), and a time is refused as
   its manual score.
5. **A text section that picks For Kilos is scored by load.** When a section's
   timer becomes For Kilos (by hand or from its text) and the coach set no
   score yet, it gets «Βάρος (kg)» (`withTimerScore`), so athletes are asked
   for kg. A score the coach set is never touched. For Time keeps its old
   behaviour (no score added).
6. **Names.** el «Για κιλά», every other language «For Kilos» (like For Time),
   with each language's own words read from text («Auf Kilo», «Pour les
   kilos», «На килограммы», …). «Max load …» is not read as For Kilos: it
   starts ordinary lines.
7. **Contracts stay single-sourced.** OpenAPI enums come from
   `TimerPresets.formats/0` and `Catalog.flow_keys/0`; the shared fixtures
   (`timer-preset-fixtures.json`, `timer-preset-canonical-fixtures.json`, the
   structured plan corpus, `timer-config-contract.json`) carry For Kilos cases
   checked on both sides.

Not added: an EMOM scoring mode «for kilos» (EMOM's `for_time` mode is a
different thing, accumulated work time).

## Consequences
- The structured editor has seven flows; `docs/product/ontology.md` and
  `docs/product/wod-formats.md` say so.
- Every surface that lists formats or flows shows For Kilos right after For
  Time, because they all read the same lists.
