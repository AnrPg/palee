"use client";

import { useState, type ReactNode } from "react";
import { useInfiniteQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { useFormatter, useLocale, useTranslations } from "next-intl";

import {
  annotateCravingUpdate,
  CRAVING_HISTORY_FILTERS,
  CRAVING_OUTCOMES,
  CRAVING_TRIGGERS,
  CRAVINGS_KEY,
  deleteCraving,
  fetchCravingHistory,
  giveCravingUpdate,
  logCraving,
  updateCraving,
  type Craving,
  type CravingHistoryFilter,
  type CravingOutcome,
  type CravingSummary,
  type CravingTrigger,
} from "@/api/wellness";
import { SUPPORT_REQUESTS_KEY } from "@/api/buddies";
import { activeBuddies, recipientNames } from "@/components/buddy/buddy-model";
import { useBuddies } from "@/components/buddy/use-buddies";
import { useSession } from "@/components/session-provider";
import { FunnelIcon } from "@/components/ui/FunnelIcon";
import { useUiTranslations } from "@/i18n/ui";
import { withClock } from "@/lib/clock";

import { wellnessErrorMessage } from "./wellness-errors";
import { addDays, cravingsByDay, cravingSummaryWindow, localDate, openCraving, pendingFollowUp } from "./wellness-model";
import { ErrorLine, Pills, PrimaryButton, QuietButton, SheetSection, WellnessSheet } from "./WellnessSheet";

/*
 * Λιγούρα (ADR-159 §3, ADR-970, cravings mockup 2026-12-02). A new craving,
 * an existing one and «Πώς πήγε;» are three different screens:
 * - «Νέα λιγούρα»: the full form, saved with «Κατέγραψε».
 * - The craving's card: what was logged and its timeline, with «Δώσε
 *   ενημέρωση» while open and «Διόρθωσε στοιχεία» for what was logged.
 * - «Πώς πήγε;»: one tap records how it went; a line can follow.
 * «Ιστορικό λιγούρας» lists every craving, newest first, with a filter.
 */

function useErrorText() {
  const t = useTranslations("MemberApp.wellness");
  const ui = useUiTranslations();
  return (error: unknown) => wellnessErrorMessage(error, (key) => t(key), ui);
}

const OUTCOME_COLOR: Record<CravingOutcome, { background: string; color: string }> = {
  ongoing: { background: "color-mix(in srgb, var(--warning) 16%, var(--panel))", color: "var(--warning)" },
  resisted: { background: "color-mix(in srgb, var(--success) 16%, var(--panel))", color: "var(--success)" },
  ate_off_plan: { background: "var(--panel-muted)", color: "var(--muted)" },
};

function outcomeOf(craving: Craving): CravingOutcome {
  return craving.outcome ?? "ongoing";
}

export function OutcomeBadge({ outcome }: { outcome: CravingOutcome }) {
  const t = useTranslations("MemberApp.wellness");
  return (
    <span
      className="shrink-0 whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-bold"
      style={OUTCOME_COLOR[outcome]}
      data-testid="craving-outcome"
    >
      {t(`outcome.${outcome}`)}
    </span>
  );
}

/** «Σήμερα», «Χθες» or the weekday and date of a local day. */
function useDayLabel() {
  const t = useTranslations("MemberApp.wellness");
  const format = useFormatter();
  const today = localDate(new Date());
  return (day: string) =>
    day === today
      ? t("today")
      : day === addDays(today, -1)
        ? t("yesterday")
        : format.dateTime(new Date(`${day}T12:00:00`), { weekday: "long", day: "numeric", month: "short" });
}

/** «14:20», on the 24-hour clock in Greek. */
function useClock() {
  const format = useFormatter();
  const locale = useLocale();
  return (instant: string) => format.dateTime(new Date(instant), withClock(locale, { hour: "2-digit", minute: "2-digit" }));
}

/** «Καταγράφηκε σήμερα 14:20». */
function useLoggedAt() {
  const t = useTranslations("MemberApp.wellness");
  const dayLabel = useDayLabel();
  const clock = useClock();
  return (craving: Craving) => t("craving.loggedAt", { day: dayLabel(craving.occurred_on), time: clock(craving.occurred_at) });
}

/** One craving as a row: intensity, time and causes, its line, and how it went or «Δώσε ενημέρωση». */
export function CravingRow({
  craving,
  onOpen,
  onUpdate,
}: {
  craving: Craving;
  onOpen: (craving: Craving) => void;
  onUpdate: (craving: Craving) => void;
}) {
  const t = useTranslations("MemberApp.wellness");
  const clock = useClock();
  const open = openCraving(craving);
  const causes = craving.triggers.map((trigger) => t(`trigger.${trigger}`)).join(", ");
  return (
    <li className="flex items-center gap-3 rounded-2xl p-2.5" style={{ background: "var(--panel-raised)" }} data-testid="craving-row">
      <button
        type="button"
        onClick={() => onOpen(craving)}
        className="flex min-h-11 min-w-0 flex-1 items-center gap-3 text-start"
        aria-label={t("craving.openOne", { time: clock(craving.occurred_at), intensity: craving.intensity })}
      >
        <span
          aria-hidden="true"
          className="grid h-10 w-10 shrink-0 place-items-center rounded-xl text-sm font-extrabold"
          style={{ background: "color-mix(in srgb, var(--series-5) 18%, var(--panel))", color: "var(--series-5)" }}
        >
          {craving.intensity}
        </span>
        <span className="min-w-0 flex-1">
          <span className="block truncate text-sm font-bold" style={{ color: "var(--text)" }}>
            {causes ? `${clock(craving.occurred_at)} · ${causes}` : clock(craving.occurred_at)}
          </span>
          {craving.note ? (
            <span className="block truncate text-xs" style={{ color: "var(--muted)" }}>
              «{craving.note}»
            </span>
          ) : null}
        </span>
      </button>
      {open ? (
        <button
          type="button"
          onClick={() => onUpdate(craving)}
          className="min-h-9 shrink-0 rounded-full px-3 text-xs font-bold"
          style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
        >
          {t("craving.giveUpdate")}
        </button>
      ) : (
        <OutcomeBadge outcome={outcomeOf(craving)} />
      )}
    </li>
  );
}

/** «Χρειάζομαι στήριξη»: a switch, or the note that it was sent. */
function SupportSwitch({
  craving,
  on,
  onToggle,
}: {
  craving: Craving | null;
  on: boolean;
  onToggle: () => void;
}) {
  const t = useTranslations("MemberApp.wellness");
  const tBuddy = useTranslations("Buddy");
  const buddies = useBuddies();
  const recipients = activeBuddies(buddies.data);
  const sent = Boolean(craving?.support_requested_at);
  return (
    <div
      className="flex items-center justify-between gap-3 rounded-2xl p-4"
      style={{ background: "color-mix(in srgb, var(--primary) 8%, var(--panel))", border: "1px solid var(--border)" }}
    >
      <span className="min-w-0">
        <span className="block text-sm font-bold" style={{ color: "var(--text)" }}>{t("craving.support")}</span>
        <span className="block text-xs" style={{ color: "var(--dim)" }} data-testid="craving-support-recipients">
          {sent
            ? tBuddy("cravingSupportSent")
            : recipients.length > 0
              ? tBuddy("cravingGoesTo", { names: recipientNames(recipients, tBuddy("someone")) })
              : t("craving.supportNoBuddy")}
        </span>
      </span>
      <button
        type="button"
        role="switch"
        aria-checked={on || sent}
        aria-label={t("craving.support")}
        disabled={sent}
        onClick={onToggle}
        className="hit-area relative h-7 w-12 shrink-0 rounded-full disabled:opacity-60"
        style={{ background: on || sent ? "var(--primary)" : "var(--panel-raised)", border: "1px solid var(--border)" }}
      >
        <span
          className="absolute top-0.5 h-5 w-5 rounded-full transition-all"
          style={{ background: "var(--bg)", insetInlineStart: on || sent ? "1.5rem" : "0.2rem" }}
        />
      </button>
    </div>
  );
}

/** «Δοκίμασε τώρα»: three things to try, a glass counted with one tap. */
function TryNow({ onWater }: { onWater: (() => void) | null }) {
  const t = useTranslations("MemberApp.wellness");
  const [watered, setWatered] = useState(false);
  return (
    <div className="rounded-2xl p-4" style={{ background: "var(--panel-raised)" }}>
      <p className="mb-2 text-xs font-semibold uppercase tracking-[0.18em]" style={{ color: "var(--dim)" }}>
        {t("craving.tryNow")}
      </p>
      <ul className="flex flex-col gap-2 text-sm" style={{ color: "var(--text)" }}>
        <li className="flex items-center justify-between gap-2">
          {t("craving.tryWater")}
          {onWater ? (
            <button
              type="button"
              disabled={watered}
              onClick={() => {
                onWater();
                setWatered(true);
              }}
              className="rounded-full px-3 py-1 text-xs font-bold disabled:opacity-60"
              style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
            >
              {watered ? t("craving.waterCounted") : t("water.add")}
            </button>
          ) : null}
        </li>
        <li>{t("craving.tryWalk")}</li>
        <li>{t("craving.tryWait")}</li>
      </ul>
    </div>
  );
}

/**
 * «Νέα λιγούρα» (board 14, Q6 B): support on top, how strong, what caused it,
 * what happened (starts on «Ακόμα την έχω»), an optional line, three things
 * to try. «Διόρθωση λιγούρας» (`craving` given) keeps only what was logged:
 * how it went changes with «Δώσε ενημέρωση».
 */
export function CravingFormSheet({
  craving,
  onClose,
  onSaved,
  onWater,
}: {
  craving: Craving | null;
  onClose: () => void;
  onSaved: (craving: Craving) => void;
  onWater: (() => void) | null;
}) {
  const t = useTranslations("MemberApp.wellness");
  const errorText = useErrorText();
  const loggedAt = useLoggedAt();
  const { tokens } = useSession();
  const queryClient = useQueryClient();
  const fixing = Boolean(craving);
  const [support, setSupport] = useState(false);
  const [intensity, setIntensity] = useState(craving?.intensity ?? 6);
  const [triggers, setTriggers] = useState<CravingTrigger[]>(craving?.triggers ?? []);
  const [outcome, setOutcome] = useState<CravingOutcome>("ongoing");
  const [note, setNote] = useState(craving?.note ?? "");

  const save = useMutation({
    mutationFn: async () => {
      const token = tokens!.access_token;
      if (craving) return updateCraving(token, craving.id, { intensity, triggers, note: note.trim() || null });
      return logCraving(token, {
        intensity,
        triggers,
        outcome,
        note: note.trim() || null,
        ...(support ? { support_requested: true } : {}),
      });
    },
    onSuccess: (saved) => {
      // ADR-160: the request the server sent shows on Ευεξία with its status.
      if (support) void queryClient.invalidateQueries({ queryKey: SUPPORT_REQUESTS_KEY });
      onSaved(saved);
    },
  });

  return (
    <WellnessSheet
      title={fixing ? t("craving.fixTitle") : t("craving.newTitle")}
      subtitle={craving ? loggedAt(craving) : null}
      onClose={onClose}
    >
      {fixing ? null : <SupportSwitch craving={null} on={support} onToggle={() => setSupport(!support)} />}
      <SheetSection label={t("craving.intensity")}>
        <Pills options={[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]} selected={[intensity]} label={String} onToggle={setIntensity} />
      </SheetSection>
      <SheetSection label={t("craving.trigger")}>
        <Pills
          options={CRAVING_TRIGGERS}
          selected={triggers}
          label={(value) => t(`trigger.${value}`)}
          onToggle={(value) =>
            setTriggers((current) => (current.includes(value) ? current.filter((item) => item !== value) : [...current, value]))
          }
        />
      </SheetSection>
      {fixing ? null : (
        <SheetSection label={t("craving.outcome")}>
          <div className="flex flex-col gap-2" role="radiogroup" aria-label={t("craving.outcome")}>
            {CRAVING_OUTCOMES.map((value) => (
              <button
                key={value}
                type="button"
                role="radio"
                aria-checked={outcome === value}
                onClick={() => setOutcome(value)}
                className="flex min-h-11 items-center gap-3 rounded-2xl px-4 text-start text-sm font-semibold"
                style={{ border: `1px solid ${outcome === value ? "var(--primary)" : "var(--border)"}`, color: "var(--text)" }}
              >
                <span
                  aria-hidden="true"
                  className="h-4 w-4 rounded-full"
                  style={{ border: "2px solid var(--primary)", background: outcome === value ? "var(--primary)" : "transparent" }}
                />
                {t(`outcome.${value}`)}
              </button>
            ))}
          </div>
        </SheetSection>
      )}
      <label className="flex flex-col gap-1 text-sm font-semibold" style={{ color: "var(--text)" }}>
        {t("craving.note")}
        <input
          value={note}
          maxLength={500}
          placeholder={t("craving.notePlaceholder")}
          onChange={(event) => setNote(event.target.value)}
          className="min-h-11 rounded-2xl px-4"
          style={{ background: "var(--panel-muted)", border: "1px solid var(--border)", color: "var(--text)" }}
        />
      </label>
      {fixing ? (
        <p className="text-xs" style={{ color: "var(--dim)" }}>{t("craving.fixHint")}</p>
      ) : (
        <>
          <TryNow onWater={onWater} />
          <p className="text-xs" style={{ color: "var(--dim)" }}>{t("craving.private")}</p>
        </>
      )}
      <ErrorLine message={errorText(save.error)} />
      <PrimaryButton disabled={save.isPending} onClick={() => save.mutate()}>
        {save.isPending ? t("saving") : fixing ? t("craving.saveChanges") : t("craving.logButton")}
      </PrimaryButton>
    </WellnessSheet>
  );
}

/**
 * The craving's card: what was logged, how it went over time, then «Δώσε
 * ενημέρωση» while open and «Διόρθωσε στοιχεία». Deleting sits behind «⋯».
 */
export function CravingDetailSheet({
  craving,
  onClose,
  onUpdate,
  onFix,
  onDeleted,
}: {
  craving: Craving;
  onClose: () => void;
  onUpdate: () => void;
  onFix: () => void;
  onDeleted: () => void;
}) {
  const t = useTranslations("MemberApp.wellness");
  const errorText = useErrorText();
  const loggedAt = useLoggedAt();
  const clock = useClock();
  const { tokens } = useSession();
  const [more, setMore] = useState(false);
  const open = openCraving(craving);
  const updates = craving.updates ?? [];
  const nextAsk = pendingFollowUp(craving, new Date());
  const remove = useMutation({
    mutationFn: async () => deleteCraving(tokens!.access_token, craving.id),
    onSuccess: onDeleted,
  });

  return (
    <WellnessSheet title={t("craving.title")} subtitle={loggedAt(craving)} onClose={onClose}>
      <div className="flex flex-col gap-3 rounded-2xl p-4" style={{ background: "var(--panel-raised)" }} data-testid="craving-card">
        <div className="flex items-center justify-between gap-2">
          <span className="text-base font-extrabold" style={{ color: "var(--text)" }}>
            {t("craving.intensityValue", { value: craving.intensity })}
          </span>
          <span className="flex items-center gap-2">
            <OutcomeBadge outcome={outcomeOf(craving)} />
            <button
              type="button"
              aria-expanded={more}
              aria-label={t("craving.more")}
              onClick={() => setMore(!more)}
              className="hit-area h-8 w-8 rounded-full text-lg leading-none"
              style={{ background: "var(--panel)", color: "var(--text)" }}
            >
              ⋯
            </button>
          </span>
        </div>
        <div
          className="h-2 overflow-hidden rounded-full"
          style={{ background: "var(--panel)" }}
          role="meter"
          aria-valuemin={1}
          aria-valuemax={10}
          aria-valuenow={craving.intensity}
          aria-label={t("craving.intensity")}
        >
          <span className="block h-full" style={{ width: `${craving.intensity * 10}%`, background: "var(--series-5)" }} />
        </div>
        {craving.triggers.length ? (
          <Fact label={t("craving.causedBy")}>
            <span className="flex flex-wrap gap-1.5">
              {craving.triggers.map((trigger) => (
                <span key={trigger} className="rounded-full px-2.5 py-0.5 text-xs font-semibold" style={{ background: "var(--panel)", color: "var(--text)" }}>
                  {t(`trigger.${trigger}`)}
                </span>
              ))}
            </span>
          </Fact>
        ) : null}
        {craving.note ? <Fact label={t("craving.wanted")}>«{craving.note}»</Fact> : null}
        {more ? (
          <QuietButton danger disabled={remove.isPending} onClick={() => remove.mutate()}>
            {t("craving.deleteCraving")}
          </QuietButton>
        ) : null}
      </div>

      <SheetSection label={t("craving.timeline")}>
        <ol className="flex flex-col gap-1.5 border-s-2 ps-3 text-sm" style={{ borderColor: "var(--border)", color: "var(--text)" }} data-testid="craving-timeline">
          <li>
            <b>{clock(craving.occurred_at)}</b> {t("craving.timelineLogged")}
          </li>
          {updates.map((update) => (
            <li key={update.id}>
              <b>{clock(update.at)}</b> {t(`outcome.${update.outcome}`)}
              {update.note ? <span style={{ color: "var(--muted)" }}> · «{update.note}»</span> : null}
            </li>
          ))}
          {nextAsk ? <li style={{ color: "var(--dim)" }}>{t("craving.askAt", { time: clock(nextAsk) })}</li> : null}
        </ol>
      </SheetSection>

      <ErrorLine message={errorText(remove.error)} />
      {open ? <PrimaryButton onClick={onUpdate}>{t("craving.giveUpdate")}</PrimaryButton> : (
        <p className="text-xs" style={{ color: "var(--dim)" }}>{t("craving.closedHint")}</p>
      )}
      <QuietButton onClick={onFix}>{t("craving.fix")}</QuietButton>
    </WellnessSheet>
  );
}

function Fact({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-1">
      <span className="text-xs font-semibold uppercase tracking-[0.14em]" style={{ color: "var(--dim)" }}>{label}</span>
      <span className="text-sm" style={{ color: "var(--text)" }}>{children}</span>
    </div>
  );
}

/**
 * «Πώς πήγε;» (ADR-970, ANR's pick B): the craving in one line, then three
 * large answers; one tap records it. After it, an optional line; «Ακόμα την
 * έχω» also offers what to try now and «Χρειάζομαι στήριξη».
 */
export function CravingUpdateSheet({
  craving,
  onClose,
  onChanged,
  onHistory,
  onWater,
}: {
  craving: Craving;
  onClose: () => void;
  onChanged: () => void;
  onHistory: () => void;
  onWater: (() => void) | null;
}) {
  const t = useTranslations("MemberApp.wellness");
  const errorText = useErrorText();
  const loggedAt = useLoggedAt();
  const format = useFormatter();
  const { tokens } = useSession();
  const queryClient = useQueryClient();
  const [saved, setSaved] = useState<Craving | null>(null);
  const [note, setNote] = useState("");
  const [noted, setNoted] = useState(false);

  const give = useMutation({
    mutationFn: async (outcome: CravingOutcome) => giveCravingUpdate(tokens!.access_token, craving.id, { outcome }),
    onSuccess: (updated) => {
      setSaved(updated);
      onChanged();
    },
  });

  const lastUpdate = saved?.updates?.[saved.updates.length - 1] ?? null;
  const annotate = useMutation({
    mutationFn: async () => annotateCravingUpdate(tokens!.access_token, craving.id, lastUpdate!.id, note.trim() || null),
    onSuccess: (updated) => {
      setSaved(updated);
      setNoted(true);
      onChanged();
    },
  });

  const support = useMutation({
    mutationFn: async () => updateCraving(tokens!.access_token, craving.id, { support_requested: true }),
    onSuccess: (updated) => {
      setSaved(updated);
      void queryClient.invalidateQueries({ queryKey: SUPPORT_REQUESTS_KEY });
      onChanged();
    },
  });

  const causes = craving.triggers.map((trigger) => t(`trigger.${trigger}`)).join(", ");
  const summary = (
    <div className="rounded-2xl p-3 text-sm" style={{ background: "var(--panel-raised)", color: "var(--text)" }} data-testid="craving-summary">
      <b>{loggedAt(craving)}</b>
      {" · "}
      {format.relativeTime(new Date(craving.occurred_at), new Date())}
      <br />
      {t("craving.intensityValue", { value: craving.intensity })}
      {causes ? ` · ${causes}` : null}
      {craving.note ? <span className="block" style={{ color: "var(--muted)" }}>«{craving.note}»</span> : null}
    </div>
  );

  if (!saved) {
    return (
      <WellnessSheet title={t("craving.howDidItGo")} subtitle={t("craving.updateSubtitle")} onClose={onClose}>
        {summary}
        <SheetSection label={t("craving.tapOne")}>
          <div className="flex flex-col gap-2">
            {CRAVING_OUTCOMES.map((outcome) => (
              <button
                key={outcome}
                type="button"
                disabled={give.isPending}
                onClick={() => give.mutate(outcome)}
                className="flex min-h-14 items-center rounded-2xl px-4 text-start text-base font-bold disabled:opacity-60"
                style={{ border: "1px solid var(--border)", background: "var(--panel)", color: "var(--text)" }}
              >
                {t(`outcome.${outcome}`)}
              </button>
            ))}
          </div>
        </SheetSection>
        <ErrorLine message={errorText(give.error)} />
      </WellnessSheet>
    );
  }

  const outcome = outcomeOf(saved);
  const askedAgain = outcome === "ongoing" && pendingFollowUp(saved, new Date());
  const done =
    outcome === "resisted"
      ? t("craving.doneResisted")
      : outcome === "ate_off_plan"
        ? t("craving.doneAteOffPlan")
        : askedAgain
          ? t("craving.doneOngoing")
          : t("craving.doneOngoingLast");

  return (
    <WellnessSheet title={t("craving.updated")} subtitle={done} onClose={onClose}>
      <div role="status" className="flex items-center gap-3 rounded-2xl p-3" style={{ background: "color-mix(in srgb, var(--success) 12%, var(--panel))" }}>
        <span aria-hidden="true" className="grid h-9 w-9 place-items-center rounded-full text-lg" style={{ background: "var(--panel)", color: "var(--success)" }}>
          ✓
        </span>
        <span className="text-sm font-bold" style={{ color: "var(--text)" }}>{t(`outcome.${outcome}`)}</span>
      </div>
      {outcome === "ongoing" ? (
        <>
          <TryNow onWater={onWater} />
          <SupportSwitch craving={saved} on={support.isPending} onToggle={() => support.mutate()} />
        </>
      ) : null}
      {noted ? (
        <p role="status" className="text-sm" style={{ color: "var(--muted)" }}>{t("craving.noteSaved")}</p>
      ) : (
        <label className="flex flex-col gap-1 text-sm font-semibold" style={{ color: "var(--text)" }}>
          {t("craving.addNote")}
          <span className="flex gap-2">
            <input
              value={note}
              maxLength={500}
              placeholder={t("craving.addNotePlaceholder")}
              onChange={(event) => setNote(event.target.value)}
              className="min-h-11 min-w-0 flex-1 rounded-2xl px-4"
              style={{ background: "var(--panel-muted)", border: "1px solid var(--border)", color: "var(--text)" }}
            />
            <button
              type="button"
              disabled={!note.trim() || annotate.isPending || !lastUpdate}
              onClick={() => annotate.mutate()}
              className="min-h-11 shrink-0 rounded-2xl px-4 text-sm font-bold disabled:opacity-50"
              style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
            >
              {t("craving.saveNote")}
            </button>
          </span>
        </label>
      )}
      <ErrorLine message={errorText(annotate.error ?? support.error)} />
      <QuietButton onClick={onHistory}>{t("craving.seeHistory")}</QuietButton>
      <QuietButton onClick={onClose}>{t("craving.close")}</QuietButton>
    </WellnessSheet>
  );
}

/**
 * «Ιστορικό λιγούρας» (ADR-970): every craving, newest first, by day, with a
 * funnel filter and the last 30 days in one line. Tapping one opens its card.
 */
export function CravingHistorySheet({
  onClose,
  onOpen,
  onUpdate,
}: {
  onClose: () => void;
  onOpen: (craving: Craving) => void;
  onUpdate: (craving: Craving) => void;
}) {
  const t = useTranslations("MemberApp.wellness");
  const errorText = useErrorText();
  const dayLabel = useDayLabel();
  const { tokens } = useSession();
  const [filter, setFilter] = useState<CravingHistoryFilter>("all");
  const [choosing, setChoosing] = useState(false);
  const window = cravingSummaryWindow(localDate(new Date()));

  const history = useInfiniteQuery({
    queryKey: [...CRAVINGS_KEY, "history", filter, window.to],
    enabled: Boolean(tokens?.access_token),
    initialPageParam: null as string | null,
    queryFn: ({ pageParam }) =>
      fetchCravingHistory(tokens!.access_token, { filter, cursor: pageParam, summary: pageParam ? null : window }),
    getNextPageParam: (page) => page.next_cursor ?? null,
  });

  const cravings = history.data?.pages.flatMap((page) => page.cravings ?? []) ?? [];
  const summary = history.data?.pages[0]?.summary ?? null;

  return (
    <WellnessSheet title={t("craving.historyTitle")} onClose={onClose}>
      <div className="flex flex-col gap-2">
        <div className="flex items-center justify-between gap-2">
          {summary ? <SummaryLine summary={summary} /> : <span />}
          <button
            type="button"
            aria-expanded={choosing}
            aria-label={t("craving.filter")}
            onClick={() => setChoosing(!choosing)}
            className="inline-flex min-h-11 shrink-0 items-center gap-1 rounded-full px-3 text-xs font-bold"
            style={{
              background: filter === "all" ? "var(--panel-raised)" : "var(--primary)",
              color: filter === "all" ? "var(--text)" : "var(--primary-contrast)",
            }}
            data-testid="craving-filter"
          >
            <FunnelIcon size={16} />
            {filter === "all" ? null : t(`craving.filterOption.${filter}`)}
            <span aria-hidden="true">▾</span>
          </button>
        </div>
        {choosing ? (
          <Pills
            options={CRAVING_HISTORY_FILTERS}
            selected={[filter]}
            label={(value) => t(`craving.filterOption.${value}`)}
            onToggle={(value) => {
              setFilter(value);
              setChoosing(false);
            }}
          />
        ) : null}
      </div>

      {history.isPending ? <p style={{ color: "var(--dim)" }}>{t("loading")}</p> : null}
      <ErrorLine message={errorText(history.error)} />
      {history.isSuccess && cravings.length === 0 ? (
        <p className="text-sm" style={{ color: "var(--dim)" }}>{t("craving.historyEmpty")}</p>
      ) : null}

      {cravingsByDay(cravings).map((day) => (
        <section key={day.date} className="flex flex-col gap-2" aria-label={dayLabel(day.date)}>
          <h3 className="text-xs font-bold uppercase tracking-[0.14em]" style={{ color: "var(--dim)" }}>{dayLabel(day.date)}</h3>
          <ul className="flex flex-col gap-1.5">
            {day.cravings.map((craving) => (
              <CravingRow key={craving.id} craving={craving} onOpen={onOpen} onUpdate={onUpdate} />
            ))}
          </ul>
        </section>
      ))}

      {history.hasNextPage ? (
        <QuietButton disabled={history.isFetchingNextPage} onClick={() => void history.fetchNextPage()}>
          {t("craving.loadMore")}
        </QuietButton>
      ) : null}
    </WellnessSheet>
  );
}

function SummaryLine({ summary }: { summary: CravingSummary }) {
  const t = useTranslations("MemberApp.wellness");
  const parts = [
    t("craving.summaryCount", { days: 30, count: summary.count }),
    ...(summary.count ? [t("craving.summaryResisted", { count: summary.resisted })] : []),
    ...(summary.top_trigger ? [t("craving.summaryTop", { trigger: t(`trigger.${summary.top_trigger}`) })] : []),
  ];
  return (
    <p className="min-w-0 text-xs" style={{ color: "var(--muted)" }} data-testid="craving-summary-line">
      {parts.join(" · ")}
    </p>
  );
}
