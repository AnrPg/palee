"use client";

import { useState, type ReactNode } from "react";
import { useLocale, useTranslations } from "next-intl";

import { adminRecordAttendance, adminRemoveAttendance } from "@/api/admin";
import { deleteAssignedWorkout } from "@/api/assigned-workouts";
import {
  keepClassVariant,
  setBookingWorkout,
  type ScheduleBooking,
  type ScheduleSlot,
  type StaffMemberClassVersion,
  type WorkoutPreview,
} from "@/api/schedule";
import type { ClassVisitPerson } from "@/api/training-floor";
import { splitRoster } from "@/components/schedule/admin-roster";
import { NewTodayCard, VisitBadgeChips } from "@/components/schedule/VisitBadges";
import { SemanticLabel } from "@/components/semantic-label";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { InlineConfirm } from "@/components/ui/InlineConfirm";
import { MoreMenu } from "@/components/ui/MoreMenu";
import { PersonAvatar } from "@/components/social/PersonAvatar";
import { localizeError } from "@/i18n/presentation";
import type { VariationPerson } from "@/lib/group-variations";
import { useUiTranslations } from "@/i18n/ui";
import { zonedText } from "@/lib/zoned-time";
import { SPARK_ACTIVE_STYLE, SPARK_CREATE_STYLE } from "@/lib/spark";
import { newcomers, visitFor } from "@/lib/training-floor";

import { AddToClassDialog } from "./AddToClassDialog";
import { CancelBookingDialog } from "./CancelBookingDialog";

/** The person a booking is for: the guest with their host, else the member. */
export function useBookingLabel() {
  const i18n = useUiTranslations();
  return (booking: ScheduleBooking) => {
    const member = booking.user_nickname ?? booking.user_id;
    return booking.guest_name ? i18n("admRosterGuest", { name: booking.guest_name, member }) : member;
  };
}

/**
 * «Συμμετέχοντες» on the staff class page: who is coming, then the waitlist
 * in offer order and members' own versions of the class (ADR-125). Pending
 * requests are not here: they wait at the top of the page with their buttons.
 *
 * From the moment the box's check-in window opens (`checkInOpen`), each
 * booked member gets «Ήρθε;». Whatever records attendance (this button, the
 * member's own check-in, a QR scan at the door) refreshes the page over the
 * schedule topic, so the row turns to «Ήρθε» by itself. Tapping «✓ Ήρθε»
 * takes it back (a wrong tap, or someone who checked in and left): the
 * booking stays and the visit is held again.
 *
 * ADR-746 (ANR pick 4A, 2026-11-23): with several WODs the people are grouped
 * by the WOD they do, then «Αποφασίζουν στο box». Each row's WOD chip lets the
 * coach set it, also over a member's own choice (a wrong tap, a change of
 * mind); the member then sees «Ο coach σού έβαλε …» and can still change it.
 *
 * ADR-785 (ANR picks 1A, 5A, 2026-11-28): each member's row menu also holds
 * «Παραλλαγή μόνο για …» (or, once they have one, «Αλλαγή παραλλαγής…» and
 * «Σβήσιμο παραλλαγής»). A variant shows as «Παραλλαγή» on the row; when the
 * class WOD it came from changed or left the class, the row says so with
 * «Κράτησέ τη» and «Φτιάξ' τη ξανά». Variants of members who have not booked
 * are listed under the roster.
 *
 * ADR-904 (ANR, 2026-12-01): each row's menu also holds «Ακύρωση κράτησης»
 * (`canCancel`), for a seat without a recorded attendance: the visit goes
 * back, and past the member's cutoff the dialog asks to override it.
 */
export function StaffClassRoster({
  slot,
  accessToken,
  checkInOpen,
  badgeFor,
  visits,
  onChanged,
  workouts = [],
  canAdd = false,
  canCancel = false,
  onVariation,
  timeZone = null,
}: {
  slot: ScheduleSlot;
  accessToken: string;
  checkInOpen: boolean;
  badgeFor?: (booking: ScheduleBooking) => ReactNode;
  visits?: ClassVisitPerson[];
  onChanged?: () => void;
  /** ADR-746: the class's WODs in order; more than one groups the people. */
  workouts?: WorkoutPreview[];
  /** ADR-790: «+ Προσθήκη» (book, or the waitlist when full), before the class starts. */
  canAdd?: boolean;
  /** ADR-904: «Ακύρωση κράτησης» in each row's menu, until the class ends. */
  canCancel?: boolean;
  /** ADR-785: staff who manage coaching open a person's variation form (absent = no variations). */
  onVariation?: (person: VariationPerson) => void;
  /** The box's clock, for the time of a check-in (ADR-179). */
  timeZone?: string | null;
}) {
  const tWods = useTranslations("ClassWods");
  const i18n = useUiTranslations();
  const t = useTranslations("StaffClass");
  const tTrials = useTranslations("Trials");
  const tWait = useTranslations("StaffWaitlist");
  const [adding, setAdding] = useState(false);
  const [cancelling, setCancelling] = useState<ScheduleBooking | null>(null);
  const personLabel = useBookingLabel();
  const { booked, waitlist } = splitRoster(slot.bookings);
  const coming = booked.filter((booking) => booking.status !== "pending");
  const approved = coming.filter((booking) => booking.status === "approved");
  // Set here before the refresh lands, so a tap answers at once. Each entry
  // remembers the status it replaced: once the server's answer differs (the
  // refresh, or a check-in after it), the server's status wins again.
  const [marked, setMarked] = useState<Record<string, { status: string | null; over: string | null }>>({});
  const [busy, setBusy] = useState<string | null>(null);
  // ADR-850 (ANR pick 11A): taking back the member's own check-in asks first.
  const [undoing, setUndoing] = useState<string | null>(null);
  const tMoments = useTranslations("ClassMoments");
  const [error, setError] = useState<string | null>(null);
  const attendanceOf = (booking: ScheduleBooking) => {
    const server = booking.attendance_status ?? null;
    const local = marked[booking.id];
    return local && local.over === server ? local.status : server;
  };
  const arrived = approved.filter((booking) => attendanceOf(booking) === "attended").length;
  const several = workouts.length > 1;
  const workoutOf = (booking: ScheduleBooking) =>
    booking.chosen_workout_id && workouts.some((workout) => workout.id === booking.chosen_workout_id)
      ? booking.chosen_workout_id
      : null;
  const groups: { key: string; title: string; people: ScheduleBooking[] }[] = several
    ? [
        ...workouts.map((workout) => ({
          key: workout.id,
          title: workout.title,
          people: coming.filter((booking) => workoutOf(booking) === workout.id),
        })),
        { key: "undecided", title: tWods("undecidedGroup"), people: coming.filter((booking) => !workoutOf(booking)) },
      ].filter((group) => group.people.length > 0)
    : [{ key: "all", title: "", people: coming }];

  async function chooseWorkout(booking: ScheduleBooking, workoutId: string | null) {
    setBusy(booking.id);
    setError(null);
    try {
      await setBookingWorkout(accessToken, slot.id, booking.id, workoutId);
      onChanged?.();
    } catch (reason) {
      setError(localizeError(reason, i18n));
    } finally {
      setBusy(null);
    }
  }

  const versions = slot.member_versions ?? [];
  const versionOf = (userId: string) => versions.find((version) => version.user_id === userId);
  const bookedIds = new Set(coming.map((booking) => booking.user_id));
  const offeredVersions = versions.filter((version) => !bookedIds.has(version.user_id));

  async function runVariant(key: string, action: () => Promise<void>) {
    setBusy(key);
    setError(null);
    try {
      await action();
      onChanged?.();
    } catch (reason) {
      setError(localizeError(reason, i18n));
    } finally {
      setBusy(null);
    }
  }

  function openVariation(userId: string, nickname: string) {
    onVariation?.({ userId, nickname, hasVersion: Boolean(versionOf(userId)), booked: bookedIds.has(userId) });
  }

  function variantItems(userId: string, name: string, version: StaffMemberClassVersion | undefined) {
    if (!onVariation) return [];
    return version
      ? [
          { label: tWods("variationChange"), onSelect: () => openVariation(userId, name), testId: "class-roster-variation" },
          {
            label: tWods("variationRemove"),
            tone: "danger" as const,
            disabled: busy === version.assignment_id,
            onSelect: () => void runVariant(version.assignment_id, () => deleteAssignedWorkout(accessToken, version.assignment_id)),
            testId: "class-roster-variation-remove",
          },
        ]
      : [{ label: tWods("variationFor", { name }), onSelect: () => openVariation(userId, name), testId: "class-roster-variation" }];
  }

  function staleNotice(userId: string, name: string, version: StaffMemberClassVersion | undefined) {
    if (!version?.stale) return null;
    const of = workouts.find((workout) => workout.id === version.variant_of_workout_id)?.title ?? slot.workout?.title ?? "WOD";
    return (
      <div
        className="mt-1.5 rounded-xl px-3 py-2 text-xs"
        style={{ background: "color-mix(in srgb, var(--danger) 9%, var(--panel))", border: "1px solid color-mix(in srgb, var(--danger) 35%, var(--border))", color: "var(--text)" }}
        data-testid="class-roster-variation-stale"
      >
        <p className="font-semibold">
          {version.stale === "removed" ? tWods("variationStaleRemoved") : tWods("variationStaleChanged", { title: of })}
        </p>
        <div className="mt-1.5 flex flex-wrap gap-2">
          {version.stale === "changed" ? (
            <button
              type="button"
              disabled={busy === version.assignment_id}
              className="min-h-9 rounded-full px-3 font-semibold disabled:opacity-60"
              style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
              onClick={() => void runVariant(version.assignment_id, () => keepClassVariant(accessToken, slot.id, version.assignment_id))}
            >
              {tWods("variationKeep")}
            </button>
          ) : null}
          {onVariation ? (
            <button
              type="button"
              className="min-h-9 rounded-full px-3 font-semibold"
              style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
              onClick={() => openVariation(userId, name)}
            >
              {tWods("variationRedo")}
            </button>
          ) : null}
        </div>
      </div>
    );
  }

  function variantTag(version: StaffMemberClassVersion | undefined) {
    if (!version) return null;
    return (
      <span
        className="rounded-full px-2 py-0.5 text-[11px] font-bold"
        style={version.active === false ? { background: "var(--panel-muted)", color: "var(--dim)" } : SPARK_ACTIVE_STYLE}
        title={version.workout_title ?? undefined}
        data-testid="class-roster-variation-tag"
      >
        {version.active === false ? tWods("variationSetAside") : tWods("variationTag")}
      </span>
    );
  }

  // ADR-904: a seat whose attendance is recorded is not cancelled; «Ήρθε» goes first.
  function cancelItems(booking: ScheduleBooking) {
    if (!canCancel || attendanceOf(booking)) return [];
    return [
      {
        label: t("cancelBooking"),
        tone: "danger" as const,
        disabled: busy === booking.id,
        onSelect: () => setCancelling(booking),
        testId: "class-roster-cancel",
      },
    ];
  }

  async function setArrived(booking: ScheduleBooking, here: boolean) {
    setBusy(booking.id);
    setError(null);
    try {
      if (here) await adminRecordAttendance(accessToken, slot.id, booking.user_id, { status: "attended" });
      else await adminRemoveAttendance(accessToken, slot.id, booking.user_id);
      const over = booking.attendance_status ?? null;
      setMarked((current) => ({ ...current, [booking.id]: { status: here ? "attended" : null, over } }));
      onChanged?.();
    } catch (reason) {
      setError(localizeError(reason, i18n));
    } finally {
      setBusy(null);
    }
  }

  return (
    <section aria-labelledby={`class-people-${slot.id}`} data-testid="class-roster">
      <div className="flex items-baseline justify-between gap-3">
        <h3 id={`class-people-${slot.id}`} className="text-lg font-semibold" style={{ color: "var(--text)" }}>
          {t("people")}
        </h3>
        <p className="text-xs font-semibold" style={{ color: "var(--muted)" }} data-testid="class-roster-count">
          {checkInOpen && approved.length
            ? t("arrivedCount", { arrived, booked: approved.length })
            : t("bookedCount", { booked: slot.approved_booking_count, capacity: slot.capacity })}
        </p>
      </div>

      <div className="mt-3 space-y-3">
        <NewTodayCard
          people={newcomers(visits).filter((person) => coming.some((booking) => booking.id === person.booking_id))}
          nameFor={(person) => {
            const booking = coming.find((entry) => entry.id === person.booking_id);
            return booking ? personLabel(booking) : (person.guest_name ?? "?");
          }}
        />
        {error ? <ErrorNotice variant="field">{error}</ErrorNotice> : null}
        {coming.length === 0 ? (
          <p className="text-sm" style={{ color: "var(--dim)" }}>
            {i18n("noBookingsYetdb81e7a")}
          </p>
        ) : (
          groups.map((group) => (
            <div key={group.key} data-testid={several ? "class-roster-wod-group" : undefined}>
              {several ? (
                <h4
                  className="mt-2 flex items-baseline justify-between gap-2 text-sm font-semibold"
                  style={{ color: "var(--text)" }}
                >
                  <span className="min-w-0 truncate">{group.title}</span>
                  <span className="text-xs tabular-nums" style={{ color: "var(--muted)" }}>
                    {group.people.length}
                  </span>
                </h4>
              ) : null}
          <ul className="divide-y" style={{ borderColor: "var(--border)" }}>
            {group.people.map((booking) => {
              const label = personLabel(booking);
              const visit = visitFor(visits, booking.id);
              const attendance = attendanceOf(booking);
              // A guest seat has no attendance of its own.
              const canMark = checkInOpen && booking.status === "approved" && !booking.guest_name;
              const version = booking.guest_name ? undefined : versionOf(booking.user_id);
              const personItems = [
                ...(booking.guest_name ? [] : variantItems(booking.user_id, label, version)),
                ...cancelItems(booking),
              ];
              return (
                <li key={booking.id} className="flex items-center gap-3 py-2.5" style={{ borderColor: "var(--border)" }}>
                  {/* A guest seat shows its own name, never the host's photo. */}
                  <PersonAvatar
                    name={label}
                    url={booking.guest_name ? null : booking.user_avatar_url}
                    personId={booking.guest_name ? null : booking.user_id}
                    size={36}
                  />
                  <div className="min-w-0 flex-1">
                    <p className="flex flex-wrap items-center gap-1.5 text-sm font-semibold" style={{ color: "var(--text)" }}>
                      <span className="truncate">{label}</span>
                      {booking.kind === "trial" ? (
                        <span className="rounded-full px-2 py-0.5 text-[11px] font-bold" style={SPARK_ACTIVE_STYLE}>
                          {tTrials("tag")}
                        </span>
                      ) : null}
                      {visit ? <VisitBadgeChips badges={visit.badges} via={visit.via} skipTrial={booking.kind === "trial"} /> : null}
                      {badgeFor?.(booking)}
                      {variantTag(version)}
                    </p>
                    {booking.status !== "approved" ? (
                      <p className="mt-0.5 text-xs" style={{ color: "var(--dim)" }}>
                        <SemanticLabel value={booking.status} />
                      </p>
                    ) : null}
                    {booking.admin_message ? (
                      <p className="mt-0.5 text-xs" style={{ color: "var(--muted)" }}>
                        {booking.admin_message}
                      </p>
                    ) : null}
                    {staleNotice(booking.user_id, label, version)}
                    {attendance === "attended" ? <MarkedBy booking={booking} marked={marked[booking.id]} timeZone={timeZone} /> : null}
                    {undoing === booking.id ? (
                      <InlineConfirm
                        className="mt-2"
                        framed
                        testId="class-arrived-undo"
                        question={tMoments("undo.question", { name: label })}
                        cancelLabel={tMoments("undo.keep")}
                        confirmLabel={tMoments("undo.confirm")}
                        busy={busy === booking.id}
                        onCancel={() => setUndoing(null)}
                        onConfirm={() => {
                          setUndoing(null);
                          void setArrived(booking, false);
                        }}
                      />
                    ) : null}
                  </div>
                  {several && !booking.guest_name ? (
                    <MoreMenu
                      label={tWods("setPersonWod", { name: label })}
                      testId="class-roster-wod"
                      trigger={{
                        text:
                          version && version.active !== false
                            ? tWods("variationTag")
                            : (workouts.find((workout) => workout.id === workoutOf(booking))?.title ??
                              tWods("undecidedShort")),
                        className: "max-w-[8rem] truncate min-h-9 rounded-full px-3 text-xs font-semibold",
                        style: { border: "1px solid var(--border)", color: "var(--text-soft)", background: "var(--panel)" },
                      }}
                      items={[
                        ...workouts.map((workout) => ({
                          label: workout.title,
                          disabled: busy === booking.id || workoutOf(booking) === workout.id,
                          onSelect: () => void chooseWorkout(booking, workout.id),
                        })),
                        {
                          label: tWods("decideAtBox"),
                          disabled: busy === booking.id || !workoutOf(booking),
                          onSelect: () => void chooseWorkout(booking, null),
                        },
                        ...variantItems(booking.user_id, label, version),
                        ...cancelItems(booking),
                      ]}
                    />
                  ) : personItems.length > 0 ? (
                    <MoreMenu
                      label={tWods("personMenu", { name: label })}
                      testId="class-roster-person-menu"
                      items={personItems}
                    />
                  ) : null}
                  {attendance === "attended" ? (
                    booking.status === "approved" && !booking.guest_name ? (
                      <button
                        type="button"
                        disabled={busy === booking.id}
                        aria-label={t("unmarkArrived", { name: label })}
                        className="min-h-10 shrink-0 rounded-full px-3.5 text-xs font-bold disabled:opacity-60"
                        style={SPARK_ACTIVE_STYLE}
                        data-testid="class-arrived"
                        onClick={() =>
                          ownCheckIn(booking, marked[booking.id]) ? setUndoing(booking.id) : void setArrived(booking, false)
                        }
                      >
                        ✓ {t("arrived")}
                      </button>
                    ) : (
                      <span
                        className="shrink-0 rounded-full px-3 py-1.5 text-xs font-bold"
                        style={SPARK_ACTIVE_STYLE}
                        data-testid="class-arrived"
                      >
                        ✓ {t("arrived")}
                      </span>
                    )
                  ) : attendance ? (
                    <span className="shrink-0 text-xs font-semibold" style={{ color: "var(--muted)" }}>
                      <SemanticLabel value={attendance} />
                    </span>
                  ) : canMark ? (
                    <button
                      type="button"
                      disabled={busy === booking.id}
                      aria-label={t("markArrived", { name: label })}
                      className="min-h-10 shrink-0 rounded-full px-3.5 text-xs font-bold disabled:opacity-60"
                      style={{ border: "1px solid var(--border-strong)", color: "var(--text)", background: "var(--panel)" }}
                      onClick={() => void setArrived(booking, true)}
                    >
                      {t("arrivedQuestion")}
                    </button>
                  ) : null}
                </li>
              );
            })}
          </ul>
            </div>
          ))
        )}
      </div>

      {canAdd ? (
        <button
          type="button"
          className="mt-3 inline-flex min-h-11 items-center gap-1.5 rounded-full px-4 text-sm font-bold"
          style={SPARK_CREATE_STYLE}
          onClick={() => setAdding(true)}
          data-testid="class-roster-add"
        >
          <span aria-hidden="true">+</span>
          {tWait("addPerson")}
        </button>
      ) : null}

      {adding ? (
        <AddToClassDialog
          slot={slot}
          accessToken={accessToken}
          onClose={() => setAdding(false)}
          onAdded={() => onChanged?.()}
        />
      ) : null}

      {cancelling ? (
        <CancelBookingDialog
          booking={cancelling}
          name={personLabel(cancelling)}
          accessToken={accessToken}
          timeZone={timeZone}
          onClose={() => setCancelling(null)}
          onCancelled={() => onChanged?.()}
        />
      ) : null}

      {waitlist.length > 0 ? (
        <div className="mt-5">
          <h4 className="text-sm font-semibold" style={{ color: "var(--text)" }}>
            {i18n("admRosterWaitlist", { count: waitlist.length })}
          </h4>
          <p className="mt-1 text-xs" style={{ color: "var(--dim)" }}>
            {i18n("admRosterWaitlistHint")}
          </p>
          <ol className="mt-2 space-y-2">
            {waitlist.map((booking, index) => (
              <li
                className="flex items-center gap-3 rounded-2xl px-4 py-2.5 text-sm"
                key={booking.id}
                style={{ background: "var(--panel-muted)" }}
              >
                <span className="w-5 text-center font-semibold tabular-nums" style={{ color: "var(--dim)" }}>
                  {booking.waitlist_position ?? index + 1}
                </span>
                <span className="min-w-0 flex-1 truncate font-semibold" style={{ color: "var(--text)" }}>
                  {personLabel(booking)}
                </span>
                {badgeFor?.(booking)}
                {booking.waitlisted_by_staff ? (
                  <span
                    className="rounded-full px-2 py-0.5 text-[10px] font-semibold"
                    style={{ background: "var(--panel)", color: "var(--muted)", border: "1px solid var(--border)" }}
                  >
                    {tWait("byStaff")}
                  </span>
                ) : null}
                {(booking.waitlist_priority ?? 0) > 0 ? (
                  <span
                    className="rounded-full px-2 py-0.5 text-[10px] font-semibold uppercase tracking-wider"
                    style={{ background: "color-mix(in srgb, var(--primary) 12%, transparent)", color: "var(--primary)" }}
                  >
                    {i18n("admRosterPriority")}
                  </span>
                ) : null}
              </li>
            ))}
          </ol>
        </div>
      ) : null}

      {offeredVersions.length > 0 ? (
        <div className="mt-5" data-testid="class-roster-offered-variations">
          <p className="text-xs font-semibold" style={{ color: "var(--dim)" }}>
            {tWods("variationOfferedTitle")}
          </p>
          <ul className="mt-2 space-y-2">
            {offeredVersions.map((version) => {
              const name = version.user_nickname ?? version.user_id;
              return (
                <li key={version.assignment_id} className="rounded-2xl px-4 py-2 text-sm" style={{ background: "var(--panel-muted)" }}>
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <span className="font-semibold" style={{ color: "var(--text)" }}>
                      {name}
                    </span>
                    <span className="flex items-center gap-2">
                      <span className="truncate" style={{ color: "var(--muted)" }}>
                        {version.workout_title}
                      </span>
                      {onVariation ? (
                        <MoreMenu label={tWods("personMenu", { name })} items={variantItems(version.user_id, name, version)} />
                      ) : null}
                    </span>
                  </div>
                  {staleNotice(version.user_id, name, version)}
                </li>
              );
            })}
          </ul>
        </div>
      ) : null}
    </section>
  );
}

type LocalMark = { status: string | null; over: string | null } | undefined;

// The server's mark stands unless this screen changed it since.
function serverMarkStands(booking: ScheduleBooking, local: LocalMark) {
  return !local || local.over !== (booking.attendance_status ?? null);
}

/** ADR-850: the member checked themselves in (the app or a code), not the staff. */
function ownCheckIn(booking: ScheduleBooking, local: LocalMark) {
  return serverMarkStands(booking, local) && (booking.attendance_source === "self" || booking.attendance_source === "scan");
}

/** ADR-850 (ANR pick 11A): under the name, how and when the person was marked. */
function MarkedBy({ booking, marked, timeZone }: { booking: ScheduleBooking; marked: LocalMark; timeZone: string | null }) {
  const t = useTranslations("ClassMoments");
  const locale = useLocale();
  if (!serverMarkStands(booking, marked) || !booking.attendance_source) return null;
  const time = booking.attendance_marked_at ? zonedText(booking.attendance_marked_at, timeZone, locale, "time") : null;
  const how = t(`markedBy.${booking.attendance_source}`);
  return (
    <p className="mt-0.5 text-xs" style={{ color: "var(--muted)" }} data-testid="class-arrived-how">
      {time ? `${how} · ${time}` : how}
    </p>
  );
}
