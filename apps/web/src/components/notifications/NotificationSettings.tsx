"use client";

import { Fragment } from "react";
import Link from "next/link";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import {
  fetchNotificationPreferences,
  notificationPreferencesKey,
  updateNotificationPreference,
  type NotificationCategory,
  type NotificationChannel,
  type NotificationPreference,
  type NotificationPreferenceList,
} from "@/api/notifications";
import { CollapsibleSection } from "@/components/profile/CollapsibleSection";
import { applyChange, emailSwitch } from "@/components/notifications/notification-preferences";
import { NotificationCleanup } from "@/components/notifications/NotificationCleanup";
import { PushDeviceCard } from "@/components/notifications/PushDeviceCard";
import { useSession } from "@/components/session-provider";
import { usePushNotifications } from "@/hooks/usePushNotifications";
import { useOrganizationMemberships } from "@/lib/membership-role";
import { hasStaffRole } from "@/lib/role-navigation";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { JournalReminderFrequency } from "@/components/journal-promo/JournalReminderFrequency";

// The columns; the booking email (ADR-392) is its own switch under its row.
const CHANNELS: NotificationChannel[] = ["in_app", "push"];
// One width for a column's head and its switches, so they stay aligned.
const COLUMN = "flex w-16 shrink-0 justify-center";
// ADR-850: the 5′-before and the «Πώς πήγε;» after a class, grouped.
const CLASS_MOMENTS: ReadonlyArray<NotificationCategory | undefined> = ["class_before", "class_after"];

/**
 * Εγώ › Ρυθμίσεις › Ειδοποιήσεις (ADR-199): push on this device, then one row
 * per category with a switch per channel. Account and payments are locked on;
 * the box-staff row shows only to staff. Per-club levels stay in Τα box και
 * τα clubs μου, linked from the clubs row. Last, «Διαγραφή ειδοποιήσεων»
 * (ADR-460).
 */
export function NotificationSettings() {
  const t = useTranslations("NotificationSettings");
  const { tokens, currentUser } = useSession();
  const token = tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  const push = usePushNotifications(token);
  const memberships = useOrganizationMemberships();
  const isStaff = (Array.isArray(memberships.data) ? memberships.data : []).some(hasStaffRole);
  const key = notificationPreferencesKey(currentUser?.id);

  const preferences = useQuery({
    queryKey: key,
    enabled: Boolean(token),
    queryFn: () => fetchNotificationPreferences(token!),
  });

  const save = useMutation({
    mutationFn: ({ category, change }: { category: NotificationCategory; change: Partial<Record<NotificationChannel, boolean>> }) =>
      updateNotificationPreference(token!, category, change),
    onMutate: async ({ category, change }) => {
      await queryClient.cancelQueries({ queryKey: key });
      const previous = queryClient.getQueryData<NotificationPreferenceList>(key);
      queryClient.setQueryData<NotificationPreferenceList>(key, (current) =>
        current
          ? {
              preferences: current.preferences.map((row) =>
                row.category === category ? { ...row, channels: applyChange(row.channels, change) } : row,
              ),
            }
          : current,
      );
      return { previous };
    },
    onError: (_error, _change, context) => {
      if (context?.previous) queryClient.setQueryData(key, context.previous);
    },
    onSuccess: (result) => queryClient.setQueryData(key, result),
  });

  const rows = (preferences.data?.preferences ?? []).filter((row) => row.audience !== "staff" || isStaff);

  return (
    <CollapsibleSection id="notifications" title={t("title")} description={t("description")} defaultOpen>
      <div className="space-y-5">
        {push.supported ? <PushDeviceCard push={push} isAdmin={currentUser?.role === "admin"} /> : null}

        {preferences.isPending ? (
          <p className="text-sm" style={{ color: "var(--dim)" }}>{t("loading")}</p>
        ) : preferences.isError ? (
          <p className="text-sm font-semibold" style={{ color: "var(--danger)" }}>{t("loadError")}</p>
        ) : (
          <div role="group" aria-label={t("title")} data-testid="notification-categories">
            {/* ANR 2026-11-04: what each column means, in plain words. */}
            <dl
              className="mb-3 grid gap-2 rounded-2xl px-3 py-2.5 text-xs leading-5"
              style={{ background: "var(--panel-muted)", border: "1px solid var(--border)" }}
              data-testid="notification-channel-help"
            >
              {CHANNELS.map((channel) => (
                <div key={channel}>
                  <dt className="inline font-semibold" style={{ color: "var(--text)" }}>{t(`channel.${channel}`)}: </dt>
                  <dd className="inline" style={{ color: "var(--muted)" }}>{t(`channelHelp.${channel}`)}</dd>
                </div>
              ))}
            </dl>
            {/* Column heads wrap by word inside the switch's own column, never past it. */}
            <div className="flex justify-end gap-1 pb-2 text-[11px] font-semibold leading-tight" style={{ color: "var(--dim)" }} data-testid="notification-channel-heads">
              {CHANNELS.map((channel) => (
                <span key={channel} className={`${COLUMN} text-center [overflow-wrap:anywhere]`}>{t(`channel.${channel}`)}</span>
              ))}
            </div>
            {rows.map((row, index) => (
              <Fragment key={row.category}>
                {/* ADR-850 (ANR pick 10A): «Πριν & μετά το τμήμα», two switches under one heading. */}
                {CLASS_MOMENTS.includes(row.category) && !CLASS_MOMENTS.includes(rows[index - 1]?.category) ? (
                  <p
                    className="pt-3 text-xs font-bold uppercase tracking-[0.16em]"
                    style={{ color: "var(--dim)", borderTop: "1px solid var(--border)" }}
                    data-testid="notification-class-moments"
                  >
                    {t("classMoments")}
                  </p>
                ) : null}
                <CategoryRow
                  row={row}
                  pending={save.isPending}
                  onChange={(channel, on) =>
                    save.mutate({ category: row.category, change: { [channel]: on } as Partial<Record<NotificationChannel, boolean>> })
                  }
                />
              </Fragment>
            ))}
          </div>
        )}

        {save.isError ? (
          <ErrorNotice>{t("saveError")}</ErrorNotice>
        ) : null}

        {/* ADR-460: «Διαγραφή ειδοποιήσεων». */}
        {preferences.data ? <NotificationCleanup categories={rows.map((row) => row.category)} /> : null}
      </div>
    </CollapsibleSection>
  );
}

function CategoryRow({
  row,
  pending,
  onChange,
}: {
  row: NotificationPreference;
  pending: boolean;
  onChange: (channel: NotificationChannel, on: boolean) => void;
}) {
  const t = useTranslations("NotificationSettings");
  const title = t(`category.${row.category}.title`);
  const email = emailSwitch(row);

  return (
    <div data-category={row.category} style={{ borderTop: "1px solid var(--border)" }}>
      <div className="flex items-center justify-between gap-3 py-3">
        <div className="min-w-0">
          <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>{title}</p>
          <p className="mt-0.5 text-xs leading-5" style={{ color: "var(--muted)" }}>
            {t(`category.${row.category}.hint`)}
            {row.category === "community" ? (
              <>
                {" "}
                <Link href="/me/clubs" className="font-semibold underline" style={{ color: "var(--text-soft)" }}>
                  {t("perClub")}
                </Link>
              </>
            ) : null}
          </p>
        </div>
        {row.locked ? (
          <span className="shrink-0 rounded-full px-3 py-1 text-xs font-semibold" style={{ background: "var(--panel-muted)", color: "var(--muted)", border: "1px solid var(--border)" }}>
            {t("locked")}
          </span>
        ) : (
          <div className="flex shrink-0 gap-1">
            {CHANNELS.map((channel) => {
              const offered = channel in row.channels;
              const on = Boolean(row.channels[channel]);
              const needsBell = channel === "push" && row.channels.in_app === false;
              return offered ? (
                <span key={channel} className={COLUMN}>
                  <Switch
                    on={on}
                    disabled={pending || needsBell}
                    label={`${title} · ${t(`channel.${channel}`)}`}
                    onChange={(next) => onChange(channel, next)}
                  />
                </span>
              ) : (
                <span key={channel} className={COLUMN} aria-hidden="true" />
              );
            })}
          </div>
        )}
      </div>
      {row.category === "journal_reminders" ? <JournalReminderFrequency /> : null}
      {email ? (
        // ADR-392: «Email κράτησης με ημερολόγιο», one switch, on by default.
        <div className="flex items-center justify-between gap-3 pb-3 ps-3" data-testid="booking-email-switch">
          <div className="min-w-0">
            <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>{t("bookingEmail.title")}</p>
            <p className="mt-0.5 text-xs leading-5" style={{ color: "var(--muted)" }}>{t("bookingEmail.hint")}</p>
          </div>
          <span className={COLUMN}>
            <Switch
              on={email.on}
              disabled={pending}
              label={t("bookingEmail.title")}
              onChange={(next) => onChange("email", next)}
            />
          </span>
        </div>
      ) : null}
    </div>
  );
}

function Switch({ on, disabled, label, onChange }: { on: boolean; disabled: boolean; label: string; onChange: (on: boolean) => void }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={on}
      aria-label={label}
      disabled={disabled}
      onClick={() => onChange(!on)}
      className="hit-area relative h-7 w-12 shrink-0 rounded-full disabled:opacity-50"
      style={{ background: on ? "var(--primary)" : "var(--panel-raised)", border: "1px solid var(--border)" }}
    >
      <span
        aria-hidden="true"
        className="absolute top-0.5 h-5 w-5 rounded-full transition-all"
        style={{ background: on ? "var(--bg)" : "var(--text)", insetInlineStart: on ? "1.5rem" : "0.2rem" }}
      />
    </button>
  );
}
