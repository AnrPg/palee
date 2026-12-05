"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { useInfiniteQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import type { SearchSnippetPart } from "@/api/conversations";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { SearchIcon } from "@/components/ui/SearchIcon";
import { localizeError } from "@/i18n/presentation";
import { useUiTranslations } from "@/i18n/ui";
import { searchStep, SEARCH_DEBOUNCE_MS, SEARCH_MIN_LENGTH } from "@/lib/message-search";

export type SearchHit = {
  message_id: string;
  mine: boolean;
  created_at: string;
  field: "body" | "attachment";
  attachment_kind?: string | null;
  snippet: SearchSnippetPart[];
};
export type SearchPage<H extends SearchHit> = { results: H[]; next_cursor?: string | null };

/** The snippet with the typed text marked. */
export function Snippet({ parts }: { parts: SearchSnippetPart[] }) {
  return (
    <>
      {parts.map((part, index) =>
        part.match ? (
          <mark key={index} className="rounded px-0.5 font-semibold" style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}>
            {part.text}
          </mark>
        ) : (
          <span key={index}>{part.text}</span>
        ),
      )}
    </>
  );
}

/**
 * Search inside one conversation (ADR-1090, mockup pick B): type 2+
 * characters (any part of a word, accents and case ignored, file and place
 * names too), see the results with the words around them, tap one to go to
 * the message, then step through the others with «3 από 12 ↑↓».
 */
export function MessageSearch<H extends SearchHit>({
  queryKey,
  search,
  onJump,
  onClose,
  nameOf,
  time,
}: {
  queryKey: readonly unknown[];
  search: (text: string, cursor: string | null, signal: AbortSignal) => Promise<SearchPage<H>>;
  onJump: (hit: H) => void;
  onClose: () => void;
  nameOf: (hit: H) => string;
  time: (iso: string) => string;
}) {
  const t = useTranslations("MessageExtras");
  const tUi = useUiTranslations();
  const [text, setText] = useState("");
  const [term, setTerm] = useState("");
  const [index, setIndex] = useState<number | null>(null);
  const field = useRef<HTMLInputElement>(null);

  useEffect(() => field.current?.focus(), []);
  useEffect(() => {
    const next = text.trim();
    const timer = window.setTimeout(() => {
      setTerm(next.length >= SEARCH_MIN_LENGTH ? next : "");
      setIndex(null);
    }, SEARCH_DEBOUNCE_MS);
    return () => window.clearTimeout(timer);
  }, [text]);

  const pages = useInfiniteQuery({
    queryKey: [...queryKey, term],
    enabled: term.length >= SEARCH_MIN_LENGTH,
    initialPageParam: null as string | null,
    queryFn: ({ pageParam, signal }) => search(term, pageParam, signal),
    getNextPageParam: (last) => last.next_cursor ?? undefined,
  });
  const hits = useMemo(() => pages.data?.pages.flatMap((page) => page.results) ?? [], [pages.data]);
  const more = Boolean(pages.hasNextPage);

  function go(next: number) {
    const hit = hits[next];
    if (!hit) return;
    setIndex(next);
    onJump(hit);
  }

  async function step(direction: "older" | "newer") {
    if (index === null) return;
    const next = searchStep(index, hits.length, direction, more);
    if (next === null) return;
    if (next >= hits.length) {
      const result = await pages.fetchNextPage();
      const loaded = result.data?.pages.flatMap((page) => page.results) ?? [];
      const hit = loaded[next];
      if (hit) {
        setIndex(next);
        onJump(hit);
      }
      return;
    }
    go(next);
  }

  const stepping = index !== null;
  const total = `${hits.length}${more ? "+" : ""}`;

  return (
    <div className="flex flex-col gap-2" data-testid="message-search">
      <div className="flex items-center gap-2">
        <span className="relative flex min-w-0 flex-1 items-center">
          <span className="pointer-events-none absolute start-3" style={{ color: "var(--dim)" }}>
            <SearchIcon />
          </span>
          <input
            ref={field}
            type="search"
            value={text}
            onChange={(event) => setText(event.target.value)}
            placeholder={t("searchPlaceholder")}
            aria-label={t("searchPlaceholder")}
            className="min-h-11 w-full rounded-full py-2 ps-10 pe-3 text-sm outline-none"
            style={{ background: "var(--card)", color: "var(--text)", border: "1px solid var(--border-strong)" }}
          />
        </span>
        <button
          type="button"
          onClick={onClose}
          className="min-h-11 shrink-0 rounded-full px-3 text-sm font-semibold"
          style={{ color: "var(--text-soft)" }}
        >
          {t("searchClose")}
        </button>
      </div>

      {stepping ? (
        <div className="flex items-center gap-2 rounded-full px-3 py-1" style={{ background: "var(--panel-raised)", border: "1px solid var(--border)" }}>
          <span className="flex-1 text-sm font-semibold tabular-nums" style={{ color: "var(--text)" }} role="status">
            {t("searchPosition", { position: index + 1, total })}
          </span>
          <button
            type="button"
            onClick={() => void step("older")}
            disabled={searchStep(index, hits.length, "older", more) === null}
            aria-label={t("searchOlder")}
            className="flex h-10 w-10 items-center justify-center rounded-full text-lg disabled:opacity-30"
            style={{ color: "var(--text)" }}
          >
            ↑
          </button>
          <button
            type="button"
            onClick={() => void step("newer")}
            disabled={searchStep(index, hits.length, "newer", more) === null}
            aria-label={t("searchNewer")}
            className="flex h-10 w-10 items-center justify-center rounded-full text-lg disabled:opacity-30"
            style={{ color: "var(--text)" }}
          >
            ↓
          </button>
          <button type="button" onClick={() => setIndex(null)} className="min-h-10 rounded-full px-2 text-xs font-semibold underline" style={{ color: "var(--text-soft)" }}>
            {t("searchList")}
          </button>
        </div>
      ) : term ? (
        <div className="max-h-[50dvh] overflow-y-auto rounded-2xl" style={{ background: "var(--panel)", border: "1px solid var(--border)" }}>
          {pages.isPending ? (
            <p role="status" className="p-3 text-sm" style={{ color: "var(--dim)" }}>
              {t("searching")}
            </p>
          ) : pages.isError ? (
            <div className="p-3">
              <ErrorNotice>{localizeError(pages.error, tUi)}</ErrorNotice>
            </div>
          ) : hits.length === 0 ? (
            <p className="p-3 text-sm" style={{ color: "var(--muted)" }}>
              {t("searchNothing", { text: term })}
            </p>
          ) : (
            <ul aria-label={t("searchResults")}>
              {hits.map((hit, position) => (
                <li key={hit.message_id} style={{ borderTop: position ? "1px solid var(--border)" : undefined }}>
                  <button type="button" onClick={() => go(position)} className="flex w-full flex-col gap-0.5 px-3 py-2 text-start" data-testid="message-search-hit">
                    <span className="flex items-center justify-between gap-2 text-xs" style={{ color: "var(--dim)" }}>
                      <span className="truncate font-semibold">{nameOf(hit)}</span>
                      <span className="shrink-0">{time(hit.created_at)}</span>
                    </span>
                    <span className="text-sm" style={{ color: "var(--text)" }}>
                      {hit.field === "attachment" ? <span aria-hidden="true">{hit.attachment_kind === "location" ? "📍 " : "📎 "}</span> : null}
                      <Snippet parts={hit.snippet} />
                    </span>
                  </button>
                </li>
              ))}
              {more ? (
                <li>
                  <button
                    type="button"
                    onClick={() => void pages.fetchNextPage()}
                    disabled={pages.isFetchingNextPage}
                    className="min-h-11 w-full text-sm font-semibold"
                    style={{ color: "var(--primary)", borderTop: "1px solid var(--border)" }}
                  >
                    {t("searchMore")}
                  </button>
                </li>
              ) : null}
            </ul>
          )}
        </div>
      ) : text.trim().length > 0 ? (
        <p className="px-1 text-xs" style={{ color: "var(--dim)" }}>
          {t("searchMin", { count: SEARCH_MIN_LENGTH })}
        </p>
      ) : null}
    </div>
  );
}
