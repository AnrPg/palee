"use client";

import { useId, useState, type KeyboardEvent } from "react";
import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { Sheet, SheetButton } from "@/components/community/Sheet";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { useDebounced } from "@/hooks/useDebounced";
import { useUiLocale } from "@/i18n/use-ui-locale";
import type { GifLibraryConfig, LibraryGif } from "@/lib/gif-library";
import { gifAdapter } from "@/lib/gif-providers";

async function searchLibrary(library: GifLibraryConfig, query: string, locale: string, signal: AbortSignal) {
  const adapter = gifAdapter(library.provider);
  const response = await fetch(adapter.searchUrl(library, query, locale), { signal, credentials: "omit", referrerPolicy: "no-referrer" });
  if (!response.ok) throw new Error([library.provider, response.status].join(" "));
  return adapter.parseList(await response.json());
}

function stillPreferred() {
  if (typeof window === "undefined") return true;
  return window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;
}

// The library last searched, so the sheet opens where the person left it.
const LAST_LIBRARY_KEY = "palee.gifLibrary";

function lastLibrary(libraries: GifLibraryConfig[]): string {
  let saved: string | null = null;
  try {
    saved = window.localStorage.getItem(LAST_LIBRARY_KEY);
  } catch {
    saved = null;
  }
  return libraries.some((library) => library.id === saved) ? saved! : libraries[0].id;
}

function remember(id: string) {
  try {
    window.localStorage.setItem(LAST_LIBRARY_KEY, id);
  } catch {
    // Private mode: the sheet simply opens on the first library next time.
  }
}

/**
 * «Αναζήτηση GIF» in compose (ADR-1070, ADR-1075): one tab per library the
 * server offers (GIPHY, KLIPY, «Ελληνικά»), each with its own results
 * (KLIPY's rules keep providers apart), trending first, then the library's
 * search as the person types, PG-13 at most. The browser talks to the
 * provider directly (their terms forbid proxying), the sheet names it
 * («Powered by …») and uses the placeholder it requires. Picking a GIF adds
 * it to the post as `<provider>:<id>`.
 */
export function GifSearchSheet({
  libraries,
  onPick,
  onClose,
}: {
  libraries: GifLibraryConfig[];
  onPick: (gif: LibraryGif) => void;
  onClose: () => void;
}) {
  const t = useTranslations("Media");
  const locale = useUiLocale();
  const labelId = useId();
  const fieldId = useId();
  const panelId = useId();
  const [query, setQuery] = useState("");
  const [libraryId, setLibraryId] = useState(() => lastLibrary(libraries));
  const library = libraries.find((entry) => entry.id === libraryId) ?? libraries[0];
  const adapter = gifAdapter(library.provider);
  const words = useDebounced(query.trim(), 300);
  const [still] = useState(stillPreferred);
  const results = useQuery({
    queryKey: ["gif-library", library.id, "search", words, locale],
    queryFn: ({ signal }) => searchLibrary(library, words, locale, signal),
    staleTime: 5 * 60_000,
  });

  const choose = (id: string) => {
    setLibraryId(id);
    remember(id);
  };
  const tabLabel = (entry: GifLibraryConfig) => (entry.id === "klipy_gr" ? t("gifLibraryGreek") : gifAdapter(entry.provider).name);
  const onTabKey = (event: KeyboardEvent<HTMLButtonElement>, index: number) => {
    const step = event.key === "ArrowRight" ? 1 : event.key === "ArrowLeft" ? -1 : 0;
    if (!step) return;
    event.preventDefault();
    const next = libraries[(index + step + libraries.length) % libraries.length];
    choose(next.id);
    document.getElementById(`${panelId}-tab-${next.id}`)?.focus();
  };

  return (
    <Sheet labelId={labelId} title={t("gifSearch")} onClose={onClose} footer={<SheetButton onClick={onClose}>{t("cancel")}</SheetButton>}>
      <div className="flex flex-col gap-3">
        {libraries.length > 1 ? (
          <div
            role="tablist"
            aria-label={t("gifLibraries")}
            className="grid gap-1 rounded-2xl p-1"
            style={{ gridTemplateColumns: `repeat(${libraries.length}, minmax(0, 1fr))`, background: "var(--panel)", border: "1px solid var(--border)" }}
          >
            {libraries.map((entry, index) => (
              <button
                key={entry.id}
                id={`${panelId}-tab-${entry.id}`}
                type="button"
                role="tab"
                aria-selected={entry.id === library.id}
                aria-controls={panelId}
                tabIndex={entry.id === library.id ? 0 : -1}
                onClick={() => choose(entry.id)}
                onKeyDown={(event) => onTabKey(event, index)}
                className="min-h-11 truncate rounded-xl px-3 text-sm font-semibold"
                style={entry.id === library.id ? { background: "var(--primary)", color: "var(--primary-contrast)" } : { color: "var(--text-soft)" }}
                data-testid="gif-library-tab"
              >
                {tabLabel(entry)}
              </button>
            ))}
          </div>
        ) : null}
        <div id={panelId} role={libraries.length > 1 ? "tabpanel" : undefined} aria-labelledby={libraries.length > 1 ? `${panelId}-tab-${library.id}` : undefined} className="flex flex-col gap-3">
          <label htmlFor={fieldId} className="sr-only">
            {t("gifSearchLabel")}
          </label>
          <input
            id={fieldId}
            type="search"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder={adapter.requiredPlaceholder ?? t("gifSearchPlaceholder")}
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
                    // eslint-disable-next-line @next/next/no-img-element -- the provider's own media, loaded as it requires
                    <img src={gif.still} alt="" className="h-full w-full object-cover" referrerPolicy="no-referrer" />
                  ) : (
                    <video src={gif.previewMp4} autoPlay muted loop playsInline className="h-full w-full object-cover" aria-hidden="true" />
                  )}
                </button>
              </li>
            ))}
          </ul>
          <p className="self-center text-xs font-bold tracking-wide" style={{ color: "var(--dim)" }}>
            {["Powered by", adapter.name].join(" ")}
          </p>
        </div>
      </div>
    </Sheet>
  );
}
