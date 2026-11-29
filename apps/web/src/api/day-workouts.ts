import { apiRequest } from "@/api/client";
import type { ScheduleSlot, WorkoutPreview } from "@/api/schedule";

/**
 * ADR-230: the WOD of a whole day. A rule covers every class of the date
 * (`class_type_id` null; events only by their type) or one class type, and
 * every branch (`location_id` null) or one. Classes inherit it unless they
 * have their own WOD.
 */
export type DayWorkout = {
  id: string;
  /** The gym's own date, YYYY-MM-DD. */
  local_date: string;
  class_type_id: string | null;
  location_id: string | null;
  master_workout_id: string;
  /** ADR-847: the day's WODs after the first, in order. */
  additional_workout_ids?: string[];
  /** The whole WOD (sections with their exercises or text), as a class carries it. */
  workout: DayWorkoutWod | null;
  /** ADR-847: every WOD of the day in order (the first is `workout`). */
  workouts?: DayWorkoutWod[];
};

export type DayWorkoutWod = Pick<WorkoutPreview, "id" | "title"> &
  Partial<Omit<WorkoutPreview, "id" | "title">> & { type?: string | null };

/** ADR-847: the day's WODs in order (older answers carry only `workout`). */
export function dayWorkoutWods(rule: Pick<DayWorkout, "workout" | "workouts">): DayWorkoutWod[] {
  if (rule.workouts && rule.workouts.length) return rule.workouts;
  return rule.workout ? [rule.workout] : [];
}

export type DayWorkoutRequest = {
  date: string;
  master_workout_id: string;
  /** ADR-847: the day's WODs after the first, in order; inheriting classes take them all. */
  additional_workout_ids?: string[];
  /** Empty: every class of the day. */
  class_type_ids?: string[];
  location_id?: string | null;
  /** Also replace the WODs set on single classes in this scope. */
  replace_own?: boolean;
};

export type DayWorkoutClass = {
  id: string;
  name: string;
  scheduled_at: string;
  class_type_name?: string | null;
};

export type DayWorkoutPreview = {
  /** Classes that will take the day's WOD. */
  inherit: DayWorkoutClass[];
  /** Classes keeping a WOD of their own. */
  own: DayWorkoutClass[];
  /** Classes that already started; they keep their WOD. */
  started: DayWorkoutClass[];
};

/**
 * ADR-357: the tag of each gym day from `from` to `to` (inclusive, at most
 * 62 days): whether none, some or all of its live classes have their WOD.
 */
export type DayAssignmentTag = {
  date: string;
  tag: "none" | "not_assigned" | "mixed" | "all_assigned";
  classes: number;
  with_wod: number;
};

export async function fetchDayAssignmentTags(token: string, from: string, to: string) {
  const response = await apiRequest<{ day_workouts: DayWorkout[]; days: DayAssignmentTag[] }>(
    `/admin/schedule/day-workouts?from=${from}&to=${to}`,
    { token },
  );
  return response.days ?? [];
}

export async function previewDayWorkout(token: string, request: DayWorkoutRequest): Promise<DayWorkoutPreview> {
  const response = await apiRequest<Partial<DayWorkoutPreview> | null>("/admin/schedule/day-workouts/preview", {
    method: "POST",
    token,
    body: request,
  });
  // A partial answer must not break the dialog that shows it: a missing
  // list is an empty one.
  const list = (value: unknown) => (Array.isArray(value) ? (value as DayWorkoutClass[]) : []);
  return { inherit: list(response?.inherit), own: list(response?.own), started: list(response?.started) };
}

export async function setDayWorkout(token: string, request: DayWorkoutRequest) {
  return apiRequest<{ day_workouts: DayWorkout[]; changed_count: number }>("/admin/schedule/day-workouts", {
    method: "PUT",
    token,
    body: request,
  });
}

export async function removeDayWorkout(token: string, id: string) {
  return apiRequest<{ day_workout: DayWorkout; changed_count: number }>(`/admin/schedule/day-workouts/${id}`, {
    method: "DELETE",
    token,
  });
}

/** «Επαναφορά στο WOD ημέρας»: the class drops its own WOD for the day's. */
export async function followDayWorkout(token: string, slotId: string) {
  const response = await apiRequest<{ slot: ScheduleSlot }>(`/admin/schedule/slots/${slotId}/day-workout`, {
    method: "POST",
    token,
  });

  return response.slot;
}
