"use client";

import Link from "next/link";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useLocale, useTranslations } from "next-intl";
import { useSearchParams } from "next/navigation";

import {
  PASSWORD_RESETS_KEY,
  archivePasswordReset,
  fetchPasswordResets,
  reopenPasswordReset,
  type PasswordResetInbox,
  type PasswordResetRequest,
} from "@/api/password-resets";
import { useSession } from "@/components/session-provider";
import { PersonAvatar } from "@/components/social/PersonAvatar";
import { RequestView, UnverifiedChip } from "@/components/password-resets/RequestView";
import { StateChip } from "@/components/password-resets/StateChip";
import { relativeTime } from "@/components/password-resets/reset-email";
import { sourceLabels } from "@/components/password-resets/request-labels";
import { useNow } from "@/components/password-resets/use-now";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { BackLink } from "@/components/ui/BackLink";

/** Re-reads the list while it is open, so claims by others show up. */
const POLL_MS = 30_000;

/**
 * ADR-187: the password reset requests the signed-in person can handle
 * (vendor, box owner/admin/front desk, the person's coach). `?request=<id>`
 * opens one directly, as the notification does (`&from=log` when the
 * vendor's log opened it). ADR-1030: `?view=archived` lists the requests the
 * viewer archived, each with «Reopen».
 */
export function PasswordResetsPage() {
  const t = useTranslations("passwordResets");
  const pr = useTranslations("passwordReset");
  const { tokens } = useSession();
  const token = tokens?.access_token;
  const searchParams = useSearchParams();
  const openId = searchParams.get("request");
  const showArchived = searchParams.get("view") === "archived";
  const inbox = useQuery({
    queryKey: PASSWORD_RESETS_KEY,
    queryFn: () => fetchPasswordResets(token!),
    enabled: Boolean(token),
    refetchInterval: POLL_MS,
    refetchOnWindowFocus: true,
  });

  if (openId) {
    return (
      <main className="mx-auto w-full max-w-2xl px-4 py-6 sm:px-6">
        <RequestView
          key={openId}
          id={openId}
          fromLog={searchParams.get("from") === "log"}
          seed={
            [...(inbox.data?.requests ?? []), ...(inbox.data?.archived ?? [])].find((request) => request.id === openId) ??
            null
          }
        />
      </main>
    );
  }

  const requests = (showArchived ? inbox.data?.archived : inbox.data?.requests) ?? [];
  const archivedCount = inbox.data?.archived?.length ?? 0;

  return (
    <main className="mx-auto w-full max-w-2xl px-4 py-6 sm:px-6">
      {showArchived ? (
        <header className="flex flex-col gap-1 border-b border-[var(--border)] pb-4">
          <BackLink href="/password-resets" className="text-sm text-[var(--text-soft)]">{t("archivedBack")}</BackLink>
          <h1 className="text-2xl font-semibold text-[var(--text)]">{t("archivedTitle")}</h1>
          <p className="text-sm text-[var(--text-soft)]">{t("archivedIntro")}</p>
        </header>
      ) : (
        <header className="flex flex-col gap-1 border-b border-[var(--border)] pb-4">
          <h1 className="text-2xl font-semibold text-[var(--text)]">{t("title")}</h1>
          <p className="text-sm text-[var(--text-soft)]">{t("subtitle")}</p>
          <p className="mt-1 text-sm text-[var(--dim)]">{pr("handlerNote")}</p>
        </header>
      )}

      {inbox.isPending && token ? <p className="mt-6 text-sm text-[var(--dim)]">{t("loading")}</p> : null}
      {inbox.isError ? (
        <ErrorNotice
          className="mt-6"
          action={
            <button type="button" className="font-semibold underline" onClick={() => void inbox.refetch()}>
              {t("retry")}
            </button>
          }
        >
          {t("loadError")}
        </ErrorNotice>
      ) : null}
      {inbox.isSuccess && requests.length === 0 ? (
        <p className="mt-6 text-[var(--text-soft)]">{showArchived ? t("archivedEmpty") : t("empty")}</p>
      ) : null}

      {requests.length > 0 ? (
        <ul className="mt-2 flex flex-col divide-y divide-[var(--border)]">
          {requests.map((request) => (
            <RequestRow key={request.id} request={request} archivedView={showArchived} />
          ))}
        </ul>
      ) : null}

      {!showArchived && archivedCount > 0 ? (
        <Link
          href="/password-resets?view=archived"
          className="mt-4 inline-block text-sm font-semibold text-[var(--text-soft)] underline-offset-4 hover:underline"
        >
          {t("archivedShow", { count: archivedCount })}
        </Link>
      ) : null}
    </main>
  );
}

function RequestRow({ request, archivedView }: { request: PasswordResetRequest; archivedView: boolean }) {
  const t = useTranslations("passwordResets");
  const locale = useLocale();
  const now = useNow();
  const { tokens } = useSession();
  const queryClient = useQueryClient();
  // ADR-1030: archiving moves the row to the archived list; reopening moves it back.
  const move = useMutation({
    mutationFn: () =>
      archivedView
        ? reopenPasswordReset(tokens!.access_token, request.id).then((body) => body.request)
        : archivePasswordReset(tokens!.access_token, request.id).then(() => ({ ...request, archived: true })),
    onSuccess: (moved) =>
      queryClient.setQueryData<PasswordResetInbox>(PASSWORD_RESETS_KEY, (current) => {
        if (!current) return current;
        const requests = current.requests.filter((entry) => entry.id !== request.id);
        const archived = (current.archived ?? []).filter((entry) => entry.id !== request.id);
        return archivedView
          ? { ...current, requests: [moved, ...requests], archived }
          : { ...current, requests, archived: [moved, ...archived] };
      }),
  });
  const sources = sourceLabels(request, t);
  const name = request.person.display_name;

  return (
    <li className="flex items-start gap-1 py-3">
      <Link
        href={`/password-resets?request=${encodeURIComponent(request.id)}`}
        className="flex min-w-0 flex-1 items-start gap-3 rounded-xl py-1 pe-1 transition-colors hover:bg-[var(--panel-muted)]"
      >
        <PersonAvatar name={name} url={request.person.avatar_url} personId={request.person.user_id} size={44} />
        <span className="flex min-w-0 flex-1 flex-col gap-0.5">
          <span className="flex min-w-0 flex-wrap items-baseline gap-x-2">
            <span className="truncate font-semibold text-[var(--text)]">{name}</span>
            <span className="truncate text-sm text-[var(--dim)]">@{request.person.handle}</span>
          </span>
          <span className="text-sm text-[var(--text-soft)]">
            {[sources.length ? t("via", { sources: sources.join(" · ") }) : null, t("requested", { time: relativeTime(request.requested_at, now, locale) })]
              .filter(Boolean)
              .join(" · ")}
          </span>
          <span className="mt-1 flex flex-wrap gap-1.5">
            <StateChip request={request} now={now} />
            {request.unverified_email ? <UnverifiedChip /> : null}
          </span>
          {move.isError ? (
            <ErrorNotice variant="text">{archivedView ? t("actionError") : t("archiveError")}</ErrorNotice>
          ) : null}
        </span>
      </Link>
      {archivedView ? (
        <button
          type="button"
          disabled={move.isPending}
          onClick={() => move.mutate()}
          aria-label={t("reopenNamed", { name })}
          className="shrink-0 self-center rounded-full border border-[var(--border)] px-3 py-1.5 text-xs font-semibold text-[var(--text-soft)] disabled:opacity-40"
        >
          {t("reopen")}
        </button>
      ) : (
        <button
          type="button"
          disabled={move.isPending}
          onClick={() => move.mutate()}
          aria-label={t("archiveNamed", { name })}
          title={t("archive")}
          className="grid h-9 w-9 shrink-0 place-items-center rounded-full text-[var(--dim)] transition-colors hover:bg-[var(--panel-muted)] hover:text-[var(--text-soft)] disabled:opacity-40"
        >
          <svg aria-hidden="true" viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
            <rect x="3" y="4" width="18" height="4" rx="1" />
            <path d="M5 8v11a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V8" />
            <path d="M10 12h4" />
          </svg>
        </button>
      )}
    </li>
  );
}
