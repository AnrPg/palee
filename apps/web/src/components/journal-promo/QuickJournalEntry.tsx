"use client";

import { useState } from "react";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { CLASS_FEELS, type FeelValue } from "@/api/class-moments";
import { createJournalNote, JOURNAL_FEED_KEY } from "@/api/journal";
import { JOURNAL_PROMPT_KEY, JOURNAL_SUMMARY_KEY } from "@/api/journal-nudges";
import { ClassFeelPicker } from "@/components/class-moments/ClassFeel";
import { useSession } from "@/components/session-provider";
import { ErrorNotice } from "@/components/ui/ErrorNotice";

/** ADR-1000: the optional starter phrases under the mood. */
export const STARTERS = ["felt", "want", "hard"] as const;

/**
 * ADR-1000: a Journal entry in under ten seconds. One tap on a mood is
 * enough; a starter phrase and a line of text are optional. A mood makes a
 * `mood` note carrying its feel, text alone a `thought`. Used by the tour's
 * Journal step and by the Feed card.
 */
export function QuickJournalEntry({
  question,
  hint,
  initialText = "",
  onSaved,
}: {
  question: string;
  hint?: string;
  initialText?: string;
  onSaved?: () => void;
}) {
  const t = useTranslations("JournalPromo");
  const tFeel = useTranslations("ClassMoments");
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  const [feel, setFeel] = useState<FeelValue | null>(null);
  const [starter, setStarter] = useState<(typeof STARTERS)[number] | null>(null);
  const [text, setText] = useState(initialText);

  const save = useMutation({
    mutationFn: () => {
      const feelKey = CLASS_FEELS.find((item) => item.value === feel)?.key;
      const body = text.trim() || (feelKey ? tFeel(`feel.${feelKey}`) : "");
      return createJournalNote(token!, feel ? { topic: "mood", body, feel } : { topic: "thought", body });
    },
    onSuccess: async () => {
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: JOURNAL_FEED_KEY }),
        queryClient.invalidateQueries({ queryKey: JOURNAL_PROMPT_KEY }),
        queryClient.invalidateQueries({ queryKey: JOURNAL_SUMMARY_KEY }),
      ]);
      onSaved?.();
    },
  });

  if (save.isSuccess) {
    return (
      <p className="rounded-2xl px-3 py-3 text-sm font-semibold" style={{ background: "var(--panel-muted)", color: "var(--text)" }} role="status" data-testid="quick-entry-done">
        {t("entry.done")}
      </p>
    );
  }

  const canSave = Boolean(token) && (feel !== null || text.trim() !== "") && !save.isPending;

  return (
    <form
      className="flex flex-col gap-3"
      data-testid="quick-entry"
      onSubmit={(event) => {
        event.preventDefault();
        if (canSave) save.mutate();
      }}
    >
      <div>
        <p className="text-base font-semibold" style={{ color: "var(--text)" }}>{question}</p>
        {hint ? <p className="mt-0.5 text-xs leading-5" style={{ color: "var(--muted)" }}>{hint}</p> : null}
      </div>
      <ClassFeelPicker value={feel} onPick={setFeel} disabled={save.isPending} />
      <div className="flex flex-wrap gap-2" role="group" aria-label={t("entry.starters")}>
        {STARTERS.map((id) => (
          <button
            key={id}
            type="button"
            aria-pressed={starter === id}
            onClick={() => {
              setStarter(id);
              setText(`${t(`entry.starter.${id}`)} `);
            }}
            className="min-h-9 rounded-full px-3 text-xs font-semibold"
            style={{
              border: `1px solid ${starter === id ? "var(--primary)" : "var(--border)"}`,
              background: starter === id ? "var(--panel-raised)" : "transparent",
              color: "var(--text-soft)",
            }}
          >
            {t(`entry.starter.${id}`)}
          </button>
        ))}
      </div>
      <label className="sr-only" htmlFor="quick-entry-text">{t("entry.textLabel")}</label>
      <textarea
        id="quick-entry-text"
        value={text}
        onChange={(event) => setText(event.target.value)}
        maxLength={4000}
        rows={2}
        placeholder={t("entry.placeholder")}
        className="w-full rounded-2xl px-3 py-2 text-sm"
        style={{ background: "var(--panel-muted)", border: "1px solid var(--border)", color: "var(--text)" }}
      />
      {save.isError ? <ErrorNotice>{t("entry.error")}</ErrorNotice> : null}
      <button
        type="submit"
        disabled={!canSave}
        className="min-h-11 rounded-2xl text-sm font-semibold disabled:opacity-50"
        style={{ background: "var(--primary)", color: "var(--primary-contrast, var(--bg))" }}
      >
        {save.isPending ? t("entry.saving") : t("entry.save")}
      </button>
    </form>
  );
}
