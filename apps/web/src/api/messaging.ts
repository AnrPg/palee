import { apiRequest } from "@/api/client";
import type { components, paths } from "@/api/generated/schema";

type ThreadsResponse =
  paths["/api/org/{organization_slug}/me/threads"]["get"]["responses"]["200"]["content"]["application/json"];
type MessagesResponse =
  paths["/api/org/{organization_slug}/me/threads/{id}/messages"]["get"]["responses"]["200"]["content"]["application/json"];
type MarkReadResponse =
  paths["/api/org/{organization_slug}/me/threads/{id}/read"]["post"]["responses"]["200"]["content"]["application/json"];

export type ChatThread = ThreadsResponse["threads"][number];
export type ChatParticipant = ChatThread["participants"][number];
export type ChatMessage = MessagesResponse["messages"][number];
export type MessageType = ChatMessage["message_type"];
export type ThreadContextType = ChatThread["context_type"];
/** What a message to or from the box is about (ADR-140 §6, ADR-282: «Προπόνηση» brings in a coach). */
export const MESSAGE_TOPICS = ["booking", "payment", "membership", "training", "facility"] as const;
export type MessageTopic = (typeof MESSAGE_TOPICS)[number];

export type SendMessageOptions = {
  messageType?: MessageType;
  clientOperationId?: string;
  topic?: MessageTopic | null;
  /** ADR-1090: your uploads, in order. */
  mediaIds?: string[];
  /** ADR-1090: a location (current, pinned or live). */
  location?: components["schemas"]["MessageLocationRequest"] | null;
};

export type ThreadMessageSearchPage = components["schemas"]["ThreadMessageSearchPage"];
export type ThreadMessageSearchHit = components["schemas"]["ThreadMessageSearchHit"];

export async function fetchThreads(token: string, contextType?: ThreadContextType) {
  const qs = contextType ? `?context_type=${contextType}` : "";
  return apiRequest<ThreadsResponse>(`/me/threads${qs}`, { token });
}

/** One thread I take part in, e.g. when a link opens it before the list has it. */
export async function fetchThread(token: string, threadId: string) {
  return apiRequest<{ thread: ChatThread }>(`/me/threads/${encodeURIComponent(threadId)}`, { token });
}

export async function createDirectThread(token: string, participantId: string) {
  return apiRequest<{ thread: ChatThread }>("/me/threads", {
    method: "POST",
    token,
    body: { context_type: "direct", participant_id: participantId },
  });
}

export async function getOrCreateContextThread(
  token: string,
  contextType: "assignment" | "class_slot" | "box",
  contextId: string,
) {
  return apiRequest<{ thread: ChatThread }>("/me/threads", {
    method: "POST",
    token,
    body: { context_type: contextType, context_id: contextId },
  });
}

export async function fetchThreadMessages(
  token: string,
  threadId: string,
  params: { limit?: number; before_id?: string; after_id?: string; around_id?: string } = {},
) {
  const qs = new URLSearchParams(
    Object.entries(params)
      .filter(([, v]) => v !== undefined)
      .map(([k, v]) => [k, String(v)]),
  ).toString();

  return apiRequest<{ messages: ChatMessage[] }>(
    `/me/threads/${threadId}/messages${qs ? `?${qs}` : ""}`,
    { token },
  );
}

export async function sendMessage(
  token: string,
  threadId: string,
  body: string,
  { messageType = "chat", clientOperationId, topic, mediaIds, location }: SendMessageOptions = {},
) {
  return apiRequest<{ message: ChatMessage }>(`/me/threads/${threadId}/messages`, {
    method: "POST",
    token,
    body: {
      body,
      message_type: messageType,
      ...(clientOperationId ? { client_operation_id: clientOperationId } : {}),
      ...(topic ? { topic } : {}),
      ...(mediaIds?.length ? { media_ids: mediaIds } : {}),
      ...(location ? { location } : {}),
    },
  }).then((response) => response.message);
}

/** ADR-1090: the thread's messages that hold `text` anywhere inside a word, newest first. */
export function searchThreadMessages(token: string, threadId: string, text: string, cursor?: string | null, signal?: AbortSignal) {
  const qs = new URLSearchParams({ q: text, ...(cursor ? { cursor } : {}) }).toString();
  return apiRequest<ThreadMessageSearchPage>(`/me/threads/${threadId}/search?${qs}`, { token, signal });
}

/** ADR-1090: the newest position of your live location in a thread. */
export async function moveThreadLocation(
  token: string,
  threadId: string,
  messageId: string,
  fix: components["schemas"]["MessageLiveLocationRequest"],
) {
  return apiRequest<{ message: ChatMessage }>(`/me/threads/${threadId}/messages/${messageId}/location`, {
    method: "PUT",
    token,
    body: fix,
    native: true,
  }).then((response) => response.message);
}

/** ADR-1090: stop sharing your live location in a thread now. */
export async function stopThreadLocation(token: string, threadId: string, messageId: string) {
  return apiRequest<{ message: ChatMessage }>(`/me/threads/${threadId}/messages/${messageId}/location`, {
    method: "DELETE",
    token,
  }).then((response) => response.message);
}

/** ADR-282: a coach the box's inbox may bring into a box thread. */
export type CoachCandidate = {
  id: string;
  nickname: string | null;
  avatar_url: string | null;
  coaches_person: boolean;
  in_thread: boolean;
};

export async function fetchCoachCandidates(token: string, threadId: string) {
  return apiRequest<{ coaches: CoachCandidate[] }>(`/me/threads/${threadId}/coaches`, { token }).then(
    (response) => response.coaches,
  );
}

/** «Φέρε τον coach» (ADR-282). */
export async function bringCoach(token: string, threadId: string, userId: string) {
  return apiRequest<{ thread: ChatThread }>(`/me/threads/${threadId}/coaches`, {
    method: "POST",
    token,
    body: { user_id: userId },
  }).then((response) => response.thread);
}

/** ADR-282: the box stops (or starts again) hearing from a newcomer. */
export async function setBoxSenderBlocked(token: string, threadId: string, blocked: boolean) {
  return apiRequest<{ blocked: boolean }>(`/me/threads/${threadId}/block`, {
    method: blocked ? "PUT" : "DELETE",
    token,
  });
}

export async function markThreadRead(token: string, threadId: string, lastMessageId: string) {
  return apiRequest<MarkReadResponse>(`/me/threads/${threadId}/read`, {
    method: "POST",
    token,
    body: { message_id: lastMessageId },
  });
}

export async function fetchUnreadCount(token: string, organizationSlug?: string | null) {
  const path = organizationSlug
    ? `/org/${encodeURIComponent(organizationSlug)}/me/threads/unread-count`
    : "/me/threads/unread-count";

  return apiRequest<{ unread_count: number }>(path, { token });
}

export async function searchUsers(token: string, query: string) {
  // ADR-187: `nickname` is the display name; `handle` tells same-named people apart.
  // ADR-1011: `role` only for staff of the box; members get null.
  return apiRequest<{
    users: { id: string; nickname: string; handle?: string | null; avatar_url?: string | null; role?: string | null }[];
  }>(
    `/me/search/users?q=${encodeURIComponent(query)}`,
    { token },
  );
}
