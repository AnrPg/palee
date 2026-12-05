"use client";

import { useEffect, useRef, useState } from "react";
import { useSearchParams } from "next/navigation";
import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { fetchJournalSummary, JOURNAL_SUMMARY_KEY } from "@/api/journal-nudges";
import { ComposeSheet } from "@/components/community/ComposeSheet";
import { useMyClubs } from "@/components/community/use-community";
import { QuickJournalEntry } from "@/components/journal-promo/QuickJournalEntry";
import { FlameIcon } from "@/components/motion/CelebrationLayer";
import { useMilestoneCelebration } from "@/components/motion/use-milestone-celebration";
import { useSession } from "@/components/session-provider";
import { Dialog } from "@/components/ui/Dialog";
import { formatDay } from "@/components/client/format";
import { useUiLocale } from "@/i18n/use-ui-locale";

/**
 * ADR-1000 at the top of the Journal: the weekly streak (3 entries a week,
 * one «πάσο» a month), «Η εβδομάδα σου» shareable in one tap, and what the
 * member wrote a month and a year ago. `?write=1` (a reminder's link) opens
 * a quick entry; `?recap=week` (Sunday's recap) brings the week into view.
 */
export function JournalSummaryCard() {
  const t = useTranslations("JournalPromo");
  const locale = useUiLocale();
  const { tokens, currentUser } = useSession();
  const token = tokens?.access_token ?? null;
  const params = useSearchParams();
  const clubs = useMyClubs();
  const [sharing, setSharing] = useState(false);
  const [writingChoice, setWriting] = useState<boolean | null>(null);
  const writing = writingChoice ?? params?.get("write") === "1";
  const weekRef = useRef<HTMLDivElement>(null);
  const summary = useQuery({
    queryKey: [...JOURNAL_SUMMARY_KEY, currentUser?.id],
    enabled: Boolean(token),
    queryFn: () => fetchJournalSummary(token!),
    staleTime: 5 * 60_000,
  });

  useEffect(() => {
    if (params?.get("recap") === "week" && summary.data) weekRef.current?.scrollIntoView({ block: "center" });
  }, [params, summary.data]);

  const data = summary.data;
  // Palee motion: a longer streak gets the flame, a reached weekly goal the
  // fireworks, once per device (ANR 2026-12-05).
  const userId = currentUser?.id ?? null;
  const goalReached = data ? (data.streak.this_week >= data.streak.goal ? 1 : 0) : null;
  useMilestoneCelebration(userId && data ? ["journal-streak", userId].join(":") : null, data?.streak.weeks, () => ({
    kind: "streak",
    weeks: data?.streak.weeks ?? 0,
    label: t("summary.weeks", { count: data?.streak.weeks ?? 0 }),
  }));
  useMilestoneCelebration(userId && data ? ["journal-goal", userId, data.week.starts_on].join(":") : null, goalReached, () => ({
    kind: "weeklyGoal",
  }));
  if (!data) return null;
  const { streak, week, memories } = data;

  return (
    <section
      aria-label={t("summary.label")}
      className="flex flex-col gap-3 rounded-3xl p-4"
      style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
      data-testid="journal-summary"
    >
      <div className="flex items-start justify-between gap-3">
        <div>
          <p className="text-xs font-bold uppercase tracking-[0.16em]" style={{ color: "var(--primary)" }}>{t("summary.streak")}</p>
          <p className="mt-1 flex items-center gap-1.5 text-lg font-bold" style={{ color: "var(--text)" }}>
            {streak.weeks > 0 ? <FlameIcon className="motion-flame h-6 w-5 shrink-0" /> : null}
            <span data-testid="journal-streak">{t("summary.weeks", { count: streak.weeks })}</span>
          </p>
          <p className="text-xs" style={{ color: "var(--muted)" }}>
            {streak.pass_available ? t("summary.passLeft") : t("summary.passUsed")}
          </p>
        </div>
        <div className="text-end">
          <div className="flex justify-end gap-1" aria-hidden="true">
            {Array.from({ length: streak.goal }, (_, index) => (
              <span
                key={index}
                className="motion-pop h-3 w-3 rounded-full"
                style={{ background: index < streak.this_week ? "var(--primary)" : "var(--border)", animationDelay: `${index * 90}ms` }}
              />
            ))}
          </div>
          <p className="mt-1 text-xs" style={{ color: "var(--muted)" }}>
            {t("summary.thisWeek", { count: Math.min(streak.this_week, streak.goal), goal: streak.goal })}
          </p>
        </div>
      </div>

      <div ref={weekRef} className="rounded-2xl p-3" style={{ background: "var(--panel-muted)" }} data-testid="journal-week">
        <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>{t("summary.week")}</p>
        <dl className="mt-2 grid grid-cols-4 gap-2 text-center">
          {(
            [
              ["entries", week.entries],
              ["workouts", week.workouts],
              ["prs", week.prs],
              ["posts", week.posts],
            ] as const
          ).map(([key, value]) => (
            <div key={key}>
              <dd className="text-lg font-bold" style={{ color: "var(--text)" }}>{value}</dd>
              <dt className="text-[11px]" style={{ color: "var(--muted)" }}>{t(`summary.stat.${key}`)}</dt>
            </div>
          ))}
        </dl>
        {week.entries + week.workouts > 0 ? (
          <button
            type="button"
            onClick={() => setSharing(true)}
            className="mt-3 min-h-10 w-full rounded-2xl text-sm font-semibold"
            style={{ border: "1px solid var(--primary)", color: "var(--text)" }}
          >
            {t("summary.shareWeek")}
          </button>
        ) : null}
      </div>

      {memories.map((memory) => (
        <article key={memory.ago} className="rounded-2xl p-3" style={{ border: "1px dashed var(--border)" }} data-testid="journal-memory">
          <p className="text-xs font-semibold" style={{ color: "var(--dim)" }}>
            {t(`summary.memory.${memory.ago}`)} · {formatDay(memory.date, locale)}
          </p>
          <p className="mt-1 line-clamp-3 text-sm" style={{ color: "var(--text-soft)" }}>{memory.note.body}</p>
        </article>
      ))}

      {sharing ? (
        <ComposeSheet
          clubs={clubs.data ?? []}
          initialBody={t("summary.shareText", { workouts: week.workouts, entries: week.entries, prs: week.prs })}
          onClose={() => setSharing(false)}
        />
      ) : null}
      {writing ? (
        <Dialog onClose={() => setWriting(false)} title={t("tour.title")} size="md">
          <QuickJournalEntry question={t("card.day.day_feel")} hint={t("card.day.hint")} onSaved={() => setWriting(false)} />
        </Dialog>
      ) : null}
    </section>
  );
}
