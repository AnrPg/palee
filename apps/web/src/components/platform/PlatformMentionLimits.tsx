"use client";

import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { apiRequest } from "@/api/client";
import type { components } from "@/api/generated/schema";
import { clientErrorMessage } from "@/components/client/errors";
import { useSession } from "@/components/session-provider";
import { BackLink } from "@/components/ui/BackLink";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { useUiTranslations } from "@/i18n/ui";

type Limits = components["schemas"]["MentionLimits"];
type LimitKey = keyof Limits;

const KEY = ["platform", "mention-limits"] as const;
const FIELDS: { key: LimitKey; min: number; max: number }[] = [
  { key: "max_per_text", min: 1, max: 100 },
  { key: "all_daily_limit", min: 0, max: 50 },
  { key: "hourly_notifications", min: 1, max: 1000 },
];

/**
 * ADR-1040 §2.6: the @mention limits, changed by the Palee team without a
 * release: tags per post or comment, `@all` per person per day, tag
 * notifications per person per hour (after that they collapse into one).
 */
export function PlatformMentionLimits() {
  const t = useTranslations("PlatformMentionLimits");
  const tUi = useUiTranslations();
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  const [draft, setDraft] = useState<Partial<Record<LimitKey, string>>>({});

  const limits = useQuery({
    queryKey: KEY,
    enabled: Boolean(token),
    queryFn: () => apiRequest<Limits>("/platform/mention-limits", { token: token!, scope: "account" }),
  });
  const save = useMutation({
    mutationFn: (body: Partial<Limits>) =>
      apiRequest<Limits>("/platform/mention-limits", { method: "PUT", token: token!, scope: "account", body }),
    onSuccess: (saved) => {
      queryClient.setQueryData(KEY, saved);
      setDraft({});
    },
  });

  const value = (key: LimitKey) => draft[key] ?? (limits.data ? String(limits.data[key]) : "");
  const changes = Object.fromEntries(
    FIELDS.flatMap(({ key }) => (draft[key] !== undefined && draft[key] !== "" ? [[key, Number(draft[key])]] : [])),
  ) as Partial<Limits>;
  const valid = FIELDS.every(({ key, min, max }) => {
    const raw = draft[key];
    if (raw === undefined) return true;
    const number = Number(raw);
    return raw !== "" && Number.isInteger(number) && number >= min && number <= max;
  });

  return (
    <main className="mx-auto flex max-w-xl flex-col gap-6 px-4 py-6">
      <BackLink href="/platform/organizations" className="text-sm text-[var(--text-soft)]">{t("back")}</BackLink>
      <header>
        <h1 className="text-2xl font-semibold" style={{ color: "var(--text)" }}>{t("title")}</h1>
        <p className="mt-1 text-sm" style={{ color: "var(--text-soft)" }}>{t("intro")}</p>
      </header>
      <form
        className="flex flex-col gap-4"
        onSubmit={(event) => {
          event.preventDefault();
          if (valid && Object.keys(changes).length > 0) save.mutate(changes);
        }}
      >
        {FIELDS.map(({ key, min, max }) => (
          <label key={key} className="flex flex-col gap-1 text-sm" style={{ color: "var(--text)" }}>
            <span className="font-semibold">{t(`${key}.label`)}</span>
            <span className="text-xs" style={{ color: "var(--dim)" }}>{t(`${key}.hint`, { min, max })}</span>
            <input
              type="number"
              inputMode="numeric"
              min={min}
              max={max}
              step={1}
              value={value(key)}
              onChange={(event) => setDraft((current) => ({ ...current, [key]: event.target.value }))}
              className="min-h-11 w-32 rounded-xl px-3 text-sm"
              style={{ background: "var(--panel-muted)", border: "1px solid var(--border)", color: "var(--text)" }}
              data-testid={`mention-limit-${key}`}
            />
          </label>
        ))}
        {limits.error || save.error ? <ErrorNotice>{clientErrorMessage(save.error ?? limits.error, tUi)}</ErrorNotice> : null}
        {save.isSuccess ? (
          <p role="status" className="text-sm" style={{ color: "var(--success)" }}>{t("saved")}</p>
        ) : null}
        <button
          type="submit"
          disabled={!valid || Object.keys(changes).length === 0 || save.isPending}
          className="min-h-11 self-start rounded-2xl px-5 text-sm font-bold disabled:opacity-50"
          style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
        >
          {save.isPending ? t("saving") : t("save")}
        </button>
      </form>
    </main>
  );
}
