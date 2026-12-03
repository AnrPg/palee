import { MESSAGE_TOPICS, type MessageTopic } from "@/api/messaging";

/** ADR-282: a topic from a link (`/b/:slug/chat?topic=payment`), or none. */
export function parseChatTopic(value: string | null | undefined): MessageTopic | null {
  return MESSAGE_TOPICS.includes(value as MessageTopic) ? (value as MessageTopic) : null;
}

/** The person's chat with a box, the topic preset from where they pressed «Επικοινωνία με το box». */
export function boxChatHref(
  slug: string,
  topic: MessageTopic | null = null,
  draft: BoxChatDraft | null = null,
) {
  const path = `/b/${encodeURIComponent(slug)}/chat`;
  const params = new URLSearchParams();
  if (topic) params.set("topic", topic);
  if (draft) params.set("draft", draft);
  const query = params.toString();
  return query ? `${path}?${query}` : path;
}

/** Prefilled messages a link can ask for (`BoxChat`). */
export type BoxChatDraft = "join" | "appointment";
