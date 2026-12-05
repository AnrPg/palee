"use client";

import { useId, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { Sheet, SheetButton } from "@/components/community/Sheet";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { useDebounced } from "@/hooks/useDebounced";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { giphySearchUrl, parseGiphyList, type GifSearchConfig, type GiphyGif } from "@/lib/giphy";

async function searchGiphy(config: GifSearchConfig, query: string, locale: string, signal: AbortSignal) {
  const response = await fetch(giphySearchUrl(config, query, locale), { signal, credentials: "omit", referrerPolicy: "no-referrer" });
  if (!response.ok) throw new Error(["giphy", response.status].join(" "));
  return parseGiphyList(await response.json());
}

function stillPreferred() {
  if (typeof window === "undefined") return true;
  return window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;
}

/**
 * «Αναζήτηση GIF» in compose (ADR-1070): trending GIFs first, then GIPHY's
 * search as the person types, safe rating only. The browser talks to GIPHY
 * directly (its terms forbid proxying), and the sheet says «Powered by
 * GIPHY». Picking one adds it to the post as `giphy:<id>`.
 */
export function GifSearchSheet({
  config,
  onPick,
  onClose,
}: {
  config: GifSearchConfig;
  onPick: (gif: GiphyGif) => void;
  onClose: () => void;
}) {
  const t = useTranslations("Media");
  const locale = useUiLocale();
  const labelId = useId();
  const fieldId = useId();
  const [query, setQuery] = useState("");
  const words = useDebounced(query.trim(), 300);
  const [still] = useState(stillPreferred);
  const results = useQuery({
    queryKey: ["giphy", "search", words, locale],
    queryFn: ({ signal }) => searchGiphy(config, words, locale, signal),
    staleTime: 5 * 60_000,
  });

  return (
    <Sheet labelId={labelId} title={t("gifSearch")} onClose={onClose} footer={<SheetButton onClick={onClose}>{t("cancel")}</SheetButton>}>
      <div className="flex flex-col gap-3">
        <label htmlFor={fieldId} className="sr-only">
          {t("gifSearchLabel")}
        </label>
        <input
          id={fieldId}
          type="search"
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          placeholder={t("gifSearchPlaceholder")}
          autoComplete="off"
          enterKeyHint="search"
          className="min-h-11 rounded-full px-4 text-base"
          style={{ background: "var(--panel-raised)", border: "1px solid var(--border)", color: "var(--text)" }}
        />
        <p className="text-xs font-bold" style={{ color: "var(--dim)" }} aria-live="polite">
          {words ? t("gifResultsFor", { query: words }) : t("gifTrending")}
        </p>
        {results.isError ? <ErrorNotice variant="field">{t("gifSearchError")}</ErrorNotice> : null}
        {results.isSuccess && results.data.length === 0 ? (
          <p className="text-sm" style={{ color: "var(--text-soft)" }}>{t("gifSearchEmpty")}</p>
        ) : null}
        <ul className="grid grid-cols-3 gap-1.5" aria-label={t("gifSearch")} aria-busy={results.isFetching}>
          {(results.data ?? []).map((gif) => (
            <li key={gif.id}>
              <button
                type="button"
                onClick={() => {
                  onPick(gif);
                  onClose();
                }}
                aria-label={gif.title || t("gifLabel")}
                className="block aspect-square w-full overflow-hidden rounded-xl focus-visible:outline-2 focus-visible:outline-offset-2"
                style={{ background: "var(--panel-raised)", outlineColor: "var(--primary)" }}
                data-testid="gif-result"
              >
                {still && gif.still ? (
                  // eslint-disable-next-line @next/next/no-img-element -- GIPHY's own media, loaded as GIPHY requires
                  <img src={gif.still} alt="" className="h-full w-full object-cover" referrerPolicy="no-referrer" />
                ) : (
                  <video src={gif.previewMp4} autoPlay muted loop playsInline className="h-full w-full object-cover" aria-hidden="true" />
                )}
              </button>
            </li>
          ))}
        </ul>
        <p className="self-center text-xs font-bold tracking-wide" style={{ color: "var(--dim)" }}>
          Powered by GIPHY
        </p>
      </div>
    </Sheet>
  );
}
