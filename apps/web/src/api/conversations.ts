import { apiRequest, requiredField } from "@/api/client";
import type { components } from "@/api/generated/schema";

/**
 * Person-to-person conversations (ADR-193 §3): one per pair of people,
 * account-scoped (no gym), with the person's inbox and message requests.
 * Separate from the gym's threads (`/me/threads`), which stay the box's and
 * the coach's. Every call is sent in the personal session (`scope:
 * "account"`), never under `/org/:slug`, so people without a gym can write.
 */
export type PersonConversation = components["schemas"]["PersonConversation"];
export type PersonConversationPage = components["schemas"]["PersonConversationPage"];
export type PersonConversationUnreadCount = components["schemas"]["PersonConversationUnreadCount"];
export type PersonMessage = components["schemas"]["PersonMessage"];
export type PersonMessagePage = components["schemas"]["PersonMessagePage"];
export type ConversationFolder = PersonConversation["folder"];
export type ConversationPerson = PersonConversation["person"];
export type PeopleSearchPerson = components["schemas"]["PeopleSearchPerson"];
/** ADR-1090: an upload or a location a message carries. */
export type MessageAttachment = components["schemas"]["MessageAttachment"];
export type MessageLocationRequest = components["schemas"]["MessageLocationRequest"];
export type MessageLiveLocationRequest = components["schemas"]["MessageLiveLocationRequest"];
export type PersonMessageSearchPage = components["schemas"]["PersonMessageSearchPage"];
export type PersonMessageSearchHit = components["schemas"]["PersonMessageSearchHit"];
export type SearchSnippetPart = components["schemas"]["SearchSnippetPart"];
/** What a message carries besides its text (ADR-1090). */
export type MessageExtras = { media_ids?: string[]; location?: MessageLocationRequest | null };

export const CONVERSATION_FOLDERS: ConversationFolder[] = ["inbox", "requests"];

export const CONVERSATIONS_KEY = ["my", "conversations"] as const;
export const CONVERSATION_LISTS_KEY = [...CONVERSATIONS_KEY, "list"] as const;
export const CONVERSATIONS_UNREAD_KEY = [...CONVERSATIONS_KEY, "unread"] as const;
export const PEOPLE_SEARCH_KEY = ["people-search"] as const;

export const conversationListKey = (folder: ConversationFolder) => [...CONVERSATION_LISTS_KEY, folder] as const;
export const conversationKey = (conversationId: string) => [...CONVERSATIONS_KEY, "one", conversationId] as const;
export const conversationMessagesKey = (conversationId: string) => [...conversationKey(conversationId), "messages"] as const;
export const peopleSearchKey = (query: string) => [...PEOPLE_SEARCH_KEY, query] as const;
export const conversationSearchKey = (conversationId: string, text: string) =>
  [...conversationKey(conversationId), "search", text] as const;
export const allConversationsSearchKey = (text: string) => [...CONVERSATIONS_KEY, "search", text] as const;

const id = (value: string) => encodeURIComponent(value);

function query(params: Record<string, string | number | null | undefined>) {
  const search = new URLSearchParams();
  Object.entries(params).forEach(([name, value]) => {
    if (value !== null && value !== undefined && value !== "") search.set(name, String(value));
  });
  const text = search.toString();
  return text ? `?${text}` : "";
}

export function fetchConversations(
  token: string,
  folder: ConversationFolder = "inbox",
  cursor?: string | null,
  limit?: number,
) {
  return apiRequest<PersonConversationPage>(`/me/conversations${query({ folder, cursor, limit })}`, { token, scope: "account" });
}

export function fetchConversationUnreadCount(token: string) {
  return apiRequest<PersonConversationUnreadCount>("/me/conversations/unread-count", { token, scope: "account" });
}

/** Opens the conversation with a person, or finds the one that exists. */
export async function openConversation(token: string, personId: string) {
  return (
    await apiRequest<{ conversation: PersonConversation }>("/me/conversations", {
      method: "POST",
      token,
      scope: "account",
      body: { person_id: personId },
    })
  ).conversation;
}

export async function fetchConversation(token: string, conversationId: string) {
  return requiredField((await apiRequest<{ conversation: PersonConversation }>(`/me/conversations/${id(conversationId)}`, { token, scope: "account" }))
    .conversation, "conversation");
}

/**
 * Where a page of messages starts (ADR-1090): `cursor` pages back in time
 * (`next_cursor`), `after` forward (`newer_cursor`), `around` is the page
 * around one message (a search result).
 */
export type MessagePageParam = { cursor?: string | null; after?: string | null; around?: string | null };

/** A page of messages, newest first; `next_cursor` pages back in time, `newer_cursor` forward. */
export function fetchConversationMessages(token: string, conversationId: string, page: MessagePageParam | string | null = null) {
  const param = typeof page === "string" || page === null ? { cursor: page } : page;
  return apiRequest<PersonMessagePage>(`/me/conversations/${id(conversationId)}/messages${query(param)}`, {
    token,
    scope: "account",
  });
}

/** A retry with the same `clientOperationId` is answered with the message already written. */
export async function sendConversationMessage(
  token: string,
  conversationId: string,
  body: string,
  clientOperationId: string,
  extras: MessageExtras = {},
) {
  return (
    await apiRequest<{ message: PersonMessage }>(`/me/conversations/${id(conversationId)}/messages`, {
      method: "POST",
      token,
      scope: "account",
      body: {
        body,
        client_operation_id: clientOperationId,
        ...(extras.media_ids?.length ? { media_ids: extras.media_ids } : {}),
        ...(extras.location ? { location: extras.location } : {}),
      },
    })
  ).message;
}

/** ADR-1090: the messages of one conversation that hold `text` anywhere inside a word, newest first. */
export function searchConversation(token: string, conversationId: string, text: string, cursor?: string | null, signal?: AbortSignal) {
  return apiRequest<PersonMessageSearchPage>(`/me/conversations/${id(conversationId)}/search${query({ q: text, cursor })}`, {
    token,
    scope: "account",
    signal,
  });
}

/** ADR-1090: the same across all your conversations; `conversations` names them. */
export function searchAllConversations(token: string, text: string, cursor?: string | null, signal?: AbortSignal) {
  return apiRequest<PersonMessageSearchPage>(`/me/conversations/search${query({ q: text, cursor })}`, { token, scope: "account", signal });
}

/** ADR-1090: the newest position of your live location. */
export async function moveConversationLocation(token: string, conversationId: string, messageId: string, fix: MessageLiveLocationRequest) {
  return (
    await apiRequest<{ message: PersonMessage }>(`/me/conversations/${id(conversationId)}/messages/${id(messageId)}/location`, {
      method: "PUT",
      token,
      scope: "account",
      body: fix,
      native: true,
    })
  ).message;
}

/** ADR-1090: stop sharing your live location now. */
export async function stopConversationLocation(token: string, conversationId: string, messageId: string) {
  return (
    await apiRequest<{ message: PersonMessage }>(`/me/conversations/${id(conversationId)}/messages/${id(messageId)}/location`, {
      method: "DELETE",
      token,
      scope: "account",
    })
  ).message;
}

async function conversationAction(token: string, conversationId: string, action: "read" | "accept") {
  return (
    await apiRequest<{ conversation: PersonConversation }>(`/me/conversations/${id(conversationId)}/${action}`, {
      method: "POST",
      token,
      scope: "account",
    })
  ).conversation;
}

export const markConversationRead = (token: string, conversationId: string) => conversationAction(token, conversationId, "read");
export const acceptConversation = (token: string, conversationId: string) => conversationAction(token, conversationId, "accept");

/** Declines a request: it disappears for you, and the sender is not told. */
export async function declineConversation(token: string, conversationId: string) {
  await apiRequest<void>(`/me/conversations/${id(conversationId)}/decline`, { method: "POST", token, scope: "account" });
}

/** People search across Palee (ADR-193 §4), ranked by shared clubs, Buddies, follows, nearby, public. */
export async function searchPeople(token: string, text: string, signal?: AbortSignal) {
  return (await apiRequest<{ people: PeopleSearchPerson[] }>(`/people-search${query({ q: text })}`, { token, scope: "account", signal }))
    .people ?? [];
}
