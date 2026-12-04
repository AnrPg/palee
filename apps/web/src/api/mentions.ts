import { apiRequest } from "@/api/client";
import type { components, operations } from "@/api/generated/schema";

/** ADR-1040: the list under the caret, and «Αφαίρεση tag». */
export type MentionSuggestions = components["schemas"]["MentionSuggestions"];
export type MentionSuggestionPerson = MentionSuggestions["people"][number];
export type MentionSourceKind = NonNullable<
  NonNullable<operations["PaleeWeb.MentionController.suggest"]["parameters"]["query"]>["kind"]
>;

export const mentionSuggestKey = (kind: MentionSourceKind, q: string) => ["mentions", "suggest", kind, q] as const;

export function fetchMentionSuggestions(token: string, kind: MentionSourceKind, q: string) {
  const params = new URLSearchParams({ kind });
  if (q) params.set("q", q);
  return apiRequest<MentionSuggestions>(`/mentions/suggest?${params.toString()}`, { token });
}

/** Take your own tag off a text: its name stays as plain text, the notification goes. */
export async function untagMe(token: string, kind: MentionSourceKind, sourceId: string) {
  await apiRequest<void>(`/mentions/${encodeURIComponent(kind)}/${encodeURIComponent(sourceId)}`, {
    method: "DELETE",
    token,
  });
}
