"use client";

import { useMemo, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useLocale, useTranslations } from "next-intl";

import { apiRequest } from "@/api/client";
import type { components } from "@/api/generated/schema";
import {
  ADMIN_WEEKLY_THEMES_KEY,
  deleteAdminWeeklyTheme,
  fetchAdminWeeklyThemes,
  saveAdminWeeklyTheme,
  type AdminWeeklyTheme,
} from "@/api/journal-nudges";
import { useSession } from "@/components/session-provider";
import { BackLink } from "@/components/ui/BackLink";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { Select } from "@/components/ui/Select";
import { FEAT, hasFeat, mergeTexts, type Texts } from "@/components/platform/weekly-theme-texts";

type Templates = components["schemas"]["WeeklyThemeTemplates"];

const UUID = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i;
const field = "w-full rounded-xl px-3 py-2 text-sm";
const fieldStyle = { background: "var(--panel-muted)", border: "1px solid var(--border)", color: "var(--text)" };

/** ISO dates of this week's Monday and the next `count - 1` Mondays. */
export function upcomingMondays(today: Date, count: number): string[] {
  const utc = new Date(Date.UTC(today.getFullYear(), today.getMonth(), today.getDate()));
  const back = (utc.getUTCDay() + 6) % 7;
  utc.setUTCDate(utc.getUTCDate() - back);
  return Array.from({ length: count }, (_, index) => {
    const day = new Date(utc);
    day.setUTCDate(utc.getUTCDate() + index * 7);
    return day.toISOString().slice(0, 10);
  });
}

/** A profile link (…/people/<id>) or a bare id → the athlete's id. */
export function athleteIdFrom(value: string): string | null {
  return value.match(UUID)?.[0]?.toLowerCase() ?? null;
}

/** Where a field's other locales come from: the picked template or the saved week (null: written from scratch). */
type Sources = { title: Texts | null; prompt: Texts | null; story: Texts | null };

type Draft = {
  starts_on: string;
  title_el: string;
  title_en: string;
  prompt_el: string;
  prompt_en: string;
  athlete: string;
  story_el: string;
  story_en: string;
  sources: Sources;
};

function utcDay(iso: string): Date {
  const [year, month, day] = iso.split("-").map(Number);
  return new Date(Date.UTC(year!, month! - 1, day!));
}

function emptyDraft(starts_on: string): Draft {
  return {
    starts_on,
    title_el: "",
    title_en: "",
    prompt_el: "",
    prompt_en: "",
    athlete: "",
    story_el: "",
    story_en: "",
    sources: { title: null, prompt: null, story: null },
  };
}

function draftOf(theme: AdminWeeklyTheme): Draft {
  const title = theme.title as Texts;
  const prompt = theme.prompt as Texts;
  const story = (theme.athlete_story ?? {}) as Texts;
  return {
    starts_on: theme.starts_on,
    title_el: title.el ?? "",
    title_en: title.en ?? "",
    prompt_el: prompt.el ?? "",
    prompt_en: prompt.en ?? "",
    athlete: theme.athlete_user_id ?? "",
    story_el: story.el ?? "",
    story_en: story.en ?? "",
    sources: { title, prompt, story: theme.athlete_story ? story : null },
  };
}

/** The week to save: Greek and English as typed, the other locales kept from the source (weekly-theme-texts). */
export function themeToSave(draft: Draft, athleteId: string | null) {
  const story = mergeTexts(draft.story_el, draft.story_en, draft.sources.story);
  return {
    starts_on: draft.starts_on,
    title: mergeTexts(draft.title_el, draft.title_en, draft.sources.title),
    prompt: mergeTexts(draft.prompt_el, draft.prompt_en, draft.sources.prompt),
    athlete_user_id: athleteId,
    athlete_story: athleteId && Object.keys(story).length > 0 ? story : null,
  };
}

/**
 * ADR-1000: the Palee team's weekly themes for the Feed's «Palee» tier. A
 * week (from its Monday) has a title and a prompt in every app locale the
 * team has: Greek and English are edited here, a template or the saved week
 * brings the rest (missing ones read English) and, optionally, an athlete
 * of the week with their story. Start from a template or write one; the
 * same Monday replaces that week.
 */
export function PlatformWeeklyThemes() {
  const t = useTranslations("PlatformWeeklyThemes");
  const locale = useLocale();
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  const mondays = useMemo(() => upcomingMondays(new Date(), 12), []);
  const [draft, setDraft] = useState<Draft>(() => emptyDraft(mondays[0]!));

  const themes = useQuery({
    queryKey: ADMIN_WEEKLY_THEMES_KEY,
    enabled: Boolean(token),
    queryFn: () => fetchAdminWeeklyThemes(token!),
  });
  const templates = useQuery({
    queryKey: [...ADMIN_WEEKLY_THEMES_KEY, "templates"],
    enabled: Boolean(token),
    queryFn: () => apiRequest<Templates>("/platform/weekly-themes/templates", { token: token!, scope: "account" }),
    staleTime: Infinity,
  });

  const save = useMutation({
    mutationFn: () => saveAdminWeeklyTheme(token!, themeToSave(draft, athleteIdFrom(draft.athlete))),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ADMIN_WEEKLY_THEMES_KEY }),
  });
  const remove = useMutation({
    mutationFn: (id: string) => deleteAdminWeeklyTheme(token!, id),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ADMIN_WEEKLY_THEMES_KEY }),
  });

  const byMonday = new Map((themes.data ?? []).map((theme) => [theme.starts_on, theme]));
  const set = (key: keyof Draft) => (event: { target: { value: string } }) =>
    setDraft((current) => ({ ...current, [key]: event.target.value }));
  const storyNeedsFeat = athleteIdFrom(draft.athlete) !== null && (hasFeat(draft.story_el) || hasFeat(draft.story_en));
  const canSave =
    Boolean(token) &&
    !save.isPending &&
    (draft.title_el.trim() || draft.title_en.trim()) !== "" &&
    (draft.prompt_el.trim() || draft.prompt_en.trim()) !== "" &&
    (draft.athlete.trim() === "" || athleteIdFrom(draft.athlete) !== null) &&
    !storyNeedsFeat;
  const weekLabel = (iso: string) =>
    new Intl.DateTimeFormat(locale, { day: "numeric", month: "long", timeZone: "UTC" }).format(utcDay(iso));

  return (
    <main className="mx-auto flex max-w-3xl flex-col gap-6 px-4 py-6">
      <BackLink href="/platform/organizations" className="text-sm text-[var(--text-soft)]">{t("back")}</BackLink>
      <header>
        <h1 className="text-2xl font-semibold" style={{ color: "var(--text)" }}>{t("title")}</h1>
        <p className="mt-1 text-sm" style={{ color: "var(--text-soft)" }}>{t("intro")}</p>
      </header>

      <section className="flex flex-col gap-2" aria-label={t("weeks")}>
        <h2 className="text-sm font-bold uppercase tracking-[0.16em]" style={{ color: "var(--dim)" }}>{t("weeks")}</h2>
        <ul className="flex flex-col gap-2">
          {mondays.map((monday) => {
            const theme = byMonday.get(monday);
            const title = theme ? ((theme.title as Texts).el ?? (theme.title as Texts).en) : null;
            return (
              <li key={monday} className="flex items-center justify-between gap-3 rounded-2xl px-3 py-2" style={{ border: "1px solid var(--border)" }} data-week={monday}>
                <div className="min-w-0">
                  <p className="text-xs" style={{ color: "var(--dim)" }}>{t("weekOf", { date: weekLabel(monday) })}</p>
                  <p className="truncate text-sm font-semibold" style={{ color: title ? "var(--text)" : "var(--muted)" }}>{title ?? t("noTheme")}</p>
                </div>
                <div className="flex shrink-0 gap-2">
                  <button
                    type="button"
                    onClick={() => setDraft(theme ? draftOf(theme) : emptyDraft(monday))}
                    className="rounded-xl px-3 py-1.5 text-xs font-semibold"
                    style={{ border: "1px solid var(--border)", color: "var(--text)" }}
                  >
                    {theme ? t("edit") : t("write")}
                  </button>
                  {theme?.id ? (
                    <button
                      type="button"
                      onClick={() => remove.mutate(theme.id!)}
                      disabled={remove.isPending}
                      className="rounded-xl px-3 py-1.5 text-xs font-semibold"
                      style={{ color: "var(--danger)" }}
                    >
                      {t("remove")}
                    </button>
                  ) : null}
                </div>
              </li>
            );
          })}
        </ul>
      </section>

      <form
        className="flex flex-col gap-3 rounded-3xl p-4"
        style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
        onSubmit={(event) => {
          event.preventDefault();
          if (canSave) save.mutate();
        }}
        data-testid="weekly-theme-form"
      >
        <h2 className="text-base font-semibold" style={{ color: "var(--text)" }}>{t("form")}</h2>
        <label className="flex flex-col gap-1 text-xs font-semibold" style={{ color: "var(--muted)" }}>
          {t("week")}
          <Select value={draft.starts_on} onValueChange={(value) => setDraft((current) => ({ ...current, starts_on: value }))} aria-label={t("week")} className={field}>
            {mondays.map((monday) => (
              <option key={monday} value={monday}>{t("weekOf", { date: weekLabel(monday) })}</option>
            ))}
          </Select>
        </label>

        {templates.data ? (
          <div className="flex flex-col gap-2">
            <p className="text-xs font-semibold" style={{ color: "var(--muted)" }}>{t("templates")}</p>
            <div className="flex flex-wrap gap-2">
              {templates.data.themes.map((template) => (
                <button
                  key={template.id}
                  type="button"
                  onClick={() =>
                    setDraft((current) => ({
                      ...current,
                      title_el: (template.title as Texts).el ?? "",
                      title_en: (template.title as Texts).en ?? "",
                      prompt_el: (template.prompt as Texts).el ?? "",
                      prompt_en: (template.prompt as Texts).en ?? "",
                      sources: { ...current.sources, title: template.title as Texts, prompt: template.prompt as Texts },
                    }))
                  }
                  className="rounded-full px-3 py-1.5 text-xs font-semibold"
                  style={{ border: "1px solid var(--border)", color: "var(--text-soft)" }}
                  data-template={template.id}
                >
                  {(template.title as Texts)[locale.startsWith("el") ? "el" : "en"]}
                </button>
              ))}
            </div>
          </div>
        ) : null}

        <div className="grid gap-3 sm:grid-cols-2">
          <input className={field} style={fieldStyle} value={draft.title_el} onChange={set("title_el")} maxLength={80} placeholder={t("titleEl")} aria-label={t("titleEl")} />
          <input className={field} style={fieldStyle} value={draft.title_en} onChange={set("title_en")} maxLength={80} placeholder={t("titleEn")} aria-label={t("titleEn")} />
          <textarea className={field} style={fieldStyle} value={draft.prompt_el} onChange={set("prompt_el")} maxLength={280} rows={3} placeholder={t("promptEl")} aria-label={t("promptEl")} />
          <textarea className={field} style={fieldStyle} value={draft.prompt_en} onChange={set("prompt_en")} maxLength={280} rows={3} placeholder={t("promptEn")} aria-label={t("promptEn")} />
        </div>

        <div className="flex flex-col gap-2">
          <p className="text-xs font-semibold" style={{ color: "var(--muted)" }}>{t("athlete")}</p>
          <input className={field} style={fieldStyle} value={draft.athlete} onChange={set("athlete")} placeholder={t("athleteLink")} aria-label={t("athleteLink")} />
          {draft.athlete.trim() !== "" && athleteIdFrom(draft.athlete) === null ? (
            <p className="text-xs" style={{ color: "var(--danger)" }}>{t("athleteInvalid")}</p>
          ) : null}
          {templates.data ? (
            <div className="flex flex-wrap gap-2">
              {templates.data.athlete_stories.map((story) => (
                <button
                  key={story.id}
                  type="button"
                  onClick={() =>
                    setDraft((current) => ({
                      ...current,
                      story_el: (story.story as Texts).el ?? "",
                      story_en: (story.story as Texts).en ?? "",
                      sources: { ...current.sources, story: story.story as Texts },
                    }))
                  }
                  className="rounded-full px-3 py-1.5 text-xs"
                  style={{ border: "1px dashed var(--border)", color: "var(--text-soft)" }}
                >
                  {(story.story as Texts)[locale.startsWith("el") ? "el" : "en"]}
                </button>
              ))}
            </div>
          ) : null}
          <div className="grid gap-3 sm:grid-cols-2">
            <textarea className={field} style={fieldStyle} value={draft.story_el} onChange={set("story_el")} maxLength={400} rows={2} placeholder={t("storyEl")} aria-label={t("storyEl")} />
            <textarea className={field} style={fieldStyle} value={draft.story_en} onChange={set("story_en")} maxLength={400} rows={2} placeholder={t("storyEn")} aria-label={t("storyEn")} />
          </div>
          {storyNeedsFeat ? (
            <p className="text-xs" style={{ color: "var(--danger)" }}>{t("storyFeat", { placeholder: FEAT })}</p>
          ) : null}
          <p className="text-xs" style={{ color: "var(--dim)" }}>{t("storyHint")}</p>
        </div>

        {save.isError || remove.isError ? <ErrorNotice>{t("error")}</ErrorNotice> : null}
        {save.isSuccess ? <p className="text-sm font-semibold" role="status" style={{ color: "var(--text)" }}>{t("saved")}</p> : null}
        <button
          type="submit"
          disabled={!canSave}
          className="min-h-11 rounded-2xl text-sm font-semibold disabled:opacity-50"
          style={{ background: "var(--primary)", color: "var(--primary-contrast, var(--bg))" }}
        >
          {save.isPending ? t("saving") : t("save")}
        </button>
      </form>
    </main>
  );
}
