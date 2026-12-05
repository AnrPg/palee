/**
 * GIFs from GIPHY in posts (ADR-1070). GIPHY's terms forbid caching,
 * storing or proxying its media, so the browser searches GIPHY itself, a
 * post keeps only `giphy:<id>`, and readers load the GIF from GIPHY by id,
 * with «Powered by GIPHY» shown where it is picked. Pure, so it is tested.
 */

/** Origins the CSP must allow: the API, and the media hosts (media, media0–4, i). */
export const GIPHY_API_ORIGIN = "https://api.giphy.com";
export const GIPHY_MEDIA_ORIGIN = "https://*.giphy.com";

/** What the server hands the browser (`gif_search` of the media capabilities). */
export type GifSearchConfig = { provider: "giphy"; api_key: string; rating: string };

/** One GIF as compose and the feed need it. */
export type GiphyGif = {
  id: string;
  title: string;
  /** The uploader's GIPHY name, for attribution; empty when GIPHY has none. */
  username: string;
  /** Small looping MP4 for the picker grid. */
  previewMp4: string;
  /** The MP4 shown in a post. */
  mp4: string;
  /** A still frame (poster, and what reduced motion shows). */
  still: string;
  width: number;
  height: number;
};

/** The wire form a post's `media_ids` carries. */
export const giphyRef = (id: string) => ["giphy", id].join(":");

const GIPHY_ID = /^[A-Za-z0-9]{1,64}$/;
export const isGiphyId = (id: unknown): id is string => typeof id === "string" && GIPHY_ID.test(id);

type Rendition = { url?: unknown; mp4?: unknown; width?: unknown; height?: unknown };
type RawGif = { id?: unknown; title?: unknown; username?: unknown; images?: Record<string, Rendition | undefined> };

const https = (value: unknown): string | null =>
  typeof value === "string" && value.startsWith("https://") && new URL(value).hostname.endsWith(".giphy.com") ? value : null;
const size = (value: unknown) => {
  const parsed = typeof value === "number" ? value : typeof value === "string" ? Number.parseInt(value, 10) : Number.NaN;
  return Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
};

/**
 * One GIF of a GIPHY answer, or null when it lacks what we show. Only
 * `https://*.giphy.com` URLs are kept, exactly as GIPHY sent them (its
 * terms forbid changing them).
 */
export function parseGiphyGif(raw: unknown): GiphyGif | null {
  if (!raw || typeof raw !== "object") return null;
  const gif = raw as RawGif;
  const images = gif.images ?? {};
  const mp4 = https(images.original?.mp4) ?? https(images.downsized_small?.mp4) ?? https(images.fixed_width?.mp4);
  const previewMp4 = https(images.fixed_width?.mp4) ?? mp4;
  const still = https(images.original_still?.url) ?? https(images.fixed_width_still?.url) ?? "";
  if (!isGiphyId(gif.id) || !mp4 || !previewMp4) return null;
  return {
    id: gif.id,
    title: typeof gif.title === "string" ? gif.title : "",
    username: typeof gif.username === "string" ? gif.username : "",
    previewMp4,
    mp4,
    still,
    width: size(images.original?.width),
    height: size(images.original?.height),
  };
}

/** Every usable GIF of a GIPHY list answer (`{ data: [...] }`). */
export function parseGiphyList(body: unknown): GiphyGif[] {
  const data = body && typeof body === "object" ? (body as { data?: unknown }).data : null;
  return Array.isArray(data) ? data.map(parseGiphyGif).filter((gif): gif is GiphyGif => gif !== null) : [];
}

/** The language GIPHY understands for a Palee locale (`pt-PT` → `pt`). */
export const giphyLang = (locale: string) => locale.split("-")[0].toLowerCase();

/** The search (or, with no words, trending) request. */
export function giphySearchUrl(config: GifSearchConfig, query: string, locale: string, offset = 0, limit = 24): string {
  const words = query.trim();
  const url = new URL(words ? "/v1/gifs/search" : "/v1/gifs/trending", GIPHY_API_ORIGIN);
  url.searchParams.set("api_key", config.api_key);
  url.searchParams.set("rating", config.rating);
  url.searchParams.set("limit", String(limit));
  url.searchParams.set("offset", String(offset));
  url.searchParams.set("bundle", "messaging_non_clips");
  if (words) {
    url.searchParams.set("q", words.slice(0, 50));
    url.searchParams.set("lang", giphyLang(locale));
  }
  return url.toString();
}

/** One request for the GIFs of a page of posts, by id. */
export function giphyByIdsUrl(config: GifSearchConfig, ids: string[]): string {
  const url = new URL("/v1/gifs", GIPHY_API_ORIGIN);
  url.searchParams.set("api_key", config.api_key);
  url.searchParams.set("ids", ids.filter(isGiphyId).join(","));
  return url.toString();
}

/** The server's `gif_search`, or null when it is missing or not one we know. */
export function normalizeGifSearch(value: unknown): GifSearchConfig | null {
  if (!value || typeof value !== "object") return null;
  const raw = value as Partial<Record<keyof GifSearchConfig, unknown>>;
  if (raw.provider !== "giphy" || typeof raw.api_key !== "string" || !raw.api_key) return null;
  return { provider: "giphy", api_key: raw.api_key, rating: typeof raw.rating === "string" ? raw.rating : "g" };
}
