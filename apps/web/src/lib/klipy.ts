/**
 * KLIPY as a GIF library (ADR-1075), also offered as «Ελληνικά» (its
 * results for Greece, `locale=gr`). KLIPY's integration rules: requests and
 * media go straight from the reader's browser (no proxy, no copy), URLs are
 * used as sent, results keep their order in their own tab, and the search
 * field's placeholder is «Search KLIPY». A post keeps `klipy:<slug>`. Pure,
 * so it is tested.
 */

import { positiveSize, providerUrl, type GifLibraryConfig, type GifProviderAdapter, type GifRating, type LibraryGif } from "@/lib/gif-library";

export const KLIPY_API_ORIGIN = "https://api.klipy.com";
/** Media hosts: static, static1, static2… */
export const KLIPY_MEDIA_ORIGIN = "https://*.klipy.com";

const KLIPY_SLUG = /^[A-Za-z0-9][A-Za-z0-9_-]{0,127}$/;
export const isKlipySlug = (slug: unknown): slug is string => typeof slug === "string" && KLIPY_SLUG.test(slug);

/** KLIPY's `content_filter` for an MPA-style rating (stricter filter, milder content). */
const CONTENT_FILTER: Record<GifRating, string> = { g: "high", pg: "medium", "pg-13": "low", r: "off" };
export const klipyContentFilter = (rating: GifRating) => CONTENT_FILTER[rating] ?? "high";

type Rendition = { url?: unknown; width?: unknown; height?: unknown };
type Size = Partial<Record<"gif" | "webp" | "jpg" | "mp4" | "webm", Rendition>>;
type RawGif = { slug?: unknown; title?: unknown; type?: unknown; file?: Partial<Record<"hd" | "md" | "sm" | "xs", Size>> };

const klipyUrl = (value: unknown) => providerUrl(value, ".klipy.com");

/**
 * One GIF of a KLIPY answer, or null when it is not a GIF we can show (an
 * ad, or one without an MP4 on KLIPY's hosts). URLs are kept as KLIPY sent
 * them.
 */
export function parseKlipyGif(raw: unknown): LibraryGif | null {
  if (!raw || typeof raw !== "object") return null;
  const gif = raw as RawGif;
  if (gif.type !== undefined && gif.type !== "gif") return null;
  const file = gif.file ?? {};
  const main = [file.hd, file.md, file.sm].find((size) => klipyUrl(size?.mp4?.url));
  const mp4 = klipyUrl(main?.mp4?.url);
  const previewMp4 = klipyUrl(file.sm?.mp4?.url) ?? mp4;
  const still = klipyUrl(main?.jpg?.url) ?? klipyUrl(file.sm?.jpg?.url) ?? "";
  if (!isKlipySlug(gif.slug) || !mp4 || !previewMp4) return null;
  return {
    provider: "klipy",
    id: gif.slug,
    title: typeof gif.title === "string" ? gif.title : "",
    author: "",
    previewMp4,
    mp4,
    still,
    width: positiveSize(main?.mp4?.width),
    height: positiveSize(main?.mp4?.height),
  };
}

/** Every usable GIF of a KLIPY list answer (`{ result, data: { data: [...] } }`). */
export function parseKlipyList(body: unknown): LibraryGif[] {
  const outer = body && typeof body === "object" ? (body as { data?: unknown }).data : null;
  const data = outer && typeof outer === "object" && !Array.isArray(outer) ? (outer as { data?: unknown }).data : outer;
  return Array.isArray(data) ? data.map(parseKlipyGif).filter((gif): gif is LibraryGif => gif !== null) : [];
}

const PAGE = 24;

function endpoint(config: GifLibraryConfig, path: string) {
  return new URL(["/api/v1", encodeURIComponent(config.api_key), "gifs", path].join("/"), KLIPY_API_ORIGIN);
}

/** The search (or, with no words, trending) request; `page` counts from 1. */
export function klipySearchUrl(config: GifLibraryConfig, query: string, _uiLocale: string, page = 1): string {
  const words = query.trim();
  const url = endpoint(config, words ? "search" : "trending");
  url.searchParams.set("page", String(Math.max(1, page)));
  url.searchParams.set("per_page", String(PAGE));
  url.searchParams.set("content_filter", klipyContentFilter(config.rating));
  // A library for one country asks for it; otherwise KLIPY uses the reader's own.
  if (config.locale) url.searchParams.set("locale", config.locale);
  if (words) url.searchParams.set("q", words.slice(0, 50));
  return url.toString();
}

/** One request for the GIFs of a page of posts, by slug. */
export function klipyByIdsUrl(config: GifLibraryConfig, slugs: string[]): string {
  const url = endpoint(config, "items");
  url.searchParams.set("slugs", slugs.filter(isKlipySlug).join(","));
  return url.toString();
}

export const klipy: GifProviderAdapter = {
  provider: "klipy",
  name: "KLIPY",
  apiOrigin: KLIPY_API_ORIGIN,
  mediaOrigin: KLIPY_MEDIA_ORIGIN,
  isId: isKlipySlug,
  searchUrl: klipySearchUrl,
  byIdsUrl: klipyByIdsUrl,
  maxIds: 50,
  parseList: parseKlipyList,
  // Search answers a slug with a suffix (`name--abc`); by-slug answers the bare one.
  answers: (askedId, gif) => gif.id === askedId || askedId.startsWith(`${gif.id}--`),
  // KLIPY's attribution rules require this text, untranslated.
  requiredPlaceholder: "Search KLIPY",
};
