import type { MessageAttachment, MessageLocationRequest } from "@/api/conversations";
import type { PostMedia } from "@/api/media";

/**
 * Pure rules for what a message carries besides its text (ADR-1090):
 * photos, videos and GIFs shown together, files listed under them, a
 * location (current, a pinned point, or live for 15′, 1 h or 8 h) and the
 * pace of a live location's updates. No DOM here, so all of it is tested.
 */

/** How long a live location can be shared, in minutes (the API's `live_minutes`). */
export const LIVE_MINUTES = [15, 60, 480] as const;
export type LiveMinutes = (typeof LIVE_MINUTES)[number];

/** A live location sends a fix at most this often… */
export const LIVE_MIN_INTERVAL_MS = 15_000;
/** …or sooner once the person moved this far (never sooner than this). */
export const LIVE_MIN_DISTANCE_M = 25;
export const LIVE_FLOOR_MS = 5_000;

export type LocationAttachment = MessageAttachment & { kind: "location"; lat: number; lng: number };
export type Fix = { lat: number; lng: number; accuracy_m?: number | null };

const VISUAL = new Set(["image", "video", "gif"]);

/** A message's attachments split the way a bubble shows them. */
export function splitAttachments(entries: MessageAttachment[] | null | undefined) {
  const list = entries ?? [];
  return {
    visual: list.filter((entry) => VISUAL.has(entry.kind)) as PostMedia[],
    files: list.filter((entry) => entry.kind === "file") as PostMedia[],
    locations: list.filter(isLocation),
  };
}

export function isLocation(entry: MessageAttachment): entry is LocationAttachment {
  return entry.kind === "location" && typeof entry.lat === "number" && typeof entry.lng === "number";
}

/** When a live location stops being shared, or null for one that never moves. */
export function liveUntil(entry: MessageAttachment): Date | null {
  if (entry.kind !== "location" || entry.mode !== "live" || !entry.live_until) return null;
  const until = new Date(entry.live_until);
  return Number.isNaN(until.getTime()) ? null : until;
}

/** Whether a live location is still moving at `now`. */
export function isLiveNow(entry: MessageAttachment, now: number = Date.now()): boolean {
  const until = liveUntil(entry);
  return until !== null && until.getTime() > now;
}

/** The location a live share should keep sending for, among a message's attachments. */
export function liveEntry(entries: MessageAttachment[] | null | undefined): LocationAttachment | null {
  return (entries ?? []).filter(isLocation).find((entry) => entry.mode === "live") ?? null;
}

/** Metres between two points (haversine). */
export function distanceMeters(a: Fix, b: Fix): number {
  const rad = Math.PI / 180;
  const dLat = (b.lat - a.lat) * rad;
  const dLng = (b.lng - a.lng) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dLng / 2) ** 2;
  return 2 * 6_371_000 * Math.asin(Math.min(1, Math.sqrt(h)));
}

/**
 * Whether a new fix is worth sending: the first one always; then every
 * 15 seconds, or sooner (but not within 5 seconds) once the person moved 25 m.
 */
export function shouldSendFix(last: { fix: Fix; at: number } | null, next: Fix, now: number): boolean {
  if (!last) return true;
  const elapsed = now - last.at;
  if (elapsed >= LIVE_MIN_INTERVAL_MS) return true;
  return elapsed >= LIVE_FLOOR_MS && distanceMeters(last.fix, next) >= LIVE_MIN_DISTANCE_M;
}

/** A fix as the API takes it: six decimals, a whole-metre accuracy. */
export function fixOf(position: { coords: { latitude: number; longitude: number; accuracy?: number | null } }): Fix {
  const round = (value: number) => Math.round(value * 1e6) / 1e6;
  const accuracy = position.coords.accuracy;
  return {
    lat: round(position.coords.latitude),
    lng: round(position.coords.longitude),
    accuracy_m: typeof accuracy === "number" && Number.isFinite(accuracy) ? Math.round(accuracy) : null,
  };
}

/** The location request for a message. */
export function locationRequest(
  mode: "current" | "pinned" | "live",
  fix: Fix,
  { label, liveMinutes }: { label?: string | null; liveMinutes?: LiveMinutes } = {},
): MessageLocationRequest {
  const clean = label?.replace(/\s+/g, " ").trim().slice(0, 120);
  return {
    mode,
    lat: fix.lat,
    lng: fix.lng,
    ...(fix.accuracy_m !== null && fix.accuracy_m !== undefined ? { accuracy_m: fix.accuracy_m } : {}),
    ...(clean ? { label: clean } : {}),
    ...(mode === "live" ? { live_minutes: liveMinutes ?? 15 } : {}),
  };
}

/**
 * A link that opens the point in the device's maps: Apple Maps on iPhone
 * and iPad, Google Maps elsewhere (its link opens the app when installed).
 */
export function mapLink(entry: { lat: number; lng: number; label?: string | null }, userAgent = ""): string {
  const at = `${entry.lat.toFixed(6)},${entry.lng.toFixed(6)}`;
  if (/iPhone|iPad|iPod|Macintosh.*Mobile/.test(userAgent)) {
    const name = entry.label ? `&q=${encodeURIComponent(entry.label)}` : "";
    return `https://maps.apple.com/?ll=${at}${name}`;
  }
  return `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(at)}`;
}

/** Whether a message has anything to send: text, uploads or a location. */
export function canSend(body: string, uploads: number, hasLocation: boolean, blocked: boolean): boolean {
  if (blocked) return false;
  return body.trim().length > 0 || uploads > 0 || hasLocation;
}
