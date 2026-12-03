"use client";

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import {
  fetchJournalReminders,
  JOURNAL_REMINDERS_KEY,
  REMINDER_FREQUENCIES,
  saveJournalReminders,
  type JournalReminderFrequency as Frequency,
} from "@/api/journal-nudges";
import { useSession } from "@/components/session-provider";

/**
 * ADR-1000: under «Υπενθυμίσεις Journal» in Ειδοποιήσεις, how often:
 * «Συχνά», «Λίγες φορές την εβδομάδα» (the default) or «Ποτέ».
 */
export function JournalReminderFrequency() {
  const t = useTranslations("JournalPromo");
  const { tokens, currentUser } = useSession();
  const token = tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  const key = [...JOURNAL_REMINDERS_KEY, currentUser?.id] as const;
  const current = useQuery({ queryKey: key, enabled: Boolean(token), queryFn: () => fetchJournalReminders(token!) });
  const save = useMutation({
    mutationFn: (frequency: Frequency) => saveJournalReminders(token!, frequency),
    onMutate: (frequency) => {
      const previous = queryClient.getQueryData<Frequency>(key);
      queryClient.setQueryData(key, frequency);
      return { previous };
    },
    onError: (_error, _frequency, context) => queryClient.setQueryData(key, context?.previous),
    onSuccess: (frequency) => queryClient.setQueryData(key, frequency),
  });
  const value = current.data ?? "few";

  return (
    <div className="pb-3 ps-3" data-testid="journal-reminder-frequency">
      <div role="radiogroup" aria-label={t("reminders.label")} className="flex flex-wrap gap-2">
        {REMINDER_FREQUENCIES.map((frequency) => {
          const on = frequency === value;
          return (
            <button
              key={frequency}
              type="button"
              role="radio"
              aria-checked={on}
              disabled={save.isPending || current.isPending}
              onClick={() => save.mutate(frequency)}
              className="min-h-9 rounded-full px-3 text-xs font-semibold disabled:opacity-60"
              style={{
                border: `1px solid ${on ? "var(--primary)" : "var(--border)"}`,
                background: on ? "var(--panel-raised)" : "transparent",
                color: on ? "var(--text)" : "var(--text-soft)",
              }}
              data-frequency={frequency}
            >
              {t(`reminders.${frequency}`)}
            </button>
          );
        })}
      </div>
      {save.isError ? <p className="mt-1 text-xs" style={{ color: "var(--danger)" }}>{t("reminders.error")}</p> : null}
    </div>
  );
}
