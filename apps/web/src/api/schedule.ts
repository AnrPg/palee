import type { AssignedWorkoutPreview } from "@/api/assigned-workouts";
import type { WorkoutContentEntry } from "@/components/workouts/WorkoutContent";
import { ApiError, apiRequest } from "@/api/client";
import type { DayWorkout } from "@/api/day-workouts";
import type { operations, paths } from "@/api/generated/schema";
import type { ClassLevel } from "@/lib/class-levels";

type CreateBookingRequest = NonNullable<
  operations["PaleeWeb.ScheduleController.create_booking"]["requestBody"]
>["content"]["application/json"];
type ResolveBookingRequest = NonNullable<
  operations["PaleeWeb.AdminScheduleController.approve_booking"]["requestBody"]
>["content"]["application/json"];

type ScheduleQuery = NonNullable<
  paths["/api/org/{organization_slug}/schedule"]["get"]["parameters"]["query"]
>;
export type ClassTypeRecord = {
  id: string;
  name: string;
  slug: string;
  sort_order: number;
  archived_at: string | null;
  inserted_at?: string;
  updated_at?: string;
  future_classes_reassigned?: number;
  /** Visits one booking uses (1..10, ADR-097). */
  credit_cost?: number;
  kind?: "class" | "event";
  /** Levels the class suits; empty means all levels (Επίπεδο filter, ADR-490). */
  levels?: ClassLevel[];
  /** Groups the class is for; empty means everyone (Κοινό filter). */
  audiences?: ClassAudience[];
};

export { CLASS_LEVELS, classLevelsOf, suitsLevels, type ClassLevel } from "@/lib/class-levels";
export const CLASS_AUDIENCES = ["women_only", "teens", "kids", "over_40", "seniors", "prenatal_postnatal", "adaptive"] as const;
export type ClassAudience = (typeof CLASS_AUDIENCES)[number];
export const WORKOUT_FOCUSES = [
  "strength",
  "endurance",
  "gymnastics",
  "olympic_lifting",
  "mobility",
  "legs",
  "core",
  "upper_body",
] as const;
export type WorkoutFocus = (typeof WORKOUT_FOCUSES)[number];

export type ScheduleCoach = { id: string; nickname: string; avatar_url: string | null };

export type ScheduleLocation = {
  id: string;
  name: string;
  address: string | null;
  archived_at: string | null;
};

export type WorkoutPreviewExercise = {
  id: string;
  name: string;
  sets?: number | null;
  prescription_value?: number | null;
  prescription_unit?: string | null;
  load_value?: number | null;
  load_mode?: string | null;
  order: number;
  superset_group_id?: string | null;
  hr_zone?: number | null;
  tempo?: string | null;
  rest_seconds?: number | null;
  cluster_rest_seconds?: number | null;
  rest_pause_seconds?: number | null;
  pacing?: number | null;
  interval_assignment?: number | null;
  content?: WorkoutContentEntry[];
  variations?: Array<{
    id?: string;
    description?: string | null;
    exercise_name_override?: string | null;
    sets?: number | null;
    prescription_value?: number | null;
    prescription_unit?: string | null;
    load_value?: number | null;
    load_mode?: string | null;
    excluded?: boolean;
    scale_level?: { id?: string; slug?: string; label?: string; sort_order?: number } | null;
  }>;
};

export type WorkoutPreviewSection = {
  id: string;
  name: string;
  order?: number;
  scoreable?: boolean;
  score_config?: Record<string, unknown> | null;
  timer_config?: Record<string, unknown> | null;
  content?: WorkoutContentEntry[];
  section_metadata?: Record<string, unknown> | null;
  /** ADR-180: a text section's text, rich text and timer (sectioned workouts). */
  free_text_body?: string | null;
  free_text_document?: Record<string, unknown> | null;
  timer_preset?: unknown;
  /** ADR-270: the section as written in the structured plan editor. */
  plan?: unknown;
  exercises: WorkoutPreviewExercise[];
};

export type WorkoutPreview = {
  id: string;
  title: string;
  type: string;
  authoring_mode?: "structured" | "quick_text" | "free_text" | "sectioned_text";
  free_text_body?: string | null;
  free_text_document?: Record<string, unknown> | null;
  /** Οδηγίες and the rest of the workout's content (ADR-140 §4). */
  content?: WorkoutContentEntry[];
  sections: WorkoutPreviewSection[];
  /** What the workout trains, read from its movements. */
  focus?: WorkoutFocus[];
};

export type ScheduleBooking = {
  id: string;
  user_id: string;
  user_nickname?: string | null;
  /** The person's photo (staff roster), null without one. */
  user_avatar_url?: string | null;
  status: "pending" | "approved" | "rejected" | "cancelled" | "waitlisted";
  admin_message?: string | null;
  inserted_at: string;
  /** Set on a guest booking made on the member's guest passes (ADR-097). */
  guest_name?: string | null;
  /** "trial" for a visitor's trial class (ADR-144); otherwise a regular booking. */
  kind?: string | null;
  entitlement_allowance?: string | null;
  waitlist_priority?: number | null;
  /** 1-based place in the queue, only while waitlisted. */
  waitlist_position?: number | null;
  /** ADR-790: staff put this person on the waitlist (staff roster only). */
  waitlisted_by_staff?: boolean;
  /** The member's own attendance on this class (TD-105), e.g. "attended". */
  attendance_status?: string | null;
  /**
   * ADR-850 (staff roster): who marked it: "self" the member from the app,
   * "scan" a door/desk code or tag, "staff" a staff tap.
   */
  attendance_source?: "self" | "scan" | "staff" | null;
  /** ADR-850 (staff roster): when the mark was made. */
  attendance_marked_at?: string | null;
  /** When the member may check themselves in (own booking only). */
  check_in_opens_at?: string | null;
  check_in_closes_at?: string | null;
  /** ADR-746: the WOD the person does; null = «Θα αποφασίσω στο box» (follows «Τώρα»). */
  chosen_workout_id?: string | null;
  /** ADR-746: a coach set the WOD for them («Ο coach σού έβαλε …»). */
  workout_chosen_by_coach?: boolean;
};

/** ADR-746: how many of the class's bookings do each WOD; seats stay the class's. */
export type WorkoutChoiceCounts = {
  workouts: Array<{ workout_id: string; count: number }>;
  undecided: number;
};

export type FriendGoing = { id: string; nickname?: string | null; avatar_url?: string | null };

/**
 * ADR-176: "linked" has its WOD; "missing" is the incomplete badge (a draft,
 * or a series class from 00:00 on its day); "awaiting" is a series class on
 * an earlier day.
 */
export type ClassWorkoutStatus = "linked" | "awaiting" | "missing";

export type ScheduleSlot = {
  id: string;
  /** Null until a WOD is linked (ADR-176). */
  master_workout_id: string | null;
  /** False for a draft: no WOD and not in a series, so members can't see it. */
  published?: boolean;
  workout_status?: ClassWorkoutStatus;
  /** ADR-230: "day" = inherited from the day's WOD, "class" = set on the class. */
  workout_source?: "day" | "class" | null;
  /** ADR-551: the member's access has closed, so the class comes without its WOD. */
  wod_locked?: boolean;
  /**
   * ADR-920, members only: whether the class's WOD content is open to this
   * member. Locked: only the WODs' names and types come; `opens_at` is when
   * free cancellation ends (null without a place).
   */
  wod_reveal?: { state: "open" | "locked" | "revoked"; opens_at: string | null };
  /** ADR-230: the day WOD the class's WOD comes from. */
  day_workout_id?: string | null;
  class_series_id?: string | null;
  name: string;
  duration_minutes: number;
  scheduled_at: string;
  class_type_id: string;
  class_type: ClassTypeRecord;
  capacity: number;
  auto_approve: boolean;
  /** ADR-226: minutes a pending request waits for staff; null waits until the class starts. */
  booking_timeout_minutes: number | null;
  approved_booking_count: number;
  spots_remaining: number;
  workout: WorkoutPreview | null;
  /** ADR-746: every WOD of the class in order; the first is `workout`. */
  workouts?: WorkoutPreview[];
  /** ADR-746: the coach's «Τώρα»; people who decide at the box follow it. */
  live_workout_id?: string | null;
  workout_choice_counts?: WorkoutChoiceCounts;
  /** ADR-746: how many WODs the class holds while they are locked (ADR-551). */
  workout_count?: number;
  current_user_booking?: ScheduleBooking | null;
  /** The member's own guest booking for this class, if any. */
  current_user_guest?: ScheduleBooking | null;
  location_id?: string | null;
  /** ADR-202: the room or area of the branch the class is held in. */
  space_id?: string | null;
  /** ADR-290: `viewable` when «Δες στην κάτοψη» has something to show this viewer. */
  space?: { id: string; name: string; viewable?: boolean } | null;
  /** Staff only: another class shares the space at an overlapping time (a warning). */
  space_overlap?: boolean;
  /** Staff only: the space was made unavailable for this class's time. */
  space_unavailable?: boolean;
  coach_user_id?: string | null;
  /** ADR-200: a paused class takes no new bookings; existing ones stay. */
  paused_at?: string | null;
  /** ADR-200: a cancelled class stays listed, struck through, with its reason. */
  cancelled_at?: string | null;
  cancel_reason?: string | null;
  /** Members only: whether their package includes this class, visits aside. */
  covered_by_package?: boolean;
  /** Members only: until when withdrawing is free; null when no cutoff applies. */
  cancel_free_until?: string | null;
  /** Members only: people you follow who share their bookings and are going (ADR-142 decision 12). */
  friends_going?: FriendGoing[];
  waitlist_count?: number;
  bookings: ScheduleBooking[];
  /** ADR-125: the acting member's own version of this class (members only). */
  my_version?: MemberClassVersion | null;
  /** ADR-125: every member's version of this class (staff only). */
  member_versions?: StaffMemberClassVersion[];
};

export type MemberClassVersion = {
  assignment_id: string;
  master_workout_id: string;
  scheduled_for: string;
  status?: "accepted" | null;
  execution_status?: "completed" | null;
  workout: AssignedWorkoutPreview;
  /** ADR-785: the coach's «Γιατί». */
  instructions?: string | null;
  /** ADR-785: «από coach …». */
  assigned_by_nickname?: string | null;
  /** ADR-785: the class WOD this variant stands in for. */
  variant_of_workout_id?: string | null;
  /** ADR-785: false once the member went back to a WOD of the class. */
  active?: boolean;
};

/** ADR-785: why the roster asks the coach to look at a variant again. */
export type ClassVariantStale = "changed" | "removed";

export type StaffMemberClassVersion = {
  assignment_id: string;
  user_id: string;
  user_nickname?: string | null;
  master_workout_id: string;
  workout_title?: string | null;
  instructions?: string | null;
  assigned_by_nickname?: string | null;
  variant_of_workout_id?: string | null;
  active?: boolean;
  stale?: ClassVariantStale | null;
};

export type ScheduleWindow = {
  start_date: string;
  end_date: string;
  days: number;
  class_types: ClassTypeRecord[];
  slots: ScheduleSlot[];
  locations?: ScheduleLocation[];
  coaches?: ScheduleCoach[];
  /** ADR-230, staff only: the WOD of each day in the window. */
  day_workouts?: DayWorkout[];
};

export type ScheduleSlotPayload = {
  /** Optional (ADR-176): a standalone class without one stays a draft. */
  master_workout_id: string | null;
  class_type_id: string;
  name: string;
  duration_minutes: number;
  scheduled_at: string;
  capacity: number;
  auto_approve: boolean;
  /** ADR-226: minutes a pending request waits for staff; null waits until the class starts. */
  booking_timeout_minutes: number | null;
  /** Optional gym location (ADR-097); null for single-site gyms. */
  location_id?: string | null;
  /** Optional space of the branch (ADR-202). */
  space_id?: string | null;
  /**
   * ADR-847: the class's WODs after `master_workout_id`, in order. Missing:
   * the class keeps the WODs it has.
   */
  additional_workout_ids?: string[];
};

export async function fetchSchedule(
  token: string,
  params: {
    startAt: NonNullable<ScheduleQuery["start_at"]>;
    endAt: NonNullable<ScheduleQuery["end_at"]>;
    days: NonNullable<ScheduleQuery["days"]>;
    classTypeIds: string[];
  },
) {
  const search = new URLSearchParams({
    start_at: params.startAt,
    end_at: params.endAt,
    days: String(params.days),
  });

  params.classTypeIds.forEach((id) => search.append("class_type_ids[]", id));

  return apiRequest<ScheduleWindow>(`/schedule?${search.toString()}`, { token });
}

export async function listAdminClassTypes(token: string) {
  const response = await apiRequest<{ class_types: ClassTypeRecord[] }>("/admin/class-types", { token });
  return response.class_types ?? [];
}

export type ClassTypePayload = {
  name: string;
  sort_order?: number;
  credit_cost?: number;
  kind?: "class" | "event";
  levels?: ClassLevel[];
  audiences?: ClassAudience[];
};

export async function createClassType(token: string, payload: ClassTypePayload) {
  const response = await apiRequest<{ class_type: ClassTypeRecord }>("/admin/class-types", {
    method: "POST",
    token,
    body: payload,
  });
  return response.class_type;
}

export async function updateClassType(
  token: string,
  id: string,
  payload: ClassTypePayload,
) {
  const response = await apiRequest<{ class_type: ClassTypeRecord }>(`/admin/class-types/${id}`, {
    method: "PATCH",
    token,
    body: payload,
  });
  return response.class_type;
}

export async function archiveClassType(token: string, id: string, replacementClassTypeId?: string) {
  const search = new URLSearchParams();
  if (replacementClassTypeId) search.set("replacement_class_type_id", replacementClassTypeId);
  const suffix = search.size > 0 ? `?${search.toString()}` : "";
  const response = await apiRequest<{ class_type: ClassTypeRecord }>(`/admin/class-types/${id}${suffix}`, {
    method: "DELETE",
    token,
  });
  return response.class_type;
}

/**
 * Offline-replay options (ADR-120). `clientOperationId` makes the command
 * idempotent on the server; `organizationSlug` pins a replay to the tenant
 * the user acted in, even if they switched organizations meanwhile.
 */
export type CommandReplayOptions = {
  clientOperationId?: string;
  organizationSlug?: string | null;
};

function pinnedPath(path: string, options?: CommandReplayOptions) {
  return options?.organizationSlug ? `/org/${options.organizationSlug}${path}` : path;
}

export async function createBooking(token: string, slotId: string, options?: CommandReplayOptions) {
  const body: CreateBookingRequest = { slot_id: slotId };
  if (options?.clientOperationId) body.client_operation_id = options.clientOperationId;

  const response = await apiRequest<{ booking: ScheduleBooking }>(pinnedPath("/bookings", options), {
    method: "POST",
    token,
    body,
  });

  return response.booking;
}

/** Self check-in to a booked class, inside its window (TD-105). */
export async function checkInToClass(token: string, bookingId: string) {
  const response = await apiRequest<{ attendance: { scheduled_class_id: string; status: string; marked_at: string } }>(
    `/bookings/${encodeURIComponent(bookingId)}/check-in`,
    { method: "POST", token },
  );
  return response.attendance;
}

export async function joinWaitlist(token: string, slotId: string) {
  const response = await apiRequest<{ booking: ScheduleBooking }>("/bookings/waitlist", {
    method: "POST",
    token,
    body: { slot_id: slotId },
  });

  return response.booking;
}

export async function createGuestBooking(token: string, slotId: string, guestName: string) {
  const response = await apiRequest<{ booking: ScheduleBooking }>("/bookings/guests", {
    method: "POST",
    token,
    body: { slot_id: slotId, guest_name: guestName },
  });

  return response.booking;
}

/**
 * ADR-186 §8: one class per branch in `location_ids`, created together (all
 * or nothing).
 */
export async function createScheduleSlotsAt(token: string, payload: ScheduleSlotPayload, locationIds: string[]) {
  const response = await apiRequest<{ slot: ScheduleSlot; slots: ScheduleSlot[] }>("/admin/schedule/slots", {
    method: "POST",
    token,
    body: { ...payload, location_id: null, location_ids: locationIds },
  });

  return response.slots ?? [response.slot];
}

export async function createScheduleSlot(token: string, payload: ScheduleSlotPayload) {
  const response = await apiRequest<{ slot: ScheduleSlot }>("/admin/schedule/slots", {
    method: "POST",
    token,
    body: payload,
  });

  return response.slot;
}

export async function createScheduleSeries(
  token: string,
  payload: {
    class_type_id: string;
    name: string;
    duration_minutes: number;
    timezone: string;
    starts_on: string;
    ends_on: string | null;
    local_start_time: string;
    weekdays: number[];
    excluded_dates: string[];
    capacity: number;
    auto_approve: boolean;
    /** ADR-226: minutes a pending request waits for staff; null waits until the class starts. */
  booking_timeout_minutes: number | null;
    location_id?: string | null;
    /** ADR-202: the space every class of the series is held in. */
    space_id?: string | null;
    /** ADR-186 §8: one series per branch, created together. */
    location_ids?: string[];
    /** Optional (ADR-176): each occurrence can get its own WOD later. */
    master_workout_id?: string | null;
  },
) {
  type CreatedSeries = { id: string; occurrence_count: number; location_id?: string | null };
  return apiRequest<{ series: CreatedSeries; series_list?: CreatedSeries[] }>(
    "/admin/schedule/slots/series",
    { method: "POST", token, body: payload },
  );
}

/**
 * ADR-200: how far an edit to one class of a series goes. Dates are on the
 * gym's clock, both inclusive.
 */
export type SeriesEditScope = (
  | { scope: "this" }
  | { scope: "all" }
  | { scope: "range"; from: string; to: string }
) & {
  /** ADR-200 §3: every nth class of the scope, counted from this one (1 = all). */
  every?: number;
};

function seriesScopeBody(seriesScope: SeriesEditScope) {
  return {
    series_scope: seriesScope.scope,
    ...(seriesScope.scope === "range" ? { range_from: seriesScope.from, range_to: seriesScope.to } : {}),
    ...(seriesScope.scope !== "this" && seriesScope.every && seriesScope.every > 1 ? { every: seriesScope.every } : {}),
  };
}

export async function updateScheduleSlot(
  token: string,
  slotId: string,
  payload: ScheduleSlotPayload,
  seriesScope: SeriesEditScope = { scope: "this" },
) {
  const response = await apiRequest<{ slot: ScheduleSlot; updated_count: number }>(`/admin/schedule/slots/${slotId}`, {
    method: "PATCH",
    token,
    body: { ...payload, ...seriesScopeBody(seriesScope) },
  });

  return { slot: response.slot, updatedCount: response.updated_count ?? 1 };
}

export const CLASS_ACTIONS = ["pause", "resume", "cancel", "restore", "delete"] as const;
export type ClassAction = (typeof CLASS_ACTIONS)[number];

export type ClassStateResult = {
  action: ClassAction;
  slots: ScheduleSlot[];
  deleted_ids: string[];
  /** Classes changed or deleted. */
  changed_count: number;
  /** Classes left alone (already started, cancelled, or booked for a delete). */
  skipped_count: number;
  skipped_with_bookings: number;
  /** Bookings and waitlist places a cancel released. */
  released_count: number;
};

/**
 * ADR-200 §2: pause, resume, cancel, restore or delete a class and, by the
 * series scope, the other classes of its series.
 */
export async function changeClassState(
  token: string,
  slotId: string,
  action: ClassAction,
  seriesScope: SeriesEditScope = { scope: "this" },
  reason?: string,
) {
  return apiRequest<ClassStateResult>(`/admin/schedule/slots/${slotId}/state`, {
    method: "POST",
    token,
    body: {
      action,
      ...seriesScopeBody(seriesScope),
      ...(action === "cancel" && reason?.trim() ? { reason: reason.trim() } : {}),
    },
  });
}

/** ADR-176: links a WOD to a class; publishes a draft. */
export async function linkScheduleSlotWorkout(token: string, slotId: string, workoutId: string) {
  const response = await apiRequest<{ slot: ScheduleSlot }>(`/admin/schedule/slots/${slotId}/workout`, {
    method: "PUT",
    token,
    body: { master_workout_id: workoutId },
  });

  return response.slot;
}

/** ADR-746: every WOD of a class, in order (the first is the class's WOD). */
export async function setClassWorkouts(token: string, slotId: string, workoutIds: string[]) {
  const response = await apiRequest<{ slot: ScheduleSlot }>(`/admin/schedule/slots/${slotId}/workouts`, {
    method: "PUT",
    token,
    body: { workout_ids: workoutIds },
  });

  return response.slot;
}

/** ADR-746: the coach's «Τώρα» (null = the first WOD). */
export async function setClassLiveWorkout(token: string, slotId: string, workoutId: string | null) {
  const response = await apiRequest<{ slot: ScheduleSlot }>(`/admin/schedule/slots/${slotId}/live-workout`, {
    method: "PUT",
    token,
    body: { workout_id: workoutId },
  });

  return response.slot;
}

/** ADR-746: a coach sets the WOD someone booked does (null = «Θα αποφασίσω στο box»). */
export async function setBookingWorkout(token: string, slotId: string, bookingId: string, workoutId: string | null) {
  await apiRequest<unknown>(`/admin/schedule/slots/${slotId}/bookings/${bookingId}/workout`, {
    method: "PUT",
    token,
    body: { workout_id: workoutId },
  });
}

/** ADR-746: the WOD I do in the class (null = «Θα αποφασίσω στο box»). */
export async function chooseMyClassWorkout(token: string, slotId: string, workoutId: string | null) {
  await apiRequest<unknown>(`/schedule/slots/${slotId}/my-workout`, {
    method: "PUT",
    token,
    body: { workout_id: workoutId },
  });
}

/** ADR-785: I do my variant of the class (true) or one of its WODs (false). */
export async function setMyClassVariantActive(token: string, slotId: string, active: boolean) {
  await apiRequest<unknown>(`/schedule/slots/${slotId}/my-variant`, {
    method: "PUT",
    token,
    body: { active },
  });
}

/** ADR-785: «Κράτησέ τη», after the class WOD changed. */
export async function keepClassVariant(token: string, slotId: string, assignmentId: string) {
  await apiRequest<unknown>(`/admin/schedule/slots/${slotId}/variants/${assignmentId}/keep`, {
    method: "POST",
    token,
  });
}

/** ADR-746: the class's WODs in order, tolerating payloads from before the list existed. */
export function classWorkouts(slot: Pick<ScheduleSlot, "workout" | "workouts">): WorkoutPreview[] {
  if (slot.workouts && slot.workouts.length) return slot.workouts;
  return slot.workout ? [slot.workout] : [];
}

export async function deleteScheduleSlot(token: string, slotId: string) {
  await apiRequest<unknown>(`/admin/schedule/slots/${slotId}`, {
    method: "DELETE",
    token,
  });
}

export async function approveBooking(
  token: string,
  bookingId: string,
  adminMessage?: string,
  options?: CommandReplayOptions,
) {
  const response = await apiRequest<{ booking: ScheduleBooking }>(
    pinnedPath(`/admin/bookings/${bookingId}/approve`, options),
    { method: "PATCH", token, body: resolutionBody(adminMessage, options) },
  );

  return response.booking;
}

export async function rejectBooking(
  token: string,
  bookingId: string,
  adminMessage?: string,
  options?: CommandReplayOptions,
) {
  const response = await apiRequest<{ booking: ScheduleBooking }>(
    pinnedPath(`/admin/bookings/${bookingId}/reject`, options),
    { method: "PATCH", token, body: resolutionBody(adminMessage, options) },
  );

  return response.booking;
}

function resolutionBody(adminMessage: string | undefined, options?: CommandReplayOptions) {
  const body: ResolveBookingRequest = {};
  if (adminMessage) body.admin_message = adminMessage;
  if (options?.clientOperationId) body.client_operation_id = options.clientOperationId;
  return body;
}

/** Withdraws a booking, a guest booking or a waitlist place. `late_cancellation`
 * is true when the visit was still counted because of the cancellation cutoff. */
export async function cancelBooking(token: string, bookingId: string) {
  const response = await apiRequest<{ ok?: boolean; late_cancellation?: boolean } | null>(
    `/bookings/${bookingId}`,
    { method: "DELETE", token },
  );

  return { lateCancellation: response?.late_cancellation === true };
}

/** ADR-904: the member's free-cancellation window, as staff cancelling the seat see it. */
export type CancellationWindow = {
  /** Past the cutoff: cancelling now overrides it (recorded in the activity log). */
  late: boolean;
  cutoff_minutes: number | null;
  deadline: string | null;
};

/** ADR-904: what cancelling a member's seat now means, before staff confirm. */
export async function staffCancellationWindow(token: string, bookingId: string) {
  const response = await apiRequest<{ window: CancellationWindow }>(
    `/admin/bookings/${encodeURIComponent(bookingId)}/cancellation`,
    { token },
  );
  return response.window;
}

/**
 * ADR-904: staff cancel a member's seat; the visit always goes back. Past the
 * cutoff the API refuses (`cancellation_deadline_passed`, the window in
 * `details`); `overrideDeadline` (staff chose to override it) uses the
 * override route, which the activity log records as its own action.
 */
export async function staffCancelBooking(token: string, bookingId: string, overrideDeadline = false) {
  const override = overrideDeadline ? "/override-deadline" : "";
  const response = await apiRequest<{ ok: boolean; deadline_overridden: boolean }>(
    `/admin/bookings/${encodeURIComponent(bookingId)}${override}`,
    { method: "DELETE", token },
  );
  return { deadlineOverridden: response.deadline_overridden === true };
}

/** The window a `cancellation_deadline_passed` refusal carries, else null. */
export function cancellationWindowOf(error: unknown): CancellationWindow | null {
  if (!(error instanceof ApiError) || error.payload?.code !== "cancellation_deadline_passed") return null;
  const details = error.payload.details ?? {};
  return {
    late: true,
    cutoff_minutes: typeof details.cutoff_minutes === "number" ? details.cutoff_minutes : null,
    deadline: typeof details.deadline === "string" ? details.deadline : null,
  };
}

export async function sendSlotMessage(token: string, slotId: string, body: string) {
  await apiRequest(`/schedule/slots/${slotId}/message`, {
    method: "POST",
    token,
    body: { body },
  });
}

// ADR-290: the room of a class, as the people who see the class may see it.
export type ClassRoom = operations["PaleeWeb.ScheduleController.slot_space"]["responses"][200]["content"]["application/json"];

export async function fetchClassRoom(token: string, slotId: string) {
  return apiRequest<ClassRoom>(`/schedule/slots/${slotId}/space`, { token });
}
