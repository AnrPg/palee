"use client";

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { fetchAdminSettings, updateAdminSettings } from "@/api/settings";
import { localizeError } from "@/i18n/presentation";
import { useUiTranslations } from "@/i18n/ui";
import { ErrorNotice } from "@/components/ui/ErrorNotice";

const SETTINGS_KEY = ["admin", "settings"] as const;

/**
 * ADR-890: whether anyone sees how many clients the business has: its
 * public page, its cards («Βρες», «Γύρω μου») and its club «Μέλη» inside
 * the app. Off by default, and then it shows nowhere. A box
 * counts its box members; an independent coach counts every client, so the
 * words follow the business's kind. It saves as soon as it is switched.
 */
export function MemberCountSetting({ token }: { token: string }) {
  const t = useTranslations("PublicPageSettings");
  const i18n = useUiTranslations();
  const queryClient = useQueryClient();
  const settings = useQuery({ queryKey: SETTINGS_KEY, queryFn: () => fetchAdminSettings(token) });
  const coach = settings.data?.provider?.kind === "coach";
  const shown = settings.data?.public_page?.show_member_count ?? false;

  const save = useMutation({
    mutationFn: (show: boolean) => updateAdminSettings(token, { public_page: { show_member_count: show } }),
    onSuccess: (data) => queryClient.setQueryData(SETTINGS_KEY, data),
  });

  if (!settings.data?.public_page) return null;
  const checked = save.isPending && save.variables !== undefined ? save.variables : shown;

  return (
    <div className="flex flex-col gap-2">
      <label className="flex min-h-11 cursor-pointer items-center justify-between gap-3">
        <span className="flex flex-col">
          <span className="text-sm font-semibold" style={{ color: "var(--text)" }}>
            {t(coach ? "showClientCount" : "showMemberCount")}
          </span>
          <span className="text-xs" style={{ color: "var(--dim)" }}>
            {t(coach ? "showClientCountHint" : "showMemberCountHint")}
          </span>
        </span>
        <input
          type="checkbox"
          role="switch"
          checked={checked}
          disabled={save.isPending}
          onChange={(event) => save.mutate(event.target.checked)}
          className="h-5 w-5 shrink-0"
          style={{ accentColor: "var(--primary)" }}
          data-testid="public-page-member-count-switch"
        />
      </label>
      {save.error ? <ErrorNotice>{localizeError(save.error, i18n)}</ErrorNotice> : null}
    </div>
  );
}

/**
 * ADR-1011: whether visitors see how many people follow the business, its
 * own switch beside the member count. Until it is set it follows the member
 * count (a discreet business hides both); staff always see the number on
 * their own screens. Saves as soon as it is switched.
 */
export function FollowerCountSetting({ token }: { token: string }) {
  const t = useTranslations("PublicPageSettings");
  const i18n = useUiTranslations();
  const queryClient = useQueryClient();
  const settings = useQuery({ queryKey: SETTINGS_KEY, queryFn: () => fetchAdminSettings(token) });
  const shown = settings.data?.public_page?.show_follower_count ?? false;

  const save = useMutation({
    mutationFn: (show: boolean) => updateAdminSettings(token, { public_page: { show_follower_count: show } }),
    onSuccess: (data) => queryClient.setQueryData(SETTINGS_KEY, data),
  });

  if (!settings.data?.public_page) return null;
  const checked = save.isPending && save.variables !== undefined ? save.variables : shown;

  return (
    <div className="flex flex-col gap-2">
      <label className="flex min-h-11 cursor-pointer items-center justify-between gap-3">
        <span className="flex flex-col">
          <span className="text-sm font-semibold" style={{ color: "var(--text)" }}>
            {t("showFollowerCount")}
          </span>
          <span className="text-xs" style={{ color: "var(--dim)" }}>
            {t("showFollowerCountHint")}
          </span>
        </span>
        <input
          type="checkbox"
          role="switch"
          checked={checked}
          disabled={save.isPending}
          onChange={(event) => save.mutate(event.target.checked)}
          className="h-5 w-5 shrink-0"
          style={{ accentColor: "var(--primary)" }}
          data-testid="public-page-follower-count-switch"
        />
      </label>
      {save.error ? <ErrorNotice>{localizeError(save.error, i18n)}</ErrorNotice> : null}
    </div>
  );
}
