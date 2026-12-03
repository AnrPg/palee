import { apiRequest } from "@/api/client";
import type { components } from "@/api/generated/schema";

/**
 * ADR-1000: the Feed card (one a day, ✕ snoozes its kind for 3 days),
 * «Η εβδομάδα σου» with the weekly streak and memories, «Υπενθυμίσεις
 * Journal» and the Feed's Palee tier theme.
 */
export type JournalPromptCard = NonNullable<components["schemas"]["JournalPromptCard"]>;
export type JournalSummary = components["schemas"]["JournalSummary"];
export type JournalMemory = JournalSummary["memories"][number];
export type JournalReminderFrequency = components["schemas"]["JournalReminders"]["frequency"];
export type WeeklyTheme = NonNullable<components["schemas"]["WeeklyTheme"]>;
export type AdminWeeklyTheme = components["schemas"]["AdminWeeklyTheme"];

export const JOURNAL_PROMPT_KEY = ["my", "journal", "prompt"] as const;
export const JOURNAL_SUMMARY_KEY = ["my", "journal", "summary"] as const;
export const JOURNAL_REMINDERS_KEY = ["my", "journal", "reminders"] as const;
export const WEEKLY_THEME_KEY = ["my", "feed", "theme"] as const;
export const ADMIN_WEEKLY_THEMES_KEY = ["platform", "weekly-themes"] as const;

export const REMINDER_FREQUENCIES: readonly JournalReminderFrequency[] = ["often", "few", "never"];

export async function fetchJournalPrompt(token: string) {
  const data = await apiRequest<components["schemas"]["JournalPromptResponse"]>("/me/journal/prompt", {
    token,
    scope: "account",
  });
  return data.card ?? null;
}

export function dismissJournalPrompt(token: string) {
  return apiRequest<void>("/me/journal/prompt/dismiss", { method: "POST", token, scope: "account" });
}

/**
 * «Η εβδομάδα σου» is an extra on top of the Journal: an answer without the
 * streak or the week (an older API, a proxy's empty body) shows no card
 * instead of breaking the Journal under it.
 */
export function journalSummaryOf(data: Partial<JournalSummary> | null | undefined): JournalSummary | null {
  if (!data?.streak || !data.week) return null;
  return { streak: data.streak, week: data.week, memories: Array.isArray(data.memories) ? data.memories : [] };
}

export async function fetchJournalSummary(token: string) {
  const data = await apiRequest<Partial<JournalSummary> | null>("/me/journal/summary", { token, scope: "account" });
  return journalSummaryOf(data);
}

export async function fetchJournalReminders(token: string) {
  const data = await apiRequest<components["schemas"]["JournalReminders"]>("/me/journal/reminders", {
    token,
    scope: "account",
  });
  return data.frequency;
}

export async function saveJournalReminders(token: string, frequency: JournalReminderFrequency) {
  const data = await apiRequest<components["schemas"]["JournalReminders"]>("/me/journal/reminders", {
    method: "PUT",
    token,
    scope: "account",
    body: { frequency },
  });
  return data.frequency;
}

export async function fetchWeeklyTheme(token: string) {
  const data = await apiRequest<components["schemas"]["WeeklyThemeResponse"]>("/me/feed/theme", {
    token,
    scope: "account",
  });
  return data.theme ?? null;
}

export async function fetchAdminWeeklyThemes(token: string) {
  const data = await apiRequest<components["schemas"]["AdminWeeklyThemes"]>("/platform/weekly-themes", {
    token,
    scope: "account",
  });
  return data.themes ?? [];
}

export function saveAdminWeeklyTheme(token: string, theme: components["schemas"]["AdminWeeklyThemeRequest"]) {
  return apiRequest<AdminWeeklyTheme>("/platform/weekly-themes", {
    method: "PUT",
    token,
    scope: "account",
    body: theme,
  });
}

export function deleteAdminWeeklyTheme(token: string, id: string) {
  return apiRequest<void>(`/platform/weekly-themes/${encodeURIComponent(id)}`, {
    method: "DELETE",
    token,
    scope: "account",
  });
}
