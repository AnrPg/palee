/**
 * GIPHY as a GIF library (ADR-1070, ADR-1075). GIPHY's terms forbid caching,
 * storing or proxying its media, so the browser calls GIPHY with the public
 * key the server hands out and keeps its URLs unchanged; «Powered by GIPHY»
 * is shown where GIFs are picked. Pure, so it is tested.
 */

import { positiveSize, providerUrl, type GifLibraryConfig, type GifProviderAdapter, type LibraryGif } from "@/lib/gif-library";

/** Origins the CSP must allow: the API, and the media hosts (media, media0–4, i). */
export const GIPHY_API_ORIGIN = "https://api.giphy.com";
export const GIPHY_MEDIA_ORIGIN = "https://*.giphy.com";

const GIPHY_ID = /^[A-Za-z0-9]{1,64}$/;
export const isGiphyId = (id: unknown): id is string => typeof id === "string" && GIPHY_ID.test(id);

type Rendition = { url?: unknown; mp4?: unknown; width?: unknown; height?: unknown };
type RawGif = { id?: unknown; title?: unknown; username?: unknown; images?: Record<string, Rendition | undefined> };

const giphyUrl = (value: unknown) => providerUrl(value, ".giphy.com");

/**
 * One GIF of a GIPHY answer, or null when it lacks what we show. Only
 * `https://*.giphy.com` URLs are kept, exactly as GIPHY sent them (its
 * terms forbid changing them).
 */
export function parseGiphyGif(raw: unknown): LibraryGif | null {
  if (!raw || typeof raw !== "object") return null;
  const gif = raw as RawGif;
  const images = gif.images ?? {};
  const mp4 = giphyUrl(images.original?.mp4) ?? giphyUrl(images.downsized_small?.mp4) ?? giphyUrl(images.fixed_width?.mp4);
  const previewMp4 = giphyUrl(images.fixed_width?.mp4) ?? mp4;
  const still = giphyUrl(images.original_still?.url) ?? giphyUrl(images.fixed_width_still?.url) ?? "";
  if (!isGiphyId(gif.id) || !mp4 || !previewMp4) return null;
  return {
    provider: "giphy",
    id: gif.id,
    title: typeof gif.title === "string" ? gif.title : "",
    author: typeof gif.username === "string" ? gif.username : "",
    previewMp4,
    mp4,
    still,
    width: positiveSize(images.original?.width),
    height: positiveSize(images.original?.height),
  };
}

/** Every usable GIF of a GIPHY list answer (`{ data: [...] }`). */
export function parseGiphyList(body: unknown): LibraryGif[] {
  const data = body && typeof body === "object" ? (body as { data?: unknown }).data : null;
  return Array.isArray(data) ? data.map(parseGiphyGif).filter((gif): gif is LibraryGif => gif !== null) : [];
}

/** The language GIPHY understands for a Palee locale (`pt-PT` → `pt`). */
export const giphyLang = (locale: string) => locale.split("-")[0].toLowerCase();

const PAGE = 24;

/** The search (or, with no words, trending) request; `page` counts from 1. */
export function giphySearchUrl(config: GifLibraryConfig, query: string, locale: string, page = 1): string {
  const words = query.trim();
  const url = new URL(words ? "/v1/gifs/search" : "/v1/gifs/trending", GIPHY_API_ORIGIN);
  url.searchParams.set("api_key", config.api_key);
  // GIPHY's own ratings are the MPA-style ones the server sends.
  url.searchParams.set("rating", config.rating);
  url.searchParams.set("limit", String(PAGE));
  url.searchParams.set("offset", String((Math.max(1, page) - 1) * PAGE));
  url.searchParams.set("bundle", "messaging_non_clips");
  if (words) {
    url.searchParams.set("q", words.slice(0, 50));
    url.searchParams.set("lang", giphyLang(locale));
  }
  return url.toString();
}

/** One request for the GIFs of a page of posts, by id. */
export function giphyByIdsUrl(config: GifLibraryConfig, ids: string[]): string {
  const url = new URL("/v1/gifs", GIPHY_API_ORIGIN);
  url.searchParams.set("api_key", config.api_key);
  url.searchParams.set("ids", ids.filter(isGiphyId).join(","));
  return url.toString();
}

export const giphy: GifProviderAdapter = {
  provider: "giphy",
  name: "GIPHY",
  apiOrigin: GIPHY_API_ORIGIN,
  mediaOrigin: GIPHY_MEDIA_ORIGIN,
  isId: isGiphyId,
  searchUrl: giphySearchUrl,
  byIdsUrl: giphyByIdsUrl,
  maxIds: 100,
  parseList: parseGiphyList,
  answers: (askedId, gif) => gif.id === askedId,
  requiredPlaceholder: null,
};
