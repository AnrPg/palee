"use client";

import Link from "next/link";
import { useId, useMemo, useRef, useState, type ReactNode } from "react";
import { useLocale, useTranslations } from "next-intl";

import { ApiError } from "@/api/client";
import type { DocumentsRequired } from "@/api/documents";
import type { AssignedWorkoutPreview } from "@/api/assigned-workouts";
import { DocumentsGate } from "@/components/documents/DocumentsGate";
import { gateReady, gateSteps } from "@/components/documents/documents-model";
import {
  cancelBooking,
  chooseMyClassWorkout,
  setMyClassVariantActive,
  classLevelsOf,
  classWorkouts,
  joinWaitlist,
  sendSlotMessage,
  type ScheduleCoach,
  type ScheduleLocation,
  type ScheduleSlot,
  type WorkoutPreview,
} from "@/api/schedule";
import { GuestBookingPanel } from "@/components/schedule/GuestBookingPanel";
import {
  isEventSlot,
  localizeMemberBookingError,
  memberSlotState,
  slotCreditCost,
  slotLocationName,
  waitlistPositionLabel,
} from "@/components/schedule/member-booking";
import { MyInjuryWarningsPanel } from "@/components/wellbeing/InjuryWarnings";
import { WodGoalsStrip } from "@/components/wod-goals/WodGoalsStrip";
import { localizeError } from "@/i18n/presentation";
import { useUiTranslations } from "@/i18n/ui";
import { fetchBookingInvite } from "@/api/training-floor";
import { downloadIcsEvent, saveIcs } from "@/lib/ics";
import { readTextSections, SECTIONED_TEXT_MODE } from "@/lib/text-sections";
import { adminHref, useOrganizationSlug } from "@/lib/organization-slug";
import { dateKeyInZone, formatInZone, zonedText } from "@/lib/zoned-time";
import { YourTime } from "@/components/zoned-time";
import { Dialog } from "@/components/ui/Dialog";
import { Popover } from "@/components/ui/Popover";
import { SPARK_ACTIVE_STYLE } from "@/lib/spark";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { ClassStateNotice } from "@/components/schedule/ClassState";
import { ClassWodChips } from "@/components/schedule/ClassWodChips";
import { LinkedText } from "@/components/media/LinkedText";
import { PersonAvatar } from "@/components/social/PersonAvatar";

/**
 * The WOD as the sheet shows it (board 2, Q7): each part with all its
 * movements. A part written as text (ADR-180) shows its whole text, since
 * its exercises live there; a WOD whose parts carry no movements at all
 * (free text) is shown as its text instead (`[]`).
 */
export function wodOutline(workout: WorkoutPreview): { id: string; name: string; movements: string[]; text: string }[] {
  if (workout.authoring_mode === SECTIONED_TEXT_MODE) {
    return readTextSections(workout)
      .map((section) => ({ id: section.id, name: section.title, movements: [], text: section.body.trim() }))
      .filter((section) => section.text || section.name);
  }
  const outline = [...workout.sections]
    .sort((a, b) => (a.order ?? 0) - (b.order ?? 0))
    .map((section) => ({
      id: section.id,
      name: section.name,
      movements: [...section.exercises].sort((a, b) => a.order - b.order).map((exercise) => exercise.name),
      text: "",
    }))
    .filter((section) => section.movements.length > 0 || section.name);
  const noMovements = outline.every((section) => section.movements.length === 0);
  return noMovements && workout.free_text_body?.trim() ? [] : outline;
}

/**
 * Tapping a class in Πρόγραμμα (plan §5a decision 7): the class facts on top,
 * the WOD as movement names, and the one action the member can take fixed at
 * the bottom (board 2, Q5–Q8).
 *
 * One look on every screen (ANR 2026-12-02): the same panel as the staff
 * class page, a tall bottom sheet on phones and an end drawer from `md` up,
 * with the same hierarchy (class type eyebrow, big title, time, coach with
 * photo) and the facts and the WOD each in their own card.
 */
export function ClassSheet({
  slot,
  initialWorkoutId = null,
  timeZone = null,
  coach,
  locations,
  accessToken,
  guestsIncluded,
  busy,
  error,
  onBook,
  onClose,
  onChanged,
  onCancelled,
  documentsGate = null,
}: {
  slot: ScheduleSlot;
  /** ADR-746: the WOD to show first (its name was tapped in the schedule). */
  initialWorkoutId?: string | null;
  /** ADR-179: the gym's zone; the class shows on its clock. */
  timeZone?: string | null;
  /** The class's coach, shown with their photo under the time (as on the staff class page). */
  coach: ScheduleCoach | null;
  locations: ScheduleLocation[];
  accessToken: string;
  guestsIncluded: boolean;
  busy: boolean;
  error: string | null;
  onBook: () => void;
  onClose: () => void;
  /** A waitlist or guest change; the sheet stays open. */
  onChanged: () => void;
  /** The member withdrew their booking; the sheet closes. */
  onCancelled: (result: { lateCancellation: boolean }) => void;
  /**
   * ADR-252: the booking answered `documents_required`. The sheet then lists
   * what to sign or upload, opens each in place, and «Κράτηση» books again
   * once everything is done (mockup s7, option B).
   */
  documentsGate?: DocumentsRequired | null;
}) {
  const t = useTranslations("BoxSchedule");
  const i18n = useUiTranslations();
  const locale = useLocale();
  const organizationSlug = useOrganizationSlug();
  const state = memberSlotState(slot);
  const coachName = coach?.nickname ?? null;
  const [actionBusy, setActionBusy] = useState(false);
  const [actionError, setActionError] = useState<string | null>(null);
  const [messageOpen, setMessageOpen] = useState(false);
  const [messageText, setMessageText] = useState("");
  const [messageState, setMessageState] = useState<"idle" | "sending" | "sent">("idle");
  const [messageError, setMessageError] = useState<string | null>(null);
  const steps = useMemo(() => (documentsGate ? gateSteps(documentsGate) : []), [documentsGate]);
  const [gateDone, setGateDone] = useState<Set<string>>(() => new Set());
  const [gateOpen, setGateOpen] = useState<string | null>(null);
  const gating = steps.length > 0 && state.kind === "bookable";

  const start = new Date(slot.scheduled_at);
  const when = formatInZone(start, timeZone, locale, { weekday: "long", day: "numeric", month: "long" });
  const clock = { format: (at: Date) => zonedText(at, timeZone, locale, "time") };
  const location = slotLocationName(slot, locations);
  const credits = slotCreditCost(slot);
  const levels = classLevelsOf(slot.class_type.levels);
  const ownBooking = state.kind === "booked";
  // ADR-746 (ANR booking picks 1A–3A, 2026-11-23): a class may hold several
  // WODs. Their names show as pills, each opening that WOD; once booked, an
  // optional «Ποιο WOD;» starts at «Θα αποφασίσω στο box».
  const tWods = useTranslations("ClassWods");
  // ADR-920: a limited package opens the class's WOD when free cancellation ends.
  const revealLocked = slot.wod_reveal?.state === "locked" || slot.wod_reveal?.state === "revoked";
  const workouts = classWorkouts(slot);
  const several = workouts.length > 1;
  const myBooking = slot.current_user_booking ?? null;
  const chosenId =
    myBooking?.chosen_workout_id && workouts.some((item) => item.id === myBooking.chosen_workout_id)
      ? myBooking.chosen_workout_id
      : null;
  const [viewedId, setViewedId] = useState<string | null>(initialWorkoutId);
  const [seatsOpen, setSeatsOpen] = useState(false);
  const [choiceBusy, setChoiceBusy] = useState(false);
  const [choiceError, setChoiceError] = useState<string | null>(null);
  const viewed =
    workouts.find((item) => item.id === viewedId) ??
    workouts.find((item) => item.id === chosenId) ??
    workouts.find((item) => item.id === slot.live_workout_id) ??
    workouts[0] ??
    null;
  const focus = viewed?.focus ?? [];
  const counts = slot.workout_choice_counts;

  // ADR-785 (4A): the coach's variant for me; I can do a class WOD instead and come back.
  const variant = slot.my_version ?? null;
  const variantActive = Boolean(variant) && variant?.active !== false;
  const shown = variantActive && variant ? variantPreview(variant.workout) : viewed;

  async function chooseVariant(active: boolean, workoutId?: string) {
    if (choiceBusy) return;
    setChoiceBusy(true);
    setChoiceError(null);
    try {
      await setMyClassVariantActive(accessToken, slot.id, active);
      if (!active && several && workoutId && workoutId !== chosenId) await chooseMyClassWorkout(accessToken, slot.id, workoutId);
      if (workoutId) setViewedId(workoutId);
      onChanged();
    } catch (reason) {
      setChoiceError(localizeError(reason, i18n));
    } finally {
      setChoiceBusy(false);
    }
  }

  async function chooseWorkout(workoutId: string | null) {
    if (choiceBusy || workoutId === chosenId) return;
    setChoiceBusy(true);
    setChoiceError(null);
    try {
      await chooseMyClassWorkout(accessToken, slot.id, workoutId);
      if (workoutId) setViewedId(workoutId);
      onChanged();
    } catch (reason) {
      setChoiceError(localizeError(reason, i18n));
    } finally {
      setChoiceBusy(false);
    }
  }
  const cancelUntil = slot.cancel_free_until ? new Date(slot.cancel_free_until) : null;
  const cancelUntilText = cancelUntil
    ? zonedText(cancelUntil, timeZone, locale, {
        weekday: dateKeyInZone(cancelUntil, timeZone) === dateKeyInZone(start, timeZone) ? undefined : "short",
        hour: "2-digit",
        minute: "2-digit",
      })
    : null;

  async function run(action: () => Promise<void>, kind: "waitlist" | "withdraw") {
    setActionBusy(true);
    setActionError(null);
    try {
      await action();
    } catch (err) {
      setActionError(
        kind === "withdraw" && err instanceof ApiError && err.status === 422
          ? i18n("thisBookingCanNoLongerBeCancelled0dbc8ac")
          : localizeMemberBookingError(err, i18n, locale, kind),
      );
    } finally {
      setActionBusy(false);
    }
  }

  // ADR-359: a booking of mine comes from the server with the feed's UID, so
  // it never shows twice and a later cancellation removes it; anything else
  // (a class I have not booked) is a plain one-off event.
  async function addToCalendar() {
    const booking = slot.current_user_booking;
    if (booking && organizationSlug && accessToken) {
      try {
        saveIcs(await fetchBookingInvite(accessToken, organizationSlug, booking.id), slot.name);
        return;
      } catch {
        // Offline or refused: fall back to the one-off event below.
      }
    }
    downloadIcsEvent({
      title: slot.name,
      date: slot.scheduled_at.slice(0, 10),
      datetime: slot.scheduled_at,
      durationMinutes: slot.duration_minutes,
    });
  }

  function withdraw() {
    const booking = slot.current_user_booking;
    // ADR-904: past the free-cancellation moment the member is told the visit is used.
    const late = pastFreeCancellation(cancelUntil);
    if (!booking || !window.confirm(i18n(late ? "mbCancelLateConfirm" : "cancelYourBookingForThisClass0c2112f"))) return;
    void run(async () => {
      onCancelled(await cancelBooking(accessToken, booking.id));
    }, "withdraw");
  }

  function leaveWaitlist() {
    const booking = slot.current_user_booking;
    if (!booking || !window.confirm(i18n("mbLeaveWaitlistConfirm"))) return;
    void run(async () => {
      await cancelBooking(accessToken, booking.id);
      onChanged();
    }, "waitlist");
  }

  function enterWaitlist() {
    void run(async () => {
      await joinWaitlist(accessToken, slot.id);
      onChanged();
    }, "waitlist");
  }

  async function sendMessage() {
    const text = messageText.trim();
    if (!text) return;
    setMessageState("sending");
    setMessageError(null);
    try {
      await sendSlotMessage(accessToken, slot.id, text);
      setMessageState("sent");
      setMessageText("");
    } catch (err) {
      setMessageState("idle");
      setMessageError(err instanceof Error ? localizeError(err, i18n) : i18n("failedToSendMessage0f22ccd"));
    }
  }

  const primary = "min-h-12 w-full rounded-2xl text-base font-bold disabled:opacity-50";
  const quiet = "min-h-12 w-full rounded-2xl text-sm font-bold disabled:opacity-50";
  let footer: ReactNode = null;
  if (gating) {
    footer = gateOpen ? null : (
      <button
        type="button"
        onClick={onBook}
        disabled={busy || !gateReady(steps, gateDone)}
        className={primary}
        style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
      >
        {t("book")}
      </button>
    );
  } else if (state.kind === "bookable") {
    footer = (
      <button
        type="button"
        onClick={onBook}
        disabled={busy}
        className={primary}
        style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
      >
        {t("book")}
      </button>
    );
  } else if (state.kind === "waitlist_open") {
    footer = (
      <button
        type="button"
        onClick={enterWaitlist}
        disabled={actionBusy}
        className={primary}
        style={{ background: "var(--text)", color: "var(--bg)" }}
      >
        {i18n("mbJoinWaitlist")}
      </button>
    );
  } else if (state.kind === "booked") {
    footer = (
      <button
        type="button"
        onClick={withdraw}
        disabled={actionBusy}
        className={quiet}
        style={{
          background: "color-mix(in srgb, var(--danger) 10%, transparent)",
          border: "1px solid color-mix(in srgb, var(--danger) 28%, transparent)",
          color: "var(--danger)",
        }}
      >
        {actionBusy ? i18n("cancellingcee1848") : i18n("cancelBookingc6085eb")}
      </button>
    );
  } else if (state.kind === "waitlisted") {
    footer = (
      <button
        type="button"
        onClick={leaveWaitlist}
        disabled={actionBusy}
        className={quiet}
        style={{ background: "var(--panel-raised)", border: "1px solid var(--border)", color: "var(--text-soft)" }}
      >
        {i18n("mbLeaveWaitlist")}
      </button>
    );
  } else if (state.kind === "cancelled" || state.kind === "paused") {
    // ADR-200: the reason shows in the sheet; there is nothing to do here.
    footer = null;
  } else {
    footer = (
      <p className="py-3 text-center text-sm" style={{ color: "var(--dim)" }}>
        {state.kind === "past" ? i18n("thisClassHasAlreadyStarteda7aa12f") : i18n("bookingIsUnavailableForThisSlot8a07037")}
      </p>
    );
  }

  const shownError = error ?? actionError;

  return (
    <Dialog
      onClose={onClose}
      // The class type above a class named otherwise (e.g. «CrossFit» over «Open WOD»).
      eyebrow={slot.class_type.name && slot.class_type.name !== slot.name ? slot.class_type.name : undefined}
      title={slot.name}
      titleId="class-sheet-title"
      description={
        <span className="flex flex-col gap-2.5">
          <span className="block first-letter:uppercase" style={{ color: "var(--muted)" }}>
            {when} · {clock.format(start)} · {t("minutes", { count: slot.duration_minutes })}
            <YourTime at={start} zone={timeZone} format="day-time" />
          </span>
          {coach && coachName ? (
            <span className="flex items-center gap-2" style={{ color: "var(--text)" }} data-testid="class-sheet-coach">
              <PersonAvatar name={coachName} url={coach.avatar_url} personId={coach.id} size={32} />
              <span className="min-w-0 truncate font-semibold">{coachName}</span>
            </span>
          ) : null}
        </span>
      }
      variant="panel"
      size="xl"
      headerActions={
        // A cancelled class has nothing to add to a calendar.
        slot.cancelled_at ? undefined : (
          <button
            type="button"
            onClick={() => void addToCalendar()}
            aria-label={i18n("addToCalendar33cead7")}
            className="grid h-10 w-10 place-items-center rounded-full"
            style={{ background: "var(--panel-raised)", color: "var(--text-soft)" }}
          >
            <span aria-hidden="true">📅</span>
          </button>
        )
      }
      footer={
        <div className="flex w-full flex-col gap-2">
          {shownError ? (
            <ErrorNotice>{shownError}</ErrorNotice>
          ) : null}
          {footer}
        </div>
      }
    >
      {gating ? (
        <DocumentsGate
          steps={steps}
          done={gateDone}
          openKey={gateOpen}
          onOpen={setGateOpen}
          onDone={(key) => setGateDone((current) => new Set(current).add(key))}
        />
      ) : (
        <>
          <ClassStateNotice slot={slot} className="mb-4" />
          {/* The class at a glance (ANR 2026-12-02): one status chip per fact, an
              icon and the value; its name and what it means show on hover, focus
              or a tap (phones have no hover). */}
          <ul className="grid grid-cols-2 gap-2 sm:flex sm:flex-wrap" aria-label={t("factsLabel")} data-testid="class-sheet-facts">
            {slot.friends_going && slot.friends_going.length > 0 ? (
              <StatusChip icon="friends" label={t("friendsLabel")} help={t("factFriendsHelp")}>
                {slot.friends_going.map((friend) => friend.nickname ?? "?").join(", ")}
              </StatusChip>
            ) : null}
            <StatusChip
              icon="seats"
              label={t("chipSpots")}
              help={t("factSpotsHelp")}
              tone={slot.spots_remaining > 0 ? "var(--success)" : "var(--warning)"}
              // ADR-746 (2A): the seats are shared by every WOD; a tap shows who does which.
              onPress={several && counts ? () => setSeatsOpen((open) => !open) : undefined}
              expanded={several && counts ? seatsOpen : undefined}
              testId={several && counts ? "class-seats-toggle" : undefined}
            >
              {several && counts
                ? tWods("seatsFree", { free: Math.max(slot.spots_remaining, 0), capacity: slot.capacity })
                : slot.spots_remaining > 0
                  ? t("spotsLeft", { count: slot.spots_remaining })
                  : t("statusFull")}
              {several && counts ? <span aria-hidden="true">{seatsOpen ? " ▴" : " ▾"}</span> : null}
            </StatusChip>
            <StatusChip icon="level" label={t("chipLevel")} help={t("factLevelHelp")}>
              {levels.length === 0 ? t("level_all_levels") : levels.map((value) => t(`level_${value}`)).join(", ")}
            </StatusChip>
            {focus.length > 0 ? (
              <StatusChip icon="focus" label={t("focus")} help={t("factFocusHelp")}>
                {focus.map((value) => t(`focus_${value}`)).join(" · ")}
              </StatusChip>
            ) : null}
            {slot.waitlist_count ? (
              <StatusChip icon="waitlist" label={t("waitlist")} help={t("factWaitlistHelp")}>
                {i18n("mbWaitlistCount", { count: slot.waitlist_count })}
              </StatusChip>
            ) : null}
            {state.kind !== "past" ? (
              <StatusChip icon="cancel" label={t("cancelTitle")} help={t("factCancelHelp")}>
                {cancelUntilText ? t("cancelFreeUntil", { when: cancelUntilText }) : t("cancelAnytime")}
              </StatusChip>
            ) : null}
            {slot.covered_by_package !== undefined ? (
              <StatusChip
                icon="package"
                label={t("package")}
                help={t("factPackageHelp")}
                tone={slot.covered_by_package ? "var(--success)" : "var(--warning)"}
              >
                {slot.covered_by_package ? t("inPackage") : t("outsidePackage")}
              </StatusChip>
            ) : null}
            {credits ? (
              <StatusChip icon="cost" label={t("cost")} help={t("factCostHelp")}>
                {i18n("mbUsesVisits", { count: credits })}
              </StatusChip>
            ) : null}
            {location ? (
              <StatusChip icon="location" label={t("location")} help={t("factLocationHelp")}>
                {location}
              </StatusChip>
            ) : null}
          </ul>

          {several && counts && seatsOpen ? (
            <SeatsByWod
              workouts={workouts}
              counts={counts}
              capacity={slot.capacity}
              undecidedLabel={tWods("undecidedGroup")}
            />
          ) : null}

          {isEventSlot(slot) || !slot.auto_approve ? (
            <div className="mt-3 flex flex-wrap gap-1.5">
              {isEventSlot(slot) ? <Tag>{i18n("mbEventMarker")}</Tag> : null}
              {slot.auto_approve ? null : <Tag tone="var(--warning)">{i18n("requiresApproval4ecb6f5")}</Tag>}
            </div>
          ) : null}

          {state.kind === "booked" ? (
            <Banner tone={state.status === "pending" ? "var(--warning)" : "var(--success)"}>
              <p className="font-bold">
                {state.status === "pending" ? i18n("waitingForCoachApproval123b28c") : i18n("youReConfirmed433ef6b")}
              </p>
              {state.status === "approved" && slot.current_user_booking?.admin_message ? (
                <p className="mt-1" style={{ color: "var(--text-soft)" }}>
                  {slot.current_user_booking.admin_message}
                </p>
              ) : null}
              {state.status === "approved" ? (
                <Link
                  href={adminHref(
                    `/class-timer/${slot.id}/display${several && chosenId ? `?workout=${chosenId}` : ""}`,
                    organizationSlug,
                  )}
                  className="mt-2 inline-block text-sm font-bold underline underline-offset-4"
                >
                  {i18n("classTimerFollowLink")}
                </Link>
              ) : null}
            </Banner>
          ) : null}
          {state.kind === "waitlisted" ? (
            <Banner tone="var(--info)">
              <p className="font-bold">{waitlistPositionLabel(state.position, i18n)}</p>
              <p className="mt-1" style={{ color: "var(--text-soft)" }}>
                {i18n("mbWaitlistExplainer")}
              </p>
            </Banner>
          ) : null}

          {/* The WOD as the class's hero (ANR 2026-12-02): the same Deep surface
              as the staff class page's WOD card, its name large, each part
              numbered in Spark. */}
          <section
            data-surface="deep"
            className="mt-4 overflow-hidden rounded-[1.6rem] p-4 sm:p-5"
            style={{
              background: "radial-gradient(120% 90% at 100% 0%, color-mix(in srgb, var(--spark) 14%, transparent), transparent 55%), var(--bg)",
              color: "var(--text)",
              border: "1px solid var(--border)",
            }}
            data-testid="class-sheet-wod"
          >
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h3 className="flex items-center gap-2 text-[11px] font-bold uppercase tracking-[0.2em]" style={{ color: "var(--spark)" }}>
                <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full" style={{ background: "var(--spark)" }} />
                {t("wod")}
              </h3>
              {variant && variantActive ? (
                <ul className="flex">
                  <StatusChip
                    icon="variation"
                    tone="var(--spark)"
                    label={variant.assigned_by_nickname ? tWods("variationBy", { name: variant.assigned_by_nickname }) : tWods("yourVariation")}
                    help={variant.instructions ? `«${variant.instructions}»` : tWods("variationHelp")}
                    testId="class-sheet-variation"
                  >
                    {tWods("yourVariation")}
                  </StatusChip>
                </ul>
              ) : null}
            </div>
            {/* ANR 2026-12-02: the coach's variation IS the WOD the member sees,
                marked only by a chip; who made it and why sit in its tooltip. */}
            {shown && (!revealLocked || variantActive) ? (
              <p className="mt-1.5 text-2xl font-extrabold leading-tight tracking-tight" style={{ color: "var(--text)" }}>
                {shown.title}
              </p>
            ) : null}
            {several && !variantActive ? (
              <div className="mt-2">
                <ClassWodChips
                  workouts={workouts}
                  viewedId={viewed?.id ?? null}
                  liveId={slot.live_workout_id ?? null}
                  onView={setViewedId}
                  testId="class-sheet-wods"
                />
              </div>
            ) : null}
            {variantActive && shown ? (
              <WodOutline workout={shown} />
            ) : viewed && revealLocked ? (
              // ADR-920: the WOD's name and type show; its content opens when free cancellation ends.
              <p className="mt-2 text-sm" style={{ color: "var(--dim)" }} data-testid="class-sheet-wod-locked">
                <span aria-hidden="true">🔒 </span>
                {slot.wod_reveal?.opens_at
                  ? t("wodOpensAt", { time: formatInZone(slot.wod_reveal.opens_at, timeZone, locale, "time") })
                  : t("wodOpensWithPlace")}
              </p>
            ) : viewed ? <WodOutline workout={viewed} /> : (
              <p className="mt-2 text-sm" style={{ color: "var(--dim)" }}>
                {/* ADR-551: the server keeps the WOD while the member's access is closed. */}
                {slot.wod_locked
                  ? (slot.workout_count ?? 0) > 1
                    ? `${tWods("wodCount", { count: slot.workout_count ?? 0 })} · ${t("wodLocked")}`
                    : t("wodLocked")
                  : t("wodNotPosted")}
              </p>
            )}
            {viewed && !revealLocked && !variantActive ? <WodGoalsStrip workoutId={viewed.id} className="mt-3" /> : null}
            {variant && ownBooking && workouts.length ? (
              <div className="mt-4 flex flex-wrap items-center gap-1.5 border-t pt-3" style={{ borderColor: "var(--border)" }}>
                {variantActive ? (
                  <>
                    <span className="me-1 text-xs" style={{ color: "var(--muted)" }}>
                      {tWods("variationOrClass")}
                    </span>
                    {workouts.map((item) => (
                      <button
                        key={item.id}
                        type="button"
                        disabled={choiceBusy}
                        data-testid="class-sheet-variation-class-wod"
                        className="min-h-9 max-w-[14rem] truncate rounded-full px-3 text-xs font-semibold disabled:opacity-60"
                        style={{ border: "1px solid var(--border)", color: "var(--text-soft)", background: "transparent" }}
                        onClick={() => void chooseVariant(false, item.id)}
                      >
                        {item.title}
                      </button>
                    ))}
                  </>
                ) : (
                  <button
                    type="button"
                    disabled={choiceBusy}
                    data-testid="class-sheet-variation-back"
                    className="min-h-9 rounded-full px-3.5 text-xs font-semibold disabled:opacity-60"
                    style={SPARK_ACTIVE_STYLE}
                    onClick={() => void chooseVariant(true)}
                  >
                    {tWods("variationBackToMine")}
                  </button>
                )}
                {choiceError && variantActive ? <ErrorNotice variant="field" className="mt-2 w-full">{choiceError}</ErrorNotice> : null}
              </div>
            ) : null}
          </section>

          {several && ownBooking && !variantActive ? (
            <section className="mt-4" data-testid="class-my-wod">
              <h3 className="text-sm font-semibold" style={{ color: "var(--text)" }}>
                {tWods("whichWod")}{" "}
                <span className="font-normal" style={{ color: "var(--muted)" }}>
                  · {tWods("optional")}
                </span>
              </h3>
              {myBooking?.workout_chosen_by_coach && chosenId ? (
                <p className="mt-1 text-xs" style={{ color: "var(--muted)" }} data-testid="class-my-wod-by-coach">
                  {tWods("coachSetYou", { title: workouts.find((item) => item.id === chosenId)?.title ?? "" })}
                </p>
              ) : null}
              <div role="radiogroup" aria-label={tWods("whichWod")} aria-busy={choiceBusy} className="mt-2 flex flex-wrap gap-1.5">
                {[{ id: null, title: tWods("decideAtBox") }, ...workouts.map((item) => ({ id: item.id as string | null, title: item.title }))].map(
                  (option) => {
                    const checked = option.id === chosenId;
                    return (
                      <button
                        key={option.id ?? "undecided"}
                        type="button"
                        role="radio"
                        aria-checked={checked}
                        disabled={choiceBusy}
                        data-testid="class-my-wod-option"
                        className="min-h-10 max-w-[14rem] truncate rounded-full px-3.5 text-sm font-semibold disabled:opacity-60"
                        style={
                          checked
                            ? { background: "var(--primary)", color: "var(--primary-contrast)" }
                            : { border: "1px solid var(--border)", color: "var(--text-soft)" }
                        }
                        onClick={() => void chooseWorkout(option.id)}
                      >
                        {option.title}
                      </button>
                    );
                  },
                )}
              </div>
              {choiceError ? <ErrorNotice variant="field" className="mt-2">{choiceError}</ErrorNotice> : null}
            </section>
          ) : null}

          {viewed && ownBooking ? (
            <div className="mt-4">
              <MyInjuryWarningsPanel
                accessToken={accessToken}
                workoutId={viewed.id}
                surface="class_detail"
                sourceContextId={slot.id}
              />
            </div>
          ) : null}

          <GuestBookingPanel accessToken={accessToken} guestsIncluded={guestsIncluded} onChanged={onChanged} slot={slot} />

          <section className="mt-5">
            {messageState === "sent" ? (
              <p className="text-sm font-semibold" style={{ color: "var(--success)" }}>
                ✓ {i18n("messageSent9cf1b68")}
              </p>
            ) : messageOpen ? (
              <div className="flex flex-col gap-2">
                <textarea
                  value={messageText}
                  onChange={(event) => setMessageText(event.target.value)}
                  maxLength={1000}
                  rows={3}
                  aria-label={i18n("messageYourCoachc0c790e")}
                  placeholder={i18n("typeYourMessage6733d4f")}
                  className="w-full resize-none rounded-2xl p-3 text-sm outline-none"
                  style={{ background: "var(--panel-raised)", border: "1px solid var(--border)", color: "var(--text)" }}
                />
                {messageError ? (
                  <ErrorNotice variant="field">{messageError}</ErrorNotice>
                ) : null}
                <button
                  type="button"
                  onClick={() => void sendMessage()}
                  disabled={messageState === "sending" || !messageText.trim()}
                  className="min-h-10 self-end rounded-full px-5 text-sm font-bold disabled:opacity-40"
                  style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
                >
                  {i18n("send9bc2575")}
                </button>
              </div>
            ) : (
              <button
                type="button"
                onClick={() => setMessageOpen(true)}
                className="text-sm font-semibold underline-offset-4 hover:underline"
                style={{ color: "var(--text-soft)" }}
              >
                {i18n("messageYourCoachc0c790e")}
              </button>
            )}
          </section>
        </>
      )}
    </Dialog>
  );
}

const CHIP_ICONS = {
  variation: <path d="M12 3l1.9 4.6L18.5 9l-4.6 1.9L12 15.5l-1.9-4.6L5.5 9l4.6-1.4ZM18.5 15l.8 2 2 .8-2 .8-.8 2-.8-2-2-.8 2-.8Z" />,
  seats: <path d="M16 19v-1.5a3.5 3.5 0 0 0-3.5-3.5h-5A3.5 3.5 0 0 0 4 17.5V19M10 10.5a3 3 0 1 0 0-6 3 3 0 0 0 0 6ZM20 19v-1.5a3.5 3.5 0 0 0-2.6-3.4M15.5 4.6a3 3 0 0 1 0 5.8" />,
  level: <path d="M5 19v-4M10 19v-8M15 19v-11M20 19V4" />,
  focus: <path d="M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18ZM12 16.5a4.5 4.5 0 1 0 0-9 4.5 4.5 0 0 0 0 9ZM12 12h.01" />,
  waitlist: <path d="M8 6h12M8 12h12M8 18h12M4 6h.01M4 12h.01M4 18h.01" />,
  cancel: <path d="M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18ZM12 7.5V12l3 2" />,
  package: <path d="M4 8.5A1.5 1.5 0 0 1 5.5 7h13A1.5 1.5 0 0 1 20 8.5V10a2 2 0 0 0 0 4v1.5a1.5 1.5 0 0 1-1.5 1.5h-13A1.5 1.5 0 0 1 4 15.5V14a2 2 0 0 0 0-4ZM14 7v10" />,
  cost: <path d="M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18ZM15 9.5c-.6-.9-1.7-1.5-3-1.5-1.9 0-3 1-3 2.2 0 3 6 1.6 6 4.6 0 1.2-1.1 2.2-3 2.2-1.3 0-2.4-.6-3-1.5M12 6.5v11" />,
  location: <path d="M12 21s-6.5-5.6-6.5-11a6.5 6.5 0 0 1 13 0c0 5.4-6.5 11-6.5 11ZM12 12.5a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5Z" />,
  friends: <path d="M12 20s-7-4.4-7-10a4 4 0 0 1 7-2.6A4 4 0 0 1 19 10c0 5.6-7 10-7 10Z" />,
} as const;

/**
 * One fact of the class as a status chip (ANR 2026-12-02): an icon and the
 * value, tinted by `tone`. Its name and a line on what it means open in a
 * small box on hover (mouse), keyboard focus or a tap; `onPress` gives the
 * tap its own job instead (the seats of a multi-WOD class).
 */
function StatusChip({
  icon,
  label,
  help,
  tone = "var(--primary-strong)",
  onPress,
  expanded,
  testId,
  children,
}: {
  icon: keyof typeof CHIP_ICONS;
  label: string;
  help: string;
  tone?: string;
  onPress?: () => void;
  expanded?: boolean;
  testId?: string;
  children: ReactNode;
}) {
  const anchorRef = useRef<HTMLButtonElement>(null);
  const tipId = useId();
  const [tip, setTip] = useState(false);
  return (
    <li>
      <button
        ref={anchorRef}
        type="button"
        aria-describedby={tip ? tipId : undefined}
        aria-expanded={expanded}
        data-testid={testId}
        className="flex h-full min-h-11 w-full items-center gap-2 rounded-full py-1.5 ps-1.5 pe-3.5 text-start text-sm font-semibold leading-tight transition-colors sm:inline-flex sm:h-auto sm:w-auto"
        style={{
          background: `color-mix(in srgb, ${tone} 9%, var(--panel))`,
          border: `1px solid color-mix(in srgb, ${tone} 26%, var(--border))`,
          color: "var(--text)",
        }}
        onPointerEnter={(event) => {
          if (event.pointerType === "mouse") setTip(true);
        }}
        onPointerLeave={(event) => {
          if (event.pointerType === "mouse") setTip(false);
        }}
        onFocus={() => setTip(true)}
        onBlur={() => setTip(false)}
        onClick={() => (onPress ? onPress() : setTip((open) => !open))}
      >
        <span
          aria-hidden="true"
          className="grid h-7 w-7 shrink-0 place-items-center rounded-full"
          style={{ background: `color-mix(in srgb, ${tone} 16%, var(--panel))`, color: tone }}
        >
          <svg width={16} height={16} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.9} strokeLinecap="round" strokeLinejoin="round">
            {CHIP_ICONS[icon]}
          </svg>
        </span>
        <span className="sr-only">{label}: </span>
        <span className="min-w-0">{children}</span>
      </button>
      <Popover
        anchorRef={anchorRef}
        open={tip}
        onClose={() => setTip(false)}
        width={240}
        restoreFocus={false}
        className="pointer-events-none rounded-xl text-start text-xs leading-5 shadow-xl"
        style={{ background: "var(--panel-raised)", border: "1px solid var(--border-strong)", color: "var(--text-soft)" }}
      >
        <div id={tipId} role="tooltip" className="px-3 py-2">
          <p className="text-[11px] font-semibold uppercase tracking-[0.14em]" style={{ color: "var(--dim)" }}>
            {label}
          </p>
          <p className="mt-0.5">{help}</p>
        </div>
      </Popover>
    </li>
  );
}

function Tag({ tone, children }: { tone?: string; children: ReactNode }) {
  const color = tone ?? "var(--primary-strong)";
  return (
    <span
      className="rounded-full px-2.5 py-0.5 text-xs font-bold"
      style={{ background: `color-mix(in srgb, ${color} 14%, transparent)`, color }}
    >
      {children}
    </span>
  );
}

function Banner({ tone, children }: { tone: string; children: ReactNode }) {
  return (
    <div
      className="mt-4 rounded-2xl px-4 py-3 text-sm"
      style={{
        background: `color-mix(in srgb, ${tone} 12%, transparent)`,
        border: `1px solid color-mix(in srgb, ${tone} 30%, transparent)`,
        color: tone,
      }}
    >
      {children}
    </div>
  );
}

/** ADR-746 (2A): who does which WOD, out of the class's shared seats. */
function SeatsByWod({
  workouts,
  counts,
  capacity,
  undecidedLabel,
}: {
  workouts: WorkoutPreview[];
  counts: NonNullable<ScheduleSlot["workout_choice_counts"]>;
  capacity: number;
  undecidedLabel: string;
}) {
  const rows = [
    ...workouts.map((workout) => ({
      key: workout.id,
      label: workout.title,
      count: counts.workouts.find((entry) => entry.workout_id === workout.id)?.count ?? 0,
    })),
    { key: "undecided", label: undecidedLabel, count: counts.undecided },
  ];
  return (
    <ul className="mt-3 flex flex-col gap-2 rounded-2xl p-3" style={{ background: "var(--panel-muted)" }} data-testid="class-seats-by-wod">
      {rows.map((row) => (
        <li key={row.key} className="text-sm">
          <div className="flex items-baseline justify-between gap-2">
            <span className="min-w-0 truncate" style={{ color: "var(--text)" }}>
              {row.label}
            </span>
            <span className="tabular-nums font-semibold" style={{ color: "var(--text-soft)" }}>
              {row.count}
            </span>
          </div>
          <div aria-hidden="true" className="mt-1 h-1.5 overflow-hidden rounded-full" style={{ background: "var(--border)" }}>
            <div
              className="h-full rounded-full"
              style={{ width: `${capacity > 0 ? Math.min(100, (row.count / capacity) * 100) : 0}%`, background: "var(--primary)" }}
            />
          </div>
        </li>
      ))}
    </ul>
  );
}

/** The coach's variation in the shape the class WOD outline reads. */
function variantPreview(workout: AssignedWorkoutPreview): WorkoutPreview {
  return {
    ...workout,
    type: workout.type ?? "",
    sections: workout.sections.map((section, index) => ({ ...section, id: section.id ?? `variation-${index}` })),
  } as WorkoutPreview;
}

function WodOutline({ workout }: { workout: WorkoutPreview }) {
  const outline = wodOutline(workout);
  if (outline.length === 0) {
    const text = workout.free_text_body?.trim();
    return text ? (
      <p className="mt-2 whitespace-pre-line text-sm" style={{ color: "var(--text)" }}>
        <LinkedText text={text} />
      </p>
    ) : null;
  }
  return (
    <ol className="mt-3 flex flex-col gap-3.5 leading-6">
      {outline.map((section, index) => (
        <li key={section.id} className="flex gap-3">
          <span
            aria-hidden="true"
            className="mt-0.5 grid h-6 w-6 shrink-0 place-items-center rounded-full text-[11px] font-extrabold tabular-nums"
            style={{ background: "color-mix(in srgb, var(--spark) 18%, transparent)", color: "var(--spark)" }}
          >
            {index + 1}
          </span>
          <div className="min-w-0 flex-1">
          {section.name ? (
            <p className="text-sm font-bold" style={{ color: "var(--text)" }}>
              {section.name}
            </p>
          ) : null}
          {section.movements.length > 0 ? (
            <p className="text-sm" style={{ color: "var(--text-soft)" }}>
              {section.movements.join(" · ")}
            </p>
          ) : null}
          {section.text ? (
            <p className="whitespace-pre-line text-sm" style={{ color: "var(--text-soft)" }}>
              <LinkedText text={section.text} />
            </p>
          ) : null}
          </div>
        </li>
      ))}
    </ol>
  );
}

/** ADR-904: whether withdrawing now is past the free-cancellation moment (read at tap time). */
function pastFreeCancellation(until: Date | null) {
  return until !== null && Date.now() >= until.getTime();
}
