"use client";

import { useEffect, useRef } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { ApiError } from "@/api/client";
import {
  CLASS_FEELS,
  classFeelKey,
  executionClassFeelKey,
  fetchClassFeel,
  fetchExecutionClassFeel,
  putClassFeel,
  putExecutionClassFeel,
  type FeelValue,
} from "@/api/class-moments";
import { JOURNAL_FEED_KEY } from "@/api/journal";
import { useSession } from "@/components/session-provider";
import { ErrorNotice } from "@/components/ui/ErrorNotice";

/**
 * ADR-850 «Πώς πήγε;»: three faces, one tap (ANR pick 4A). The same answer
 * the notification takes, kept as the class's mood note in the Journal.
 */
export function ClassFeelPicker({
  value,
  disabled = false,
  onPick,
  size = "md",
  answers,
  label,
}: {
  value: FeelValue | null;
  disabled?: boolean;
  onPick: (feel: FeelValue) => void;
  size?: "md" | "lg";
  /** ADR-1050: the question's own faces and words, in the order 1, 2, 3. */
  answers?: ReadonlyArray<{ emoji: string; label: string }>;
  /** The question the faces answer, for screen readers. */
  label?: string;
}) {
  const t = useTranslations("ClassMoments");
  return (
    <div role="radiogroup" aria-label={label ?? t("question")} className="grid grid-cols-3 gap-2" data-testid="class-feel">
      {CLASS_FEELS.map((feel, index) => {
        const on = value === feel.value;
        const own = answers?.[index];
        return (
          <button
            key={feel.value}
            type="button"
            role="radio"
            aria-checked={on}
            disabled={disabled}
            onClick={() => onPick(feel.value)}
            className={`flex flex-col items-center justify-center gap-1 rounded-2xl px-2 font-semibold disabled:opacity-60 ${
              size === "lg" ? "min-h-24 text-sm" : "min-h-16 text-xs"
            }`}
            style={{
              background: on ? "var(--panel-raised)" : "var(--panel-muted)",
              border: `1px solid ${on ? "var(--primary)" : "var(--border)"}`,
              color: "var(--text)",
            }}
            data-feel={feel.value}
          >
            <span aria-hidden="true" className={size === "lg" ? "text-3xl" : "text-2xl"}>
              {own?.emoji ?? feel.emoji}
            </span>
            {own?.label ?? t(`feel.${feel.key}`)}
          </button>
        );
      })}
    </div>
  );
}

/** The mood row of a class's Journal entry (ANR pick 6B); saved at once. */
export function ClassFeelRow({ token, classId }: { token: string; classId: string }) {
  const t = useTranslations("ClassMoments");
  const queryClient = useQueryClient();
  const feel = useQuery({
    queryKey: classFeelKey(classId),
    queryFn: () => fetchClassFeel(token, classId),
    retry: false,
  });
  const save = useMutation({
    mutationFn: (value: FeelValue) => putClassFeel(token, classId, value),
    onSuccess: (answer) => {
      queryClient.setQueryData(classFeelKey(classId), answer);
      void queryClient.invalidateQueries({ queryKey: JOURNAL_FEED_KEY });
    },
  });
  // A class that cannot take an answer (not started, not there) shows none.
  if (feel.isError) return null;
  const value = (save.variables ?? feel.data?.feel ?? null) as FeelValue | null;
  return (
    <div className="grid gap-2" data-testid="class-feel-row">
      <p className="block text-xs font-semibold tracking-[0.16em]" style={{ color: "var(--dim)" }}>
        {t("question")}
      </p>
      <ClassFeelPicker value={value} disabled={feel.isPending || save.isPending} onPick={(next) => save.mutate(next)} />
      {save.isError ? <ErrorNotice variant="field">{t("saveError")}</ErrorNotice> : null}
    </div>
  );
}

/**
 * The finish wizard's first step on a class run (ANR 2026-11-30: one place,
 * two ways in). A run that is not of a class, or a class that already has
 * its answer, goes straight on; one tap saves and goes on.
 */
export function ClassFeelStep({ executionId, onDone }: { executionId: string; onDone: () => void }) {
  const t = useTranslations("ClassMoments");
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  // Goes on once, whichever way: an answer, «Παράλειψη», or nothing to ask.
  const done = useRef(false);
  const feel = useQuery({
    queryKey: executionClassFeelKey(executionId),
    enabled: Boolean(token),
    queryFn: () => fetchExecutionClassFeel(token!, executionId),
    retry: (count, error) => !(error instanceof ApiError && error.status === 404) && count < 1,
  });
  const save = useMutation({
    mutationFn: (value: FeelValue) => putExecutionClassFeel(token!, executionId, value),
    onSuccess: (answer) => {
      done.current = true;
      queryClient.setQueryData(executionClassFeelKey(executionId), answer);
      void queryClient.invalidateQueries({ queryKey: JOURNAL_FEED_KEY });
      onDone();
    },
  });
  const passOn = !token || feel.isError || (feel.isSuccess && feel.data.feel != null);
  useEffect(() => {
    if (passOn && !done.current) {
      done.current = true;
      onDone();
    }
  }, [passOn, onDone]);

  if (passOn || feel.isPending) {
    return (
      <p className="py-8 text-center text-sm" style={{ color: "var(--dim)" }} role="status">
        {t("loading")}
      </p>
    );
  }

  return (
    <section className="mx-auto flex w-full max-w-md flex-col gap-4 px-4 py-6" data-testid="class-feel-step">
      <h2 className="text-center text-xl font-bold" style={{ color: "var(--text)" }}>
        {t("question")}
      </h2>
      <ClassFeelPicker size="lg" value={save.variables ?? null} disabled={save.isPending} onPick={(value) => save.mutate(value)} />
      {save.isError ? <ErrorNotice variant="field">{t("saveError")}</ErrorNotice> : null}
      <button
        type="button"
        onClick={() => {
          done.current = true;
          onDone();
        }}
        className="min-h-12 rounded-2xl text-sm font-semibold"
        style={{ border: "1px solid var(--border)", color: "var(--text-soft)" }}
      >
        {t("skip")}
      </button>
    </section>
  );
}

/** ANR 2026-11-30: four starters above the comment, always a full grid (2×2 or 1×4). */
export const CLASS_STARTERS = ["wentWell", "doDifferently", "howFelt", "hardest"] as const;

export function StarterChips({ onPick }: { onPick: (text: string) => void }) {
  const t = useTranslations("ClassMoments");
  return (
    <div className="grid grid-cols-2 gap-2 sm:grid-cols-4" data-testid="class-starters">
      {CLASS_STARTERS.map((key) => (
        <button
          key={key}
          type="button"
          onClick={() => onPick(t(`starters.${key}`))}
          className="min-h-10 rounded-full px-3 text-xs font-semibold"
          style={{ border: "1px solid var(--border)", color: "var(--text-soft)", background: "var(--panel-muted)" }}
        >
          {t(`starters.${key}`)}
        </button>
      ))}
    </div>
  );
}
