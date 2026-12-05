"use client";

import Link from "next/link";
import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { allConversationsSearchKey, searchAllConversations } from "@/api/conversations";
import { Snippet } from "@/components/messages/MessageSearch";
import { PersonAvatar } from "@/components/social/PersonAvatar";

import { useShortTime } from "./ConversationRow";
import { personLabel } from "./conversation-model";
import { useConversationsToken } from "./use-conversations";

/**
 * «Στα μηνύματα» (ADR-1090, q_all): what the inbox search finds inside your
 * conversations, newest first, each with the words around the match and
 * the person; a tap opens the conversation at that message.
 */
export function AllMessagesSearch({ term, onOpened }: { term: string; onOpened?: () => void }) {
  const t = useTranslations("MessageExtras");
  const tConversations = useTranslations("Conversations");
  const token = useConversationsToken();
  const time = useShortTime();
  const results = useQuery({
    queryKey: allConversationsSearchKey(term),
    enabled: Boolean(token) && term.length >= 2,
    queryFn: ({ signal }) => searchAllConversations(token!, term, null, signal),
    staleTime: 30_000,
  });
  const hits = results.data?.results ?? [];
  if (!hits.length) return null;
  const people = new Map((results.data?.conversations ?? []).map((conversation) => [conversation.id, conversation.person]));

  return (
    <section aria-label={t("inMessages")} data-testid="all-messages-search">
      <p className="px-4 pt-1 text-[11px] font-bold uppercase tracking-[0.14em]" style={{ color: "var(--dim)" }}>
        {t("inMessages")}
      </p>
      <ul>
        {hits.map((hit) => {
          const person = people.get(hit.conversation_id);
          const name = person ? personLabel(person, tConversations("someone")) : tConversations("someone");
          return (
            <li key={hit.message_id}>
              <Link
                href={`/messages/${encodeURIComponent(hit.conversation_id)}?message=${encodeURIComponent(hit.message_id)}`}
                onClick={onOpened}
                className="flex items-start gap-3 px-4 py-3"
              >
                {/* No personId: inside the link a tap opens the conversation, not the photo. */}
                <PersonAvatar name={name} url={person?.avatar_url} size={32} />
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="flex items-center justify-between gap-2 text-xs" style={{ color: "var(--dim)" }}>
                    <span className="truncate font-semibold" style={{ color: "var(--text)" }}>
                      {name}
                    </span>
                    <span className="shrink-0">{time(hit.created_at)}</span>
                  </span>
                  <span className="text-sm" style={{ color: "var(--text-soft)" }}>
                    {hit.mine ? tConversations("you", { text: "" }) : null}
                    <Snippet parts={hit.snippet} />
                  </span>
                </span>
              </Link>
            </li>
          );
        })}
      </ul>
    </section>
  );
}
