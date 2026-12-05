/**
 * GIF libraries in posts (ADR-1070, ADR-1075): GIPHY and KLIPY (KLIPY also
 * as «Ελληνικά», its results for Greece). Their terms forbid caching,
 * storing or proxying their media, so the browser searches each library
 * itself, a post keeps only `<provider>:<id>`, and readers load the GIF from
 * the provider by id, with the provider named where it is picked and shown.
 *
 * Each provider is one adapter (`giphy.ts`, `klipy.ts`) behind
 * `GifProviderAdapter`; everything else (compose, the search sheet, the
 * feed) speaks only `GifLibraryConfig` and `LibraryGif`. Pure, so it is
 * tested.
 */

export const GIF_PROVIDERS = ["giphy", "klipy"] as const;
export type GifProvider = (typeof GIF_PROVIDERS)[number];

/** MPA-style ratings; each adapter maps one to its provider's parameter. */
export const GIF_RATINGS = ["g", "pg", "pg-13", "r"] as const;
export type GifRating = (typeof GIF_RATINGS)[number];

/** One library the server offers (`gif_libraries` of the media capabilities). */
export type GifLibraryConfig = {
  /** Stable tab id: `giphy`, `klipy`, `klipy_gr`. */
  id: string;
  provider: GifProvider;
  api_key: string;
  rating: GifRating;
  /** Country (ISO 3166-1 alpha-2) whose results to ask for; null: the reader's own. */
  locale: string | null;
};

/** One GIF as compose and the feed need it, whatever library it came from. */
export type LibraryGif = {
  provider: GifProvider;
  /** The provider's id (GIPHY) or slug (KLIPY), as the post keeps it. */
  id: string;
  title: string;
  /** Who made it, for attribution; empty when the provider has none. */
  author: string;
  /** Small looping MP4 for the picker grid. */
  previewMp4: string;
  /** The MP4 shown in a post. */
  mp4: string;
  /** A still frame (poster, and what reduced motion shows). */
  still: string;
  width: number;
  height: number;
};

/** What one provider needs: its requests, its answers and its attribution. */
export type GifProviderAdapter = {
  provider: GifProvider;
  /** The brand, as attribution and tabs show it (never translated). */
  name: string;
  /** Origins the CSP must allow. */
  apiOrigin: string;
  mediaOrigin: string;
  isId: (id: unknown) => id is string;
  /** Search, or with no words the provider's trending list. */
  searchUrl: (config: GifLibraryConfig, query: string, uiLocale: string, page?: number) => string;
  /** One request for many GIFs by id; at most `maxIds` ids. */
  byIdsUrl: (config: GifLibraryConfig, ids: string[]) => string;
  maxIds: number;
  parseList: (body: unknown) => LibraryGif[];
  /** Which of the asked ids an answered GIF is (a provider may answer a shorter id). */
  answers: (askedId: string, gif: LibraryGif) => boolean;
  /** Placeholder the provider requires in its search field, or null for ours. */
  requiredPlaceholder: string | null;
};

/** The wire form a post's `media_ids` carries. */
export const gifRef = (gif: Pick<LibraryGif, "provider" | "id">) => [gif.provider, gif.id].join(":");

export const isGifProvider = (value: unknown): value is GifProvider =>
  typeof value === "string" && (GIF_PROVIDERS as readonly string[]).includes(value);

const isRating = (value: unknown): value is GifRating =>
  typeof value === "string" && (GIF_RATINGS as readonly string[]).includes(value);

const COUNTRY = /^[a-z]{2}$/;

/** One library of the server's answer, or null when it is not one we can use. */
function normalizeLibrary(value: unknown): GifLibraryConfig | null {
  if (!value || typeof value !== "object") return null;
  const raw = value as Partial<Record<keyof GifLibraryConfig, unknown>>;
  if (!isGifProvider(raw.provider) || typeof raw.api_key !== "string" || !raw.api_key) return null;
  const locale = typeof raw.locale === "string" && COUNTRY.test(raw.locale.toLowerCase()) ? raw.locale.toLowerCase() : null;
  return {
    id: typeof raw.id === "string" && raw.id ? raw.id : raw.provider,
    provider: raw.provider,
    api_key: raw.api_key,
    rating: isRating(raw.rating) ? raw.rating : "g",
    locale,
  };
}

/**
 * The libraries of the media capabilities, in the server's order, each id
 * once. A server older than ADR-1075 sends only `gif_search` (GIPHY).
 */
export function normalizeGifLibraries(capabilities: { gif_libraries?: unknown; gif_search?: unknown } | null | undefined): GifLibraryConfig[] {
  if (!capabilities) return [];
  const listed = Array.isArray(capabilities.gif_libraries) ? capabilities.gif_libraries : capabilities.gif_search ? [capabilities.gif_search] : [];
  const seen = new Set<string>();
  return listed
    .map(normalizeLibrary)
    .filter((library): library is GifLibraryConfig => library !== null)
    .filter((library) => (seen.has(library.id) ? false : (seen.add(library.id), true)));
}

/** The library that resolves a provider's GIFs in posts (the first one of it). */
export const libraryFor = (libraries: GifLibraryConfig[], provider: string | null | undefined) =>
  libraries.find((library) => library.provider === provider) ?? null;

/** Only https URLs on the provider's own hosts, exactly as it sent them. */
export function providerUrl(value: unknown, hostSuffix: string): string | null {
  if (typeof value !== "string" || !value.startsWith("https://")) return null;
  try {
    return new URL(value).hostname.endsWith(hostSuffix) ? value : null;
  } catch {
    return null;
  }
}

export function positiveSize(value: unknown) {
  const parsed = typeof value === "number" ? value : typeof value === "string" ? Number.parseInt(value, 10) : Number.NaN;
  return Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
}
