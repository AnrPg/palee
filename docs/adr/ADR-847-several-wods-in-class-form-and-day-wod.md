# ADR-847: Several WODs from the class form and in the day WOD
Date: 2026-11-29
Status: Accepted (amends ADR-746 multiple WODs per class, ADR-230 day WODs)

## Context
The product owner reported (2026-11-29) that a coach could not put more than one WOD on a class or on a day's WOD. ADR-746 added several WODs per class, but only on the staff class page (a small «+» beside the WOD). The class form in the schedule (new class, edit, duplicate) had one WOD field, and the day WOD (ADR-230) held one WOD. ADR-746's pick 6A ("the day WOD can hold a list too") was never built.

## Decision
- **Class form.** `POST /admin/schedule/slots` and `PATCH /admin/schedule/slots/:id` accept `additional_workout_ids`, the class's WODs after `master_workout_id`, in order. When the key is missing, the class keeps the WODs it has. Extra WODs without a first one are refused (422 `invalid_class_workouts`). The list is applied by `SetClassWorkouts.apply_form_list/3` in the same transaction as the save, so a refused list saves nothing. New WODs are filed in the day's Classes folder (ADR-680). A series edit passes on only the first WOD, never this class's list (`SeriesEdit` shares a whitelist). On branch creation («Ισχύει για») every class gets the list.
- **Day WOD.** New table `day_workout_workouts` (organization_id, day_workout_id, master_workout_id, position; RLS by tenant; unique per rule and WOD; restrict on WOD delete; cascade with the rule). It mirrors `scheduled_class_workouts`. `PUT /admin/schedule/day-workouts` (and preview) accept `additional_workout_ids`. Each WOD is filed in the day's folder inside the save's transaction. Rules answer `additional_workout_ids` and `workouts` (every WOD in order; whole previews in `GET /schedule`).
- **Inheritance.** A class that inherits a rule takes its whole list (first WOD + `scheduled_class_workouts`). `DayWorkoutInheritance` keeps a class only when its rule *and* its ordered list match the rule's (`ClassWorkouts.ids/1` on both). An inherited class whose list changes resets «Τώρα» and the booking choices that named a WOD it no longer has, as ADR-746 does. Clearing removes the list and «Τώρα». Own WODs still beat the day until «replace these too».
- **Web.** `WodListPicker` is the one form control for a list of WODs: the first field as before, «+ WOD» adds another picker below, ↑ ↓ reorder, × removes. The class form, the day WOD dialog, the day strip and the class's day note use it or show every WOD («Fran + Grace»).

## Consequences
- Migration `20271129183000_day_workout_lists` is reversible (drops the table; rules keep their first WOD).
- `day_workout_workouts` is declared in `Tenancy.Audit` and in the Scheduling `TenantDataPolicy` (before `day_workouts`). It is class data, not personal data.
- The series form still sets one WOD for the series (a series template holds one WOD). Its classes can each get more from the class form, the class page or the day WOD.
