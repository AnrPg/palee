"use client";

import { useRouter } from "next/navigation";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useLocale, useTranslations } from "next-intl";
import { useEffect, useRef, useState } from "react";

import { ApiError } from "@/api/client";
import {
  PASSWORD_RESETS_KEY,
  claimPasswordReset,
  dismissPasswordReset,
  fetchPasswordReset,
  issuePasswordResetLink,
  passwordResetKey,
  rejectPasswordReset,
  releasePasswordReset,
  reopenPasswordReset,
  takeOverPasswordReset,
  type PasswordResetInbox,
  type PasswordResetLink,
  type PasswordResetRequest,
} from "@/api/password-resets";
import { useSession } from "@/components/session-provider";
import { PersonAvatar } from "@/components/social/PersonAvatar";
import { SendPanel } from "@/components/password-resets/SendPanel";
import { StateChip } from "@/components/password-resets/StateChip";
import { relativeTime } from "@/components/password-resets/reset-email";
import { handlingNotice } from "@/components/password-resets/handling-notice";
import { canTakeOver, personName, sourceLabels } from "@/components/password-resets/request-labels";
import { logEventLabel, logPreviousLabel } from "@/components/password-resets/log-labels";
import { useNow } from "@/components/password-resets/use-now";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { BackLink } from "@/components/ui/BackLink";
import { formatClock } from "@/lib/clock";

/** Re-reads the request while it is open, so another handler's moves show up. */
const POLL_MS = 30_000;

const primaryButton =
  "rounded-full bg-[var(--accent)] px-5 py-3 text-sm font-semibold text-[var(--primary-contrast)] disabled:opacity-40";
const secondaryButton =
  "rounded-full border border-[var(--border)] px-4 py-2.5 text-sm font-semibold text-[var(--text-soft)] disabled:opacity-40";

/**
 * One request, opened. Opening claims it, so two handlers never mail the
 * same person; the holder checks it is really them off-app and creates the
 * one-time link, which they then mail from their own mailbox.
 *
 * ADR-1030: the request is read on its own, so an archived or closed one
 * opens too (from the vendor's log). Someone else's request says exactly
 * what they did and offers «Take over»; an archived or closed one offers
 * «Reopen».
 */
export function RequestView({
  id,
  seed,
  fromLog = false,
}: {
  id: string;
  /** The inbox's copy, shown until the request itself is read. */
  seed: PasswordResetRequest | null;
  fromLog?: boolean;
}) {
  const t = useTranslations("passwordResets");
  const locale = useLocale();
  const now = useNow();
  const router = useRouter();
  const queryClient = useQueryClient();
  const { tokens, currentUser } = useSession();
  const token = tokens?.access_token ?? "";
  const [issued, setIssued] = useState<PasswordResetLink | null>(null);
  const [confirmingReject, setConfirmingReject] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const claimTried = useRef(false);

  const one = useQuery({
    queryKey: passwordResetKey(id),
    queryFn: () => fetchPasswordReset(token, id).then((body) => body.request),
    enabled: Boolean(token),
    placeholderData: seed ?? undefined,
    refetchInterval: POLL_MS,
    refetchOnWindowFocus: true,
    retry: (count, error) => !(error instanceof ApiError && error.status === 404) && count < 2,
  });
  const request = one.data ?? null;
  const loading = one.isPending;

  const replace = (next: PasswordResetRequest) => {
    queryClient.setQueryData<PasswordResetRequest>(passwordResetKey(id), (current) =>
      // The inbox shape carries no history; keep the one already read.
      current?.history && !next.history ? { ...next, history: current.history } : next,
    );
    void queryClient.invalidateQueries({ queryKey: PASSWORD_RESETS_KEY, exact: true });
  };
  const remove = () =>
    queryClient.setQueryData<PasswordResetInbox>(PASSWORD_RESETS_KEY, (current) =>
      current ? { ...current, requests: current.requests.filter((entry) => entry.id !== id) } : current,
    );
  const backHref = fromLog ? "/platform/password-resets" : "/password-resets";
  const backToList = () => router.push(backHref);
  const onError = (error: unknown) => {
    if (error instanceof ApiError && error.status === 409) {
      // Someone else moved first: read it again, the notice says what changed.
      setNotice(error.payload.code === "holder_changed" ? t("takeOverChanged") : error.payload.code === "already_open" ? t("reopenAlreadyOpen") : null);
      void one.refetch();
      void queryClient.invalidateQueries({ queryKey: PASSWORD_RESETS_KEY, exact: true });
      return;
    }
    if (error instanceof ApiError && error.status === 404) {
      remove();
      void one.refetch();
      return;
    }
    setNotice(t("actionError"));
  };

  const claim = useMutation({
    mutationFn: () => claimPasswordReset(token, id),
    onSuccess: ({ request: next }) => {
      setNotice(null);
      replace(next);
    },
    onError,
  });
  const takeOver = useMutation({
    mutationFn: () => takeOverPasswordReset(token, id, request?.claimed_by?.user_id ?? null),
    onSuccess: ({ request: next }) => {
      setNotice(null);
      replace(next);
    },
    onError,
  });
  const reopen = useMutation({
    mutationFn: () => reopenPasswordReset(token, id),
    onSuccess: ({ request: next }) => {
      setNotice(null);
      claimTried.current = false;
      replace(next);
    },
    onError,
  });
  const release = useMutation({
    mutationFn: () => releasePasswordReset(token, id),
    onSuccess: ({ request: next }) => {
      replace(next);
      backToList();
    },
    onError,
  });
  const issue = useMutation({
    mutationFn: () => issuePasswordResetLink(token, id),
    onSuccess: (link) => {
      setNotice(null);
      setIssued(link);
      replace(link.request);
    },
    onError,
  });
  const close = useMutation({
    mutationFn: (outcome: "reject" | "dismiss") =>
      outcome === "reject" ? rejectPasswordReset(token, id) : dismissPasswordReset(token, id),
    onSuccess: () => {
      remove();
      void queryClient.invalidateQueries({ queryKey: passwordResetKey(id) });
      backToList();
    },
    onError,
  });
  const busy =
    claim.isPending || takeOver.isPending || reopen.isPending || release.isPending || issue.isPending || close.isPending;

  // Opening a new or own request claims it (again, to keep the hold fresh);
  // an archived one stays as it is until it is reopened.
  const state = request?.state;
  const archived = Boolean(request?.archived);
  const placeholder = one.isPlaceholderData;
  useEffect(() => {
    if (claimTried.current || !token || placeholder || archived || (state !== "open" && state !== "mine")) return;
    claimTried.current = true;
    claim.mutate();
  }, [state, token, archived, placeholder, claim]);

  const back = (
    <BackLink href={backHref} className="text-sm text-[var(--text-soft)]">
      {fromLog ? t("logTitle") : t("back")}
    </BackLink>
  );

  if (!request) {
    return (
      <div className="flex flex-col gap-4">
        {back}
        <p className="text-[var(--text-soft)]">{loading && token ? t("loading") : t("gone")}</p>
      </div>
    );
  }

  const when = (iso: string) => relativeTime(iso, now, locale);
  const clock = (iso: string) => formatClock(new Date(iso), locale, { dateStyle: "medium", timeStyle: "short" });
  const takeOverButton = canTakeOver(request) ? (
    <button type="button" className={primaryButton} disabled={busy} onClick={() => takeOver.mutate()}>
      {takeOver.isPending ? t("takingOver") : t("takeOver")}
    </button>
  ) : null;
  const othersNotice = (
    <section className="flex flex-col items-start gap-3" aria-live="polite">
      {handlingNotice({ request, viewerId: currentUser?.id, t, time: when, expires: clock }).map((line) => (
        <p key={line} className="text-[var(--text-soft)]">
          {line}
        </p>
      ))}
      {takeOverButton}
    </section>
  );

  const person = request.person;
  const sources = sourceLabels(request, t);
  const mine = Boolean(currentUser?.id && request.claimed_by?.user_id === currentUser.id);
  const sender = currentUser?.nickname ?? "";

  return (
    <div className="flex flex-col gap-5">
      {back}
      <header className="flex items-start gap-3">
        <PersonAvatar name={person.display_name} url={person.avatar_url} personId={person.user_id} size={56} />
        <div className="flex min-w-0 flex-col gap-0.5">
          <h1 className="truncate text-xl font-semibold text-[var(--text)]">{person.display_name}</h1>
          <p className="truncate text-sm text-[var(--dim)]">@{person.handle}</p>
          <p className="text-sm text-[var(--text-soft)]">
            {[sources.length ? t("via", { sources: sources.join(" · ") }) : null, t("requested", { time: relativeTime(request.requested_at, now, locale) })]
              .filter(Boolean)
              .join(" · ")}
          </p>
          <span className="mt-1 flex flex-wrap gap-1.5">
            <StateChip request={request} now={now} />
            {request.unverified_email ? <UnverifiedChip /> : null}
          </span>
        </div>
      </header>

      {notice ? (
        <ErrorNotice>
          {notice}
        </ErrorNotice>
      ) : null}

      {request.unverified_email && request.state !== "closed" ? (
        <p className="rounded-2xl border border-[var(--border)] bg-[var(--panel)] p-4 text-sm text-[var(--text-soft)]">
          {t("unverifiedNotice", { email: request.unverified_email.email, time: when(request.unverified_email.sent_at) })}
        </p>
      ) : null}

      {request.archived && request.state !== "closed" ? (
        <section className="flex flex-col items-start gap-3 rounded-2xl border border-[var(--border)] p-4">
          <p className="text-sm text-[var(--text-soft)]">{t("archivedNotice")}</p>
          <button type="button" className={secondaryButton} disabled={busy} onClick={() => reopen.mutate()}>
            {t("reopen")}
          </button>
        </section>
      ) : null}

      {request.state === "closed" && request.closed ? (
        <section className="flex flex-col items-start gap-3">
          <p className="text-[var(--text-soft)]">
            {t(`closed_${request.closed.outcome}`, {
              name: personName(request.closed.by, t),
              time: when(request.closed.at),
            })}
          </p>
          {request.reopenable ? (
            <button type="button" className={secondaryButton} disabled={busy} onClick={() => reopen.mutate()}>
              {t("reopen")}
            </button>
          ) : null}
        </section>
      ) : request.archived ? null : issued ? (
        <SendPanel
          link={issued}
          personName={person.display_name}
          personHandle={person.handle}
          sender={sender}
          onDone={backToList}
        />
      ) : request.state === "taken" || (request.state === "link_sent" && !mine && canTakeOver(request)) ? (
        othersNotice
      ) : request.state === "expired" ? (
        <section className="flex flex-col items-start gap-3">
          <p className="text-[var(--text-soft)]">{t("expiredNotice")}</p>
          <div className="flex flex-wrap items-center gap-2">
            <button type="button" className={primaryButton} disabled={busy} onClick={() => issue.mutate()}>
              {issue.isPending ? t("creating") : t("sendNewLink")}
            </button>
            <button type="button" className={secondaryButton} disabled={busy} onClick={() => close.mutate("dismiss")}>
              {t("dismiss")}
            </button>
          </div>
        </section>
      ) : request.state === "link_sent" ? (
        <section className="flex flex-col items-start gap-3">
          <p className="text-[var(--text-soft)]">
            {request.link_expires_at
              ? t("linkSentNotice", { email: person.email ?? "", time: relativeTime(request.link_expires_at, now, locale) })
              : t("stateLinkSentPlain")}
          </p>
          {mine ? (
            <button type="button" className={secondaryButton} disabled={busy} onClick={() => issue.mutate()}>
              {issue.isPending ? t("creating") : t("newLink")}
            </button>
          ) : null}
        </section>
      ) : (
        <section className="flex flex-col gap-4">
          <div className="rounded-2xl border border-[var(--border)] bg-[var(--panel)] p-4">
            <h2 className="font-semibold text-[var(--text)]">{t("checklistTitle")}</h2>
            <ol className="mt-3 flex list-decimal flex-col gap-2 ps-5 text-sm text-[var(--text-soft)]">
              <li>{t("checkCall")}</li>
              <li>{t("checkQuestion")}</li>
              <li>{person.email ? t("checkInbox", { email: person.email }) : t("checkInboxGeneric")}</li>
            </ol>
          </div>

          {confirmingReject ? (
            <div role="group" className="flex flex-col gap-3 rounded-2xl border border-[var(--border)] p-4">
              <p className="text-sm text-[var(--text)]">{t("rejectConfirm")}</p>
              <div className="flex flex-wrap gap-2">
                <button
                  type="button"
                  className="rounded-full bg-[var(--danger)] px-4 py-2.5 text-sm font-semibold text-[var(--danger-contrast)] disabled:opacity-40"
                  disabled={busy}
                  onClick={() => close.mutate("reject")}
                >
                  {t("rejectYes")}
                </button>
                <button type="button" className={secondaryButton} disabled={busy} onClick={() => setConfirmingReject(false)}>
                  {t("cancel")}
                </button>
              </div>
            </div>
          ) : (
            <div className="flex flex-wrap items-center gap-2">
              <button
                type="button"
                className={primaryButton}
                disabled={busy || request.state !== "mine"}
                onClick={() => issue.mutate()}
              >
                {issue.isPending ? t("creating") : t("createLink")}
              </button>
              <button
                type="button"
                className={secondaryButton}
                disabled={busy || request.state !== "mine"}
                onClick={() => release.mutate()}
              >
                {t("release")}
              </button>
              <button
                type="button"
                className="px-2 py-2.5 text-sm font-semibold text-[var(--dim)] underline-offset-4 hover:underline disabled:opacity-40"
                disabled={busy || request.state !== "mine"}
                onClick={() => setConfirmingReject(true)}
              >
                {t("reject")}
              </button>
            </div>
          )}
          {request.state === "open" && claim.isError ? (
            <button type="button" className={`${secondaryButton} self-start`} onClick={() => claim.mutate()}>
              {t("retry")}
            </button>
          ) : null}
        </section>
      )}

      {request.history?.length ? <RequestHistory entries={request.history} /> : null}
    </div>
  );
}

/** ADR-1030: the request was also emailed to an address the person never confirmed. */
export function UnverifiedChip() {
  const t = useTranslations("passwordResets");
  return (
    <span
      className="inline-flex max-w-full items-center gap-1.5 truncate rounded-full px-2.5 py-0.5 text-xs font-semibold"
      style={{ color: "var(--warning)", background: "color-mix(in srgb, var(--warning) 12%, transparent)" }}
    >
      <span aria-hidden="true" className="h-1.5 w-1.5 shrink-0 rounded-full" style={{ background: "var(--warning)" }} />
      {t("unverifiedChip")}
    </span>
  );
}

/** ADR-1030: the request's own lines of the security log (the vendor's view). */
function RequestHistory({ entries }: { entries: NonNullable<PasswordResetRequest["history"]> }) {
  const t = useTranslations("passwordResets");
  const locale = useLocale();
  return (
    <section className="flex flex-col gap-2 border-t border-[var(--border)] pt-4">
      <h2 className="text-sm font-bold uppercase tracking-[0.14em] text-[var(--dim)]">{t("historyTitle")}</h2>
      <ol className="flex flex-col gap-1.5 text-sm">
        {entries.map((entry) => (
          <li key={entry.id} className="flex flex-wrap gap-x-2 text-[var(--text-soft)]">
            <time dateTime={entry.inserted_at} className="text-[var(--dim)]">
              {formatClock(new Date(entry.inserted_at), locale, { dateStyle: "medium", timeStyle: "short" })}
            </time>
            <span className="font-semibold text-[var(--text)]">{logEventLabel(entry.event, t)}</span>
            {entry.handler_handle ? <span>{t("logByHandle", { handle: entry.handler_handle })}</span> : null}
            {entry.previous_handler_handle ? (
              <span>{logPreviousLabel(entry.event, entry.previous_handler_handle, t)}</span>
            ) : null}
          </li>
        ))}
      </ol>
    </section>
  );
}
