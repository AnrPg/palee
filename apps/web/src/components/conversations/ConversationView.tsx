"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useInfiniteQuery, useMutation, useQuery, useQueryClient, type InfiniteData } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { ApiError } from "@/api/client";
import {
  CONVERSATIONS_UNREAD_KEY,
  CONVERSATION_LISTS_KEY,
  conversationKey,
  conversationMessagesKey,
  conversationSearchKey,
  fetchConversation,
  fetchConversationMessages,
  markConversationRead,
  moveConversationLocation,
  searchConversation,
  sendConversationMessage,
  stopConversationLocation,
  type MessageAttachment,
  type MessageExtras,
  type MessagePageParam,
  type PersonMessage,
  type PersonMessagePage,
} from "@/api/conversations";
import { MessageComposer } from "@/components/chat/MessageComposer";
import { AttachButton } from "@/components/messages/AttachButton";
import { ComposeAttachments } from "@/components/messages/ComposeAttachments";
import { MessageAttachmentsView } from "@/components/messages/MessageAttachmentsView";
import { MessageSearch } from "@/components/messages/MessageSearch";
import { FloatingDay, JumpToNewest } from "@/components/messages/ScrollExtras";
import { useChatScroll } from "@/components/messages/useChatScroll";
import { useLiveLocationShare } from "@/components/messages/useLiveLocationShare";
import { useMessageCompose } from "@/components/messages/useMessageCompose";
import { SearchIcon } from "@/components/ui/SearchIcon";
import { dayKey } from "@/lib/message-search";
import { PersonAvatar } from "@/components/social/PersonAvatar";
import { useUiTranslations } from "@/i18n/ui";
import { localizeError } from "@/i18n/presentation";

import { BuddyBadge, RequestButtons, useShortTime } from "./ConversationRow";
import { personLabel, replacedMessage, settledPending, shownMessages, type PendingMessage } from "./conversation-model";
import { CONVERSATIONS_FALLBACK_REFETCH_MS } from "./conversations-realtime";
import { REQUESTS_HREF, useConversationsToken, useRequestActions } from "./use-conversations";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { useRealtimeFallbackInterval } from "@/lib/realtime";

/** The API's limit on one message (ADR-193 §3). */
export const MESSAGE_MAX_LENGTH = 2000;

function newOperationId() {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") return crypto.randomUUID();
  // Old browsers without randomUUID: a v4-shaped id from getRandomValues.
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

type Pages = InfiniteData<PersonMessagePage, MessagePageParam>;

/** Puts a sent message at the top of the newest page, once. */
function withSent(data: Pages | undefined, message: PersonMessage) {
  if (!data) return data;
  if (data.pages.some((page) => (page.messages ?? []).some((item) => item.id === message.id))) return data;
  const [first, ...rest] = data.pages;
  return { ...data, pages: [{ ...first, messages: [message, ...(first?.messages ?? [])] }, ...rest] };
}

/**
 * One person conversation (ADR-193 §3): the person, the messages with the
 * newest at the bottom and older ones loading as you scroll up (ADR-1090),
 * Accept · Decline while it is a request, search, and the composer with
 * «+» for photos, videos, files and a location. Sends show at once and carry a
 * client_operation_id, so a retry never writes twice. Opening it, and each
 * new message while it is open, marks it read. No page chrome, so any inbox
 * can embed it.
 */
export function ConversationView({
  conversationId,
  messageId = null,
  onDeclined,
}: {
  conversationId: string;
  /** ADR-1090: open at this message (a search result across conversations). */
  messageId?: string | null;
  onDeclined?: () => void;
}) {
  const t = useTranslations("Conversations");
  const tUi = useUiTranslations();
  const router = useRouter();
  const token = useConversationsToken();
  const queryClient = useQueryClient();
  const time = useShortTime();
  const [draft, setDraft] = useState("");
  const [pending, setPending] = useState<PendingMessage[]>([]);
  const [searching, setSearching] = useState(false);
  // ADR-1090: the message a search jumped to; its page set is loaded around it.
  const [anchor, setAnchor] = useState<string | null>(messageId);
  const [target, setTarget] = useState<string | null>(messageId);
  const compose = useMessageCompose();
  const baseKey = useMemo(() => conversationMessagesKey(conversationId), [conversationId]);
  const messagesKey = useMemo(() => [...baseKey, anchor ?? "latest"], [baseKey, anchor]);
  const latestKey = useMemo(() => [...baseKey, "latest"], [baseKey]);

  const conversation = useQuery({
    queryKey: conversationKey(conversationId),
    enabled: Boolean(token),
    queryFn: () => fetchConversation(token!, conversationId),
    retry: (count, error) => !(error instanceof ApiError && error.status === 404) && count < 2,
  });
  const fallback = useRealtimeFallbackInterval(CONVERSATIONS_FALLBACK_REFETCH_MS);
  const pages = useInfiniteQuery({
    queryKey: messagesKey,
    enabled: Boolean(token) && conversation.isSuccess,
    initialPageParam: (anchor ? { around: anchor } : { cursor: null }) as MessagePageParam,
    queryFn: ({ pageParam }) => fetchConversationMessages(token!, conversationId, pageParam),
    getNextPageParam: (last): MessagePageParam | undefined => (last.next_cursor ? { cursor: last.next_cursor } : undefined),
    getPreviousPageParam: (first): MessagePageParam | undefined => (first.newer_cursor ? { after: first.newer_cursor } : undefined),
    refetchInterval: anchor ? false : fallback,
  });

  const loaded = pages.data?.pages;
  const shown = useMemo(() => shownMessages(loaded ?? [], pending), [loaded, pending]);
  const newestKey = anchor ? null : (shown[shown.length - 1]?.key ?? null);
  const itemsKey = `${shown.length}:${shown[0]?.key ?? ""}:${shown[shown.length - 1]?.key ?? ""}`;
  const { fetchNextPage, fetchPreviousPage, hasNextPage, hasPreviousPage } = pages;
  const {
    container: scrollContainer,
    onScroll,
    atBottom,
    unseen,
    day: floatingDay,
    flash,
    scrollToMessage,
    scrollToBottom,
  } = useChatScroll({
    itemsKey,
    newestKey,
    hasOlder: Boolean(hasNextPage),
    loadOlder: useCallback(() => fetchNextPage(), [fetchNextPage]),
    hasNewer: Boolean(anchor && hasPreviousPage),
    loadNewer: useCallback(() => fetchPreviousPage(), [fetchPreviousPage]),
  });

  // A search result: once its message is shown, put it in view.
  useEffect(() => {
    if (target && shown.some((item) => item.key === target) && scrollToMessage(target)) queueMicrotask(() => setTarget(null));
  }, [shown, target, scrollToMessage]);

  const replace = useCallback(
    (message: PersonMessage) =>
      queryClient.setQueriesData({ queryKey: baseKey }, (data: Pages | undefined) => (data ? { ...data, pages: replacedMessage(data.pages, message) } : data)),
    [baseKey, queryClient],
  );
  const sentMessages = useMemo(
    () => shown.flatMap((item) => (item.kind === "sent" ? [item.message] : [])),
    [shown],
  );
  useLiveLocationShare(sentMessages, (messageId, fix) => moveConversationLocation(token!, conversationId, messageId, fix).then(replace));
  const stopLive = (messageId: string) => void stopConversationLocation(token!, conversationId, messageId).then(replace).catch(() => undefined);

  // A refetch that brings back a pending send settles it.
  useEffect(() => {
    if (!loaded) return;
    queueMicrotask(() => setPending((current) => {
      const next = settledPending(current, loaded);
      return next.length === current.length ? current : next;
    }));
  }, [loaded]);

  const refreshLists = () => {
    void queryClient.invalidateQueries({ queryKey: CONVERSATION_LISTS_KEY });
    void queryClient.invalidateQueries({ queryKey: CONVERSATIONS_UNREAD_KEY, exact: true });
  };

  const markRead = useMutation({
    mutationFn: () => markConversationRead(token!, conversationId),
    onSuccess: (updated) => {
      queryClient.setQueryData(conversationKey(conversationId), updated);
      refreshLists();
    },
  });
  const markReadNow = markRead.mutate;
  const marking = markRead.isPending;
  const markFailed = markRead.isError;
  const unread = conversation.data?.unread ?? false;
  // On open, and whenever a new message makes it unread again (the realtime
  // event refetches the conversation). A failed mark is not retried in a loop.
  useEffect(() => {
    if (unread && token && !marking && !markFailed) markReadNow();
  }, [unread, token, marking, markFailed, markReadNow]);

  const send = useMutation({
    mutationFn: (item: PendingMessage) =>
      sendConversationMessage(token!, conversationId, item.body, item.client_operation_id, item.extras ?? {}),
    onSuccess: (message, item) => {
      queryClient.setQueryData(latestKey, (data: Pages | undefined) => withSent(data, message));
      setPending((current) => current.filter((entry) => entry.client_operation_id !== item.client_operation_id));
      // Replying to a request accepts it, so the folder may have changed.
      void queryClient.invalidateQueries({ queryKey: conversationKey(conversationId), exact: true });
      refreshLists();
    },
    onError: (_error, item) => {
      setPending((current) =>
        current.map((entry) => (entry.client_operation_id === item.client_operation_id ? { ...entry, status: "failed" } : entry)),
      );
    },
  });

  function submit() {
    const body = draft.trim();
    if (!compose.sendable(body) || body.length > MESSAGE_MAX_LENGTH || !token) return;
    const extras: MessageExtras = {
      media_ids: compose.extras.media_ids,
      location: compose.extras.location,
    };
    const item: PendingMessage = {
      client_operation_id: newOperationId(),
      body,
      created_at: new Date().toISOString(),
      status: "sending",
      extras,
    };
    setPending((current) => [...current, item]);
    setDraft("");
    compose.clear();
    // A send always shows at the end: leave a search result's page set.
    setAnchor(null);
    send.mutate(item);
  }

  function backToNewest() {
    if (anchor) {
      setAnchor(null);
      return;
    }
    scrollToBottom(true);
  }

  function retry(item: PendingMessage) {
    const again: PendingMessage = { ...item, status: "sending" };
    setPending((current) => current.map((entry) => (entry.client_operation_id === item.client_operation_id ? again : entry)));
    send.mutate(again);
  }

  function discard(item: PendingMessage) {
    setPending((current) => current.filter((entry) => entry.client_operation_id !== item.client_operation_id));
  }

  const { accept, decline } = useRequestActions();

  if (conversation.isPending) {
    return (
      <p className="text-sm" role="status" style={{ color: "var(--dim)" }}>
        {t("loading")}
      </p>
    );
  }
  if (conversation.isError || !conversation.data) {
    const missing = conversation.error instanceof ApiError && conversation.error.status === 404;
    return (
      <div data-testid="conversation-unavailable"><ErrorNotice>
        {missing ? t("unavailable") : localizeError(conversation.error, tUi)}
      </ErrorNotice></div>
    );
  }

  const current = conversation.data;
  const name = personLabel(current.person, t("someone"));
  const isRequest = current.folder === "requests" && !current.started_by_me;
  const tooLong = draft.trim().length > MESSAGE_MAX_LENGTH;
  const actionError = accept.error ?? decline.error;

  return (
    <div className="flex min-w-0 flex-col gap-4" data-testid="conversation-view">
      <div className="flex min-w-0 items-center justify-between gap-3">
      <Link
        href={`/people/${encodeURIComponent(current.person.id)}`}
        className="flex min-w-0 items-center gap-3 self-start rounded-2xl outline-none focus-visible:ring-2 focus-visible:ring-[var(--primary)]"
        aria-label={t("viewProfile", { name })}
      >
        <PersonAvatar name={name} url={current.person.avatar_url} personId={current.person.id} size={44} />
        <span className="min-w-0">
          <span className="flex min-w-0 items-center gap-2">
            <span className="truncate text-xl font-extrabold" style={{ color: "var(--text)" }}>
              {name}
            </span>
            {current.buddy ? <BuddyBadge /> : null}
          </span>
          {current.person.handle ? (
            <span className="block truncate text-xs" style={{ color: "var(--dim)" }}>
              @{current.person.handle}
            </span>
          ) : null}
        </span>
      </Link>
        <button
          type="button"
          onClick={() => setSearching((open) => !open)}
          aria-label={t("searchIn", { name })}
          aria-pressed={searching}
          className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full"
          style={{ border: "1px solid var(--border)", color: "var(--text)" }}
          data-testid="conversation-search-toggle"
        >
          <SearchIcon />
        </button>
      </div>

      {searching && token ? (
        <MessageSearch
          queryKey={conversationSearchKey(conversationId, "")}
          search={(text, cursor, signal) => searchConversation(token, conversationId, text, cursor, signal)}
          onJump={(hit) => {
            setTarget(hit.message_id);
            if (!scrollToMessage(hit.message_id)) setAnchor(hit.message_id);
          }}
          onClose={() => {
            setSearching(false);
            setAnchor(null);
          }}
          nameOf={(hit) => (hit.mine ? t("youShort") : name)}
          time={time}
        />
      ) : null}

      {isRequest ? (
        <section
          aria-label={t("requestTitle")}
          className="flex flex-col gap-3 rounded-2xl p-4"
          style={{ background: "var(--panel-raised)", border: "1px solid var(--border)" }}
          data-testid="conversation-request-banner"
        >
          <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>
            {t("requestBanner", { name })}
          </p>
          <p className="text-xs" style={{ color: "var(--text-soft)" }}>
            {t("requestBannerHint", { name })}
          </p>
          <RequestButtons
            busy={accept.isPending || decline.isPending}
            onAccept={() => accept.mutate(conversationId)}
            onDecline={() =>
              decline.mutate(conversationId, {
                onSuccess: () => (onDeclined ? onDeclined() : router.push(REQUESTS_HREF)),
              })
            }
          />
          {actionError ? (
            <ErrorNotice>
              {localizeError(actionError, tUi)}
            </ErrorNotice>
          ) : null}
        </section>
      ) : null}

      <section
        ref={scrollContainer}
        onScroll={onScroll}
        aria-label={t("chatWith", { name })}
        className="scroll-area relative flex h-[min(65dvh,40rem)] min-h-64 min-w-0 flex-col gap-2 overflow-y-auto rounded-2xl p-4"
        style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
        data-testid="conversation-messages"
      >
        <FloatingDay day={floatingDay} />
        {pages.isFetchingNextPage ? (
          <p className="self-center text-xs" role="status" style={{ color: "var(--dim)" }}>
            {t("loading")}
          </p>
        ) : null}
        {pages.isPending ? (
          <p className="text-sm" role="status" style={{ color: "var(--dim)" }}>
            {t("loading")}
          </p>
        ) : null}
        {pages.isError ? (
          <ErrorNotice>
            {localizeError(pages.error, tUi)}
          </ErrorNotice>
        ) : null}
        {!pages.isPending && shown.length === 0 ? (
          <p className="text-sm" style={{ color: "var(--muted)" }}>
            {t("chatEmpty", { name })}
          </p>
        ) : null}
        <ol className="flex min-w-0 flex-col gap-2" aria-live="polite">
          {shown.map((item) =>
            item.kind === "sent" ? (
              <Bubble
                key={item.key}
                id={item.message.id}
                day={dayKey(item.message.created_at)}
                flash={flash === item.message.id}
                mine={item.message.mine}
                body={item.message.body}
                meta={time(item.message.created_at)}
                extra={
                  <MessageAttachmentsView
                    attachments={item.message.attachments}
                    status={item.message.attachments_status}
                    author={item.message.mine ? t("youShort") : name}
                    mine={item.message.mine}
                    onStopLive={() => stopLive(item.message.id)}
                  />
                }
              />
            ) : (
              <Bubble
                key={item.key}
                day={dayKey(item.pending.created_at)}
                mine
                body={item.pending.body}
                extra={<PendingExtras extras={item.pending.extras} />}
                faded={item.pending.status === "sending"}
                meta={item.pending.status === "sending" ? t("sending") : t("failed")}
                failed={item.pending.status === "failed"}
                onRetry={() => retry(item.pending)}
                onDiscard={() => discard(item.pending)}
              />
            ),
          )}
        </ol>
        {!atBottom || anchor ? <JumpToNewest unseen={unseen} onClick={backToNewest} /> : null}
      </section>

      <MessageComposer
        value={draft}
        onChange={setDraft}
        onSend={submit}
        placeholder={t("placeholder")}
        sendLabel={t("send")}
        error={tooLong ? t("tooLong", { max: MESSAGE_MAX_LENGTH }) : null}
        canSend={compose.sendable(draft) && !tooLong}
        leading={compose.available ? <AttachButton compose={compose} /> : null}
        above={<ComposeAttachments compose={compose} />}
      />
    </div>
  );
}

/** A waiting message's location and how many uploads go with it (ADR-1090). */
function PendingExtras({ extras }: { extras?: MessageExtras }) {
  const t = useTranslations("MessageExtras");
  if (!extras) return null;
  const location: MessageAttachment[] = extras.location ? [{ kind: "location", ...extras.location, live_until: null }] : [];
  const uploads = extras.media_ids?.length ?? 0;
  return (
    <>
      {uploads ? (
        <span className="text-xs" style={{ color: "var(--dim)" }}>
          {t("attachedCount", { count: uploads })}
        </span>
      ) : null}
      {location.length ? <MessageAttachmentsView attachments={location} author="" mine={false} /> : null}
    </>
  );
}

function Bubble({
  id,
  day,
  flash = false,
  mine,
  body,
  meta,
  extra,
  faded = false,
  failed = false,
  onRetry,
  onDiscard,
}: {
  id?: string;
  day: string;
  flash?: boolean;
  mine: boolean;
  body: string;
  meta: string;
  extra?: React.ReactNode;
  faded?: boolean;
  failed?: boolean;
  onRetry?: () => void;
  onDiscard?: () => void;
}) {
  const t = useTranslations("Conversations");
  return (
    <li
      className={["flex min-w-0 max-w-[85%] flex-col gap-0.5 rounded-2xl transition-shadow", mine ? "self-end items-end" : "self-start items-start"].join(" ")}
      data-message-id={id}
      data-day={day}
      style={flash ? { boxShadow: "0 0 0 3px var(--primary)" } : undefined}
    >
      {extra}
      {body ? (
      <span
        className="max-w-full whitespace-pre-wrap break-words rounded-2xl px-3 py-2 text-sm"
        style={{
          background: mine ? "var(--primary)" : "var(--panel-raised)",
          color: mine ? "var(--primary-contrast)" : "var(--text)",
          opacity: faded ? 0.6 : 1,
          border: failed ? "1px solid var(--danger)" : undefined,
        }}
      >
        {body}
      </span>
      ) : null}
      <span className="flex items-center gap-2 text-[11px]" style={{ color: failed ? "var(--danger)" : "var(--dim)" }}>
        {meta}
        {failed ? (
          <>
            <button type="button" onClick={onRetry} className="min-h-6 font-semibold underline" style={{ color: "var(--text)" }}>
              {t("retry")}
            </button>
            <button type="button" onClick={onDiscard} className="min-h-6 font-semibold underline" style={{ color: "var(--dim)" }}>
              {t("discard")}
            </button>
          </>
        ) : null}
      </span>
    </li>
  );
}
