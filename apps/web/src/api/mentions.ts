import { apiRequest } from "@/api/client";
import type { components, operations } from "@/api/generated/schema";

/** ADR-1040: the list under the caret, and «Αφαίρεση tag». */
export type MentionSuggestions = components["schemas"]["MentionSuggestions"];
export type MentionSuggestionPerson = MentionSuggestions["people"][number];
export type MentionSuggestionBox = MentionSuggestions["organizations"][number];
export type MentionSuggestionClass = MentionSuggestions["classes"][number];
/** Where a text is written: may it take `@all`, and which box's classes `@class` offers. */
export type MentionContext = { all?: boolean; organizationSlug?: string | null };
export type MentionSourceKind = NonNullable<
  NonNullable<operations["PaleeWeb.MentionController.suggest"]["parameters"]["query"]>["kind"]
>;

export const mentionSuggestKey = (kind: MentionSourceKind, q: string, context: MentionContext = {}) =>
  ["mentions", "suggest", kind, q, Boolean(context.all), context.organizationSlug ?? null] as const;

export function fetchMentionSuggestions(token: string, kind: MentionSourceKind, q: string, context: MentionContext = {}) {
  const params = new URLSearchParams({ kind });
  if (q) params.set("q", q);
  if (context.all) params.set("all", "true");
  if (context.organizationSlug) params.set("organization_slug", context.organizationSlug);
  return apiRequest<MentionSuggestions>(`/mentions/suggest?${params.toString()}`, { token });
}

/** Take your own tag off a text: its name stays as plain text, the notification goes. */
export async function untagMe(token: string, kind: MentionSourceKind, sourceId: string) {
  await apiRequest<void>(`/mentions/${encodeURIComponent(kind)}/${encodeURIComponent(sourceId)}`, {
    method: "DELETE",
    token,
  });
}
