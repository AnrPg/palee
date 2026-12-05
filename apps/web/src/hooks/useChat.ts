"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {useUiTranslations} from "@/i18n/ui";
import { useQueryClient } from "@tanstack/react-query";

import type { MessageLocationRequest } from "@/api/conversations";
import { type ChatMessage, type MessageTopic, type MessageType, fetchThreadMessages, markThreadRead } from "@/api/messaging";
import {
  deliverQueuedMessage,
  discardQueuedMessageOperation,
  type DisplayChatMessage,
  listQueuedMessageOperations,
  mergeMessagesWithPending,
  notifyOutboxChanged,
  OFFLINE_MESSAGE_OUTBOX_EVENT,
  operationToDisplayMessage,
  queueMessageOperation,
  recordMessageDeliveryFailure,
  removeQueuedMessageOperation,
  retryQueuedMessageOperation,
  type QueuedMessageOperation,
} from "@/lib/offline-message-outbox";
import { joinChannelWithPush, organizationTopic } from "@/lib/realtime";

interface TypingUser {
  user_id: string;
  nickname: string;
}

/** ADR-1090: what a message carries besides its text. */
export type ChatSendExtras = { mediaIds?: string[]; location?: MessageLocationRequest | null };

/** A page of history (the API's default is 50). */
const PAGE = 50;

interface UseChatOptions {
  threadId: string | null;
  accessToken: string | null;
  currentUserId: string | null;
}

interface UseChatReturn {
  messages: DisplayChatMessage[];
  typingUsers: TypingUser[];
  isLoading: boolean;
  sendMessage: (
    body: string,
    messageType?: MessageType,
    topic?: MessageTopic | null,
    extras?: ChatSendExtras,
  ) => Promise<DisplayChatMessage>;
  /** ADR-1090: puts a message the server answered (a live location moved, a search jump) in place. */
  upsertMessage: (message: ChatMessage) => void;
  /** ADR-1090: older messages, loaded as the reader scrolls up; false once at the first one. */
  loadOlder: () => Promise<boolean>;
  hasOlder: boolean;
  /** ADR-1090: shows the messages around one (a search result); newer ones load as the reader scrolls down. */
  jumpTo: (messageId: string) => Promise<boolean>;
  /** Newer messages after a jump; false once at the newest. */
  loadNewer: () => Promise<boolean>;
  /** True after a jump until the newest message is loaded again. */
  detached: boolean;
  /** Back to the newest messages after a jump. */
  backToLatest: () => Promise<void>;
  /** Re-enqueues a failed message with its original operation id (ADR-120). */
  retryMessage: (operationId: string) => Promise<void>;
  /** Removes a failed message from the device outbox; it is never sent. */
  discardMessage: (operationId: string) => Promise<void>;
  sendTypingStart: () => void;
  sendTypingStop: () => void;
}

export function useChat({ threadId, accessToken, currentUserId }: UseChatOptions): UseChatReturn {
  const i18n = useUiTranslations();
  const [serverMessages, setServerMessages] = useState<ChatMessage[]>([]);
  const [queuedMessages, setQueuedMessages] = useState<QueuedMessageOperation[]>([]);
  const [typingUsers, setTypingUsers] = useState<TypingUser[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [hasOlder, setHasOlder] = useState(false);
  const [detached, setDetached] = useState(false);
  const detachedRef = useRef(false);
  const queryClient = useQueryClient();

  const channelRef = useRef<ReturnType<typeof joinChannelWithPush> | null>(null);
  const accessTokenRef = useRef<string | null>(accessToken ?? null);
  const tokenReady = Boolean(accessToken);

  useEffect(() => {
    accessTokenRef.current = accessToken ?? null;
  }, [accessToken]);

  const messages = useMemo(
    () => mergeMessagesWithPending(serverMessages, queuedMessages),
    [queuedMessages, serverMessages],
  );

  const invalidateUnreadCount = useCallback(() => {
    void queryClient.invalidateQueries({ queryKey: ["messages", "unread"] });
  }, [queryClient]);

  // Load initial history via REST and mark existing messages as read
  useEffect(() => {
    if (!threadId || !accessToken) return;

    let cancelled = false;

    queueMicrotask(() => {
      if (cancelled) return;
      setIsLoading(true);
      Promise.allSettled([
        fetchThreadMessages(accessToken, threadId),
        currentUserId ? listQueuedMessageOperations(currentUserId, threadId) : Promise.resolve([]),
      ])
        .then(([serverResult, queueResult]) => {
          if (!cancelled) {
            const data = serverResult.status === "fulfilled" ? serverResult.value : null;
            const queued = queueResult.status === "fulfilled" ? queueResult.value : [];
            if (data) {
              setServerMessages(data.messages);
              setHasOlder(data.messages.length >= PAGE);
              detachedRef.current = false;
              setDetached(false);
            }
            setQueuedMessages(queued);
            setIsLoading(false);
            const lastMessage = data?.messages.at(-1);
            if (lastMessage) {
              void markThreadRead(accessToken, threadId, lastMessage.id).then(invalidateUnreadCount);
            }
          }
        })
        .catch(() => {
          if (!cancelled) setIsLoading(false);
        });
    });

    return () => {
      cancelled = true;
    };
  }, [threadId, accessToken, currentUserId, invalidateUnreadCount]);

  useEffect(() => {
    if (!threadId || !currentUserId) return;

    const refreshQueued = (event: Event) => {
      const detail = (event as CustomEvent<{ message: ChatMessage | null }>).detail;
      const deliveredMessage = detail?.message;
      if (deliveredMessage?.thread_id === threadId) {
        setServerMessages((previous) => upsertServerMessage(previous, deliveredMessage));
      }
      void listQueuedMessageOperations(currentUserId, threadId).then(setQueuedMessages);
    };

    window.addEventListener(OFFLINE_MESSAGE_OUTBOX_EVENT, refreshQueued);
    return () => window.removeEventListener(OFFLINE_MESSAGE_OUTBOX_EVENT, refreshQueued);
  }, [currentUserId, threadId]);

  const refetchOne = useCallback(async (thread: string, messageId: string) => {
    const token = accessTokenRef.current;
    if (!token) return;
    const page = await fetchThreadMessages(token, thread, { around_id: messageId, limit: 1 }).catch(() => null);
    const found = page?.messages.find((item) => item.id === messageId);
    if (found) setServerMessages((previous) => replaceServerMessage(previous, found));
  }, []);

  const upsertMessage = useCallback((message: ChatMessage) => {
    setServerMessages((previous) => replaceServerMessage(previous, message));
  }, []);

  const oldestId = serverMessages[0]?.id ?? null;
  const loadOlder = useCallback(async () => {
    const token = accessTokenRef.current;
    if (!threadId || !token || !oldestId) return false;
    const page = await fetchThreadMessages(token, threadId, { before_id: oldestId, limit: PAGE }).catch(() => null);
    if (!page) return true;
    setServerMessages((previous) => {
      const known = new Set(previous.map((item) => item.id));
      return [...page.messages.filter((item) => !known.has(item.id)), ...previous];
    });
    const more = page.messages.length >= PAGE;
    setHasOlder(more);
    return more;
  }, [oldestId, threadId]);

  const newestId = serverMessages.at(-1)?.id ?? null;

  const setDetachedState = useCallback((value: boolean) => {
    detachedRef.current = value;
    setDetached(value);
  }, []);

  const jumpTo = useCallback(
    async (messageId: string) => {
      const token = accessTokenRef.current;
      if (!threadId || !token) return false;
      if (serverMessages.some((item) => item.id === messageId)) return true;
      const page = await fetchThreadMessages(token, threadId, { around_id: messageId }).catch(() => null);
      if (!page?.messages.some((item) => item.id === messageId)) return false;
      setServerMessages(page.messages);
      setHasOlder(true);
      setDetachedState(true);
      return true;
    },
    [serverMessages, setDetachedState, threadId],
  );

  const loadNewer = useCallback(async () => {
    const token = accessTokenRef.current;
    if (!threadId || !token || !newestId || !detachedRef.current) return false;
    const page = await fetchThreadMessages(token, threadId, { after_id: newestId, limit: PAGE }).catch(() => null);
    if (!page) return true;
    setServerMessages((previous) => {
      const known = new Set(previous.map((item) => item.id));
      return [...previous, ...page.messages.filter((item) => !known.has(item.id))];
    });
    const more = page.messages.length >= PAGE;
    if (!more) setDetachedState(false);
    return more;
  }, [newestId, setDetachedState, threadId]);

  const backToLatest = useCallback(async () => {
    const token = accessTokenRef.current;
    if (!threadId || !token) return;
    const page = await fetchThreadMessages(token, threadId, { limit: PAGE }).catch(() => null);
    if (!page) return;
    setServerMessages(page.messages);
    setHasOlder(page.messages.length >= PAGE);
    setDetachedState(false);
  }, [setDetachedState, threadId]);

  // Connect Phoenix Channel
  useEffect(() => {
    const token = accessTokenRef.current;
    if (!threadId || !token) return;

    const topic = organizationTopic(token, `chat:thread:${threadId}`);
    if (!topic) return;

    const channel = joinChannelWithPush(token, topic, {
      new_message: (payload) => {
        const message = payload as ChatMessage & { has_attachments?: boolean };
        // After a jump the newest messages load by scrolling down, in order.
        if (detachedRef.current) return;
        setServerMessages((previous) => upsertServerMessage(previous, message));
        // ADR-1090: the event carries no attachments; fetch the message for them.
        if (message.has_attachments) void refetchOne(threadId, message.id);
        const readToken = accessTokenRef.current;
        if (message.sender_id !== currentUserId && readToken) {
          void markThreadRead(readToken, threadId, message.id).then(invalidateUnreadCount);
        }
      },
      message_updated: (payload) => {
        const { message_id: messageId } = (payload ?? {}) as { message_id?: string };
        if (messageId) void refetchOne(threadId, messageId);
      },
      typing: (payload) => {
        const { user_id, nickname, typing } = payload as {
          user_id: string;
          nickname: string;
          typing: boolean;
        };
        if (user_id === currentUserId) return;
        setTypingUsers((prev) =>
          typing
            ? prev.some((u) => u.user_id === user_id)
              ? prev
              : [...prev, { user_id, nickname }]
            : prev.filter((u) => u.user_id !== user_id),
        );
      },
    });

    channelRef.current = channel;

    return () => {
      channel.leave();
      channelRef.current = null;
    };
  }, [threadId, tokenReady, currentUserId, invalidateUnreadCount, refetchOne]);

  const deliverOperation = useCallback(
    async (operation: QueuedMessageOperation): Promise<DisplayChatMessage> => {
      if (!accessToken || !navigator.onLine) return operationToDisplayMessage(operation);

      try {
        const delivered = await deliverQueuedMessage(accessToken, operation);
        await removeQueuedMessageOperation(operation.operationId);
        setQueuedMessages((previous) =>
          previous.filter((item) => item.operationId !== operation.operationId),
        );
        setServerMessages((previous) => upsertServerMessage(previous, delivered));
        notifyOutboxChanged(delivered);
        return { ...delivered, delivery_status: "sent" as const };
      } catch (error) {
        const updated = await recordMessageDeliveryFailure(operation, error);
        setQueuedMessages((previous) =>
          previous.map((item) => (item.operationId === updated.operationId ? updated : item)),
        );
        return operationToDisplayMessage(updated);
      }
    },
    [accessToken],
  );

  const retryMessage = useCallback(
    async (operationId: string) => {
      const operation = queuedMessages.find((item) => item.operationId === operationId);
      if (!operation) return;

      const retried = await retryQueuedMessageOperation(operation);
      setQueuedMessages((previous) =>
        previous.map((item) => (item.operationId === operationId ? retried : item)),
      );
      await deliverOperation(retried);
    },
    [deliverOperation, queuedMessages],
  );

  const discardMessage = useCallback(async (operationId: string) => {
    await discardQueuedMessageOperation(operationId);
    setQueuedMessages((previous) => previous.filter((item) => item.operationId !== operationId));
  }, []);

  const sendMessage = useCallback(
    async (body: string, messageType: MessageType = "chat", topic: MessageTopic | null = null, extras: ChatSendExtras = {}) => {
      if (!threadId || !accessToken || !currentUserId) {
        throw new Error(i18n("chatDisconnectedError"));
      }

      const operation = await queueMessageOperation(
        currentUserId,
        threadId,
        body,
        messageType,
        topic,
        extras,
      );
      setQueuedMessages((previous) => [...previous, operation]);

      return deliverOperation(operation);
    },
    [accessToken, currentUserId, deliverOperation, i18n, threadId],
  );

  const sendTypingStart = useCallback(() => {
    void channelRef.current?.push<{ typing: boolean }>("typing_start", {}).catch(() => undefined);
  }, []);

  const sendTypingStop = useCallback(() => {
    void channelRef.current?.push<{ typing: boolean }>("typing_stop", {}).catch(() => undefined);
  }, []);

  return {
    messages,
    typingUsers,
    isLoading,
    sendMessage,
    retryMessage,
    discardMessage,
    sendTypingStart,
    sendTypingStop,
    upsertMessage,
    loadOlder,
    hasOlder,
    jumpTo,
    loadNewer,
    detached,
    backToLatest,
  };
}

/** Replaces a message in place (same id), or adds it when it is new. */
function replaceServerMessage(messages: ChatMessage[], incoming: ChatMessage) {
  return messages.some((message) => message.id === incoming.id)
    ? messages.map((message) => (message.id === incoming.id ? incoming : message))
    : upsertServerMessage(messages, incoming);
}

function upsertServerMessage(messages: ChatMessage[], incoming: ChatMessage) {
  const operationId =
    "client_operation_id" in incoming ? incoming.client_operation_id : undefined;
  const withoutDuplicate = messages.filter(
    (message) =>
      message.id !== incoming.id &&
      (!operationId ||
        !("client_operation_id" in message) ||
        message.client_operation_id !== operationId),
  );
  return [...withoutDuplicate, incoming];
}
