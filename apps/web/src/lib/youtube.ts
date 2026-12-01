/**
 * YouTube links inside free text (a WOD's sections, notes, cues): which text
 * holds a video, its id, its thumbnail and the privacy-enhanced embed that
 * plays it. Pure, so the same rules hold wherever text is shown.
 */

/** Origins the CSP must allow: the thumbnail images and the embedded player. */
export const YOUTUBE_IMAGE_ORIGIN = "https://i.ytimg.com";
export const YOUTUBE_EMBED_ORIGIN = "https://www.youtube-nocookie.com";

export type YouTubeVideo = {
  id: string;
  /** Shorts are portrait (9:16); every other video is landscape (16:9). */
  portrait: boolean;
  /** Start offset in seconds (`t=` / `start=`), when the link has one. */
  start: number | null;
};

export type LinkedTextSegment =
  | { kind: "text"; text: string }
  | { kind: "video"; url: string; video: YouTubeVideo }
  | { kind: "link"; url: string };

const VIDEO_ID = /^[A-Za-z0-9_-]{11}$/;
const YOUTUBE_HOSTS = new Set(["youtube.com", "m.youtube.com", "music.youtube.com", "youtube-nocookie.com"]);
const PATH_KINDS = new Set(["shorts", "embed", "live", "v", "e"]);

/** The video a link points at, or null when it is not a YouTube video link. */
export function youtubeVideo(url: string | null | undefined): YouTubeVideo | null {
  if (!url) return null;
  let parsed: URL;
  try {
    parsed = new URL(url.trim());
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:" && parsed.protocol !== "http:") return null;
  const host = parsed.hostname.toLowerCase().replace(/^www\./, "");
  const parts = parsed.pathname.split("/").filter(Boolean);

  let id: string | null = null;
  let portrait = false;
  if (host === "youtu.be") {
    id = parts[0] ?? null;
  } else if (YOUTUBE_HOSTS.has(host)) {
    if (parts[0] === "watch") id = parsed.searchParams.get("v");
    else if (parts[0] && PATH_KINDS.has(parts[0])) {
      id = parts[1] ?? null;
      portrait = parts[0] === "shorts";
    }
  }
  if (!id || !VIDEO_ID.test(id)) return null;
  return { id, portrait, start: startSeconds(parsed.searchParams.get("t") ?? parsed.searchParams.get("start")) };
}

/** `90`, `90s`, `1m30s`, `1h2m3s` → seconds; anything else → null. */
export function startSeconds(value: string | null): number | null {
  if (!value) return null;
  if (/^\d+$/.test(value)) return Number(value) || null;
  const match = /^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?$/.exec(value);
  if (!match || !match[0]) return null;
  const seconds = Number(match[1] ?? 0) * 3600 + Number(match[2] ?? 0) * 60 + Number(match[3] ?? 0);
  return seconds || null;
}

/** The thumbnail YouTube serves for every public video (480×360). */
export function youtubeThumbnailUrl(id: string): string {
  return `${YOUTUBE_IMAGE_ORIGIN}/vi/${encodeURIComponent(id)}/hqdefault.jpg`;
}

/** The privacy-enhanced player, started on open; no related videos from other channels. */
export function youtubeEmbedUrl(video: YouTubeVideo): string {
  const params = new URLSearchParams({ autoplay: "1", rel: "0", playsinline: "1", modestbranding: "1" });
  if (video.start) params.set("start", String(video.start));
  return `${YOUTUBE_EMBED_ORIGIN}/embed/${encodeURIComponent(video.id)}?${params.toString()}`;
}

// A URL runs until whitespace or a character that never ends one in prose.
const URL_PATTERN = /https?:\/\/[^\s<>"'«»()[\]{}]+/gi;
const TRAILING_PUNCTUATION = /[.,;:!?…·]+$/;

/**
 * Splits free text into plain text, YouTube videos and other web links, in
 * order. A link written in brackets, «(https://youtu.be/…)», loses the
 * brackets, since the video shows as a card of its own.
 */
export function splitLinkedText(text: string): LinkedTextSegment[] {
  const segments: LinkedTextSegment[] = [];
  let cursor = 0;
  for (const match of text.matchAll(URL_PATTERN)) {
    const start = match.index ?? 0;
    const raw = match[0];
    const url = raw.replace(TRAILING_PUNCTUATION, "");
    const end = start + url.length;
    const video = youtubeVideo(url);
    let before = text.slice(cursor, start);
    let next = end;
    if (video && before.endsWith("(") && text[end] === ")") {
      before = before.slice(0, -1);
      next = end + 1;
    }
    if (before) pushText(segments, before);
    segments.push(video ? { kind: "video", url, video } : { kind: "link", url });
    cursor = next;
  }
  if (cursor < text.length) pushText(segments, text.slice(cursor));
  return segments;
}

/** Whether the text holds a link worth rendering differently from plain text. */
export function hasLinks(text: string): boolean {
  return /https?:\/\//i.test(text);
}

function pushText(segments: LinkedTextSegment[], text: string) {
  const last = segments.at(-1);
  if (last?.kind === "text") last.text += text;
  else segments.push({ kind: "text", text });
}
