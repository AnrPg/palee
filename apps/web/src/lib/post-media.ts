/**
 * Pure rules for media in posts (ADR-157, ADR-1070): what a compose may
 * hold (up to twenty photos, videos, GIFs, audio clips and PDFs in any mix,
 * each kind within the limits the server sends), the state machine of one upload, the resize
 * and crop arithmetic, the carousel's index helpers and the `srcset` of a
 * processed photo. No DOM here, so all of it is unit-tested.
 */

/** A media item as compose and the feed name it: the server's `image` is a photo here. */
export type MediaKind = "photo" | "video" | "gif" | "audio" | "file";

/** Kinds shown in a post's carousel; audio and files are listed below it (ADR-1070). */
export const VISUAL_KINDS: readonly MediaKind[] = ["photo", "video", "gif"];
export const isVisualKind = (kind: string) => kind === "image" || (VISUAL_KINDS as readonly string[]).includes(kind);
/** Kinds whose length the server caps (they play). */
export const isTimedKind = (kind: MediaKind) => kind === "video" || kind === "gif" || kind === "audio";

/** One kind a post may carry, with its limits (`kinds[]` of the capabilities). */
export type KindLimit = {
  kind: MediaKind;
  /** The upload purpose of this kind (`post_photo`, `post_video`, `post_gif`, `post_audio`, `post_file`). */
  purpose: string;
  content_types: string[];
  max_bytes: number;
  /** Most items of this kind in one post. */
  max_count: number;
  /** Longest clip, for kinds that play; null for photos. */
  max_seconds: number | null;
};

/** The limits compose reads from `GET /api/me/media/capabilities`. */
export type MediaLimits = {
  /** Most items in one post, all kinds together. */
  max_items: number;
  /** The kinds this server takes now, in the order to offer them. */
  kinds: KindLimit[];
};

const MB = 1024 * 1024;
const PHOTO_TYPES = ["image/heic", "image/heif", "image/jpeg", "image/png", "image/webp"];
const VIDEO_TYPES = ["video/mp4", "video/quicktime", "video/webm"];

/** Used until the capabilities load: photos only, so nothing is offered the server may refuse. */
export const DEFAULT_MEDIA_LIMITS: MediaLimits = {
  max_items: 20,
  kinds: [{ kind: "photo", purpose: "post_photo", content_types: PHOTO_TYPES, max_bytes: 25 * MB, max_count: 20, max_seconds: null }],
};

type RawKind = { kind?: unknown; purpose?: unknown; content_types?: unknown; max_bytes?: unknown; max_count?: unknown; max_seconds?: unknown };
type RawLimits = {
  max_items?: unknown;
  kinds?: unknown;
  // Before ADR-1070 the server sent only these.
  max_photos?: unknown;
  max_videos?: unknown;
  max_photo_bytes?: unknown;
  max_video_bytes?: unknown;
  max_video_seconds?: unknown;
  photo_content_types?: unknown;
  video_content_types?: unknown;
  video?: unknown;
};

const SERVER_KINDS: Record<string, MediaKind> = { image: "photo", video: "video", gif: "gif", audio: "audio", file: "file" };
const isNumber = (value: unknown): value is number => typeof value === "number" && Number.isFinite(value);
const strings = (value: unknown): string[] | null =>
  Array.isArray(value) && value.every((entry) => typeof entry === "string") ? (value as string[]) : null;

function kindOf(raw: RawKind, maxItems: number): KindLimit | null {
  const kind = typeof raw.kind === "string" ? SERVER_KINDS[raw.kind] : undefined;
  const types = strings(raw.content_types);
  if (!kind || typeof raw.purpose !== "string" || !types || !isNumber(raw.max_bytes)) return null;
  return {
    kind,
    purpose: raw.purpose,
    content_types: types,
    max_bytes: raw.max_bytes,
    max_count: isNumber(raw.max_count) ? Math.min(raw.max_count, maxItems) : maxItems,
    max_seconds: isNumber(raw.max_seconds) ? raw.max_seconds : null,
  };
}

/** What a server older than ADR-1070 sent: ten photos or one video. */
function legacyKinds(data: RawLimits): KindLimit[] {
  const photos: KindLimit = {
    kind: "photo",
    purpose: "post_photo",
    content_types: strings(data.photo_content_types) ?? PHOTO_TYPES,
    max_bytes: isNumber(data.max_photo_bytes) ? data.max_photo_bytes : 25 * MB,
    max_count: isNumber(data.max_photos) ? data.max_photos : 10,
    max_seconds: null,
  };
  if (data.video !== true) return [photos];
  return [
    photos,
    {
      kind: "video",
      purpose: "post_video",
      content_types: strings(data.video_content_types) ?? VIDEO_TYPES,
      max_bytes: isNumber(data.max_video_bytes) ? data.max_video_bytes : 500 * MB,
      max_count: isNumber(data.max_videos) ? data.max_videos : 1,
      max_seconds: isNumber(data.max_video_seconds) ? data.max_video_seconds : 120,
    },
  ];
}

/**
 * The capabilities as the server sent them, over safe defaults for anything
 * missing or malformed (an old API, a stub that answers `{}`): the picker
 * spreads the type lists, so they must always be lists (Gitea CI, 2026-11-13).
 */
export function normalizeMediaLimits(data: unknown): MediaLimits {
  if (!data || typeof data !== "object") return DEFAULT_MEDIA_LIMITS;
  const raw = data as RawLimits;
  if (Array.isArray(raw.kinds)) {
    const maxItems = isNumber(raw.max_items) ? raw.max_items : DEFAULT_MEDIA_LIMITS.max_items;
    const kinds = (raw.kinds as RawKind[])
      .map((entry) => (entry && typeof entry === "object" ? kindOf(entry, maxItems) : null))
      .filter((entry): entry is KindLimit => entry !== null);
    return kinds.length ? { max_items: maxItems, kinds } : DEFAULT_MEDIA_LIMITS;
  }
  if (raw.max_photos === undefined && raw.photo_content_types === undefined) return DEFAULT_MEDIA_LIMITS;
  const kinds = legacyKinds(raw);
  // Before ADR-1070 a post held photos or one video, never both.
  return { max_items: Math.max(...kinds.map((kind) => kind.max_count)), kinds };
}

/**
 * ADR-1090: what one message may carry, from the capabilities'
 * `message_kinds` (photos, videos, GIFs and files; at most `max_count` in
 * all). Before the server knows messages: nothing to upload.
 */
export function normalizeMessageLimits(data: unknown): MediaLimits {
  const raw = data && typeof data === "object" ? (data as { message_kinds?: unknown }).message_kinds : undefined;
  if (!Array.isArray(raw)) return { max_items: 0, kinds: [] };
  const maxItems = Math.max(0, ...raw.map((entry) => (entry && isNumber((entry as RawKind).max_count) ? Number((entry as RawKind).max_count) : 0)));
  const kinds = (raw as RawKind[])
    .map((entry) => (entry && typeof entry === "object" ? kindOf(entry, maxItems) : null))
    .filter((entry): entry is KindLimit => entry !== null);
  return { max_items: kinds.length ? maxItems : 0, kinds };
}

/** The limits of one kind, or null when this server does not take it now. */
export function limitOf(limits: MediaLimits, kind: MediaKind): KindLimit | null {
  return limits.kinds.find((entry) => entry.kind === kind) ?? null;
}

/** Every content type the picker may offer. */
export function acceptedTypes(limits: MediaLimits): string[] {
  return limits.kinds.flatMap((entry) => entry.content_types);
}

/** The longest clip, in whole minutes, of the kinds that play (for the hint), or null. */
export function maxClipMinutes(limits: MediaLimits): number | null {
  const seconds = limits.kinds.map((entry) => entry.max_seconds).filter(isNumber);
  return seconds.length ? Math.round(Math.max(...seconds) / 60) : null;
}

const EXTENSION_TYPES: Record<string, string> = {
  jpg: "image/jpeg",
  jpeg: "image/jpeg",
  png: "image/png",
  webp: "image/webp",
  heic: "image/heic",
  heif: "image/heif",
  gif: "image/gif",
  mp4: "video/mp4",
  m4v: "video/mp4",
  mov: "video/quicktime",
  webm: "video/webm",
  mp3: "audio/mpeg",
  m4a: "audio/mp4",
  aac: "audio/aac",
  ogg: "audio/ogg",
  oga: "audio/ogg",
  opus: "audio/ogg",
  wav: "audio/wav",
  pdf: "application/pdf",
  // ADR-1090: files in messages.
  docx: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  xlsx: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  pptx: "application/vnd.openxmlformats-officedocument.presentationml.presentation",
  odt: "application/vnd.oasis.opendocument.text",
  ods: "application/vnd.oasis.opendocument.spreadsheet",
  odp: "application/vnd.oasis.opendocument.presentation",
  txt: "text/plain",
  csv: "text/csv",
};

/** Names some browsers use for a type the server knows by another. */
const TYPE_ALIASES: Record<string, string> = { "audio/mp3": "audio/mpeg", "audio/x-mp3": "audio/mpeg", "audio/vnd.wave": "audio/wav" };

/**
 * The file's content type, from the browser or (when it has none, as for some HEIC) its extension;
 * parameters such as the recorder's `;codecs=opus` are dropped.
 */
export function contentTypeOf(file: { type: string; name: string }): string {
  const extension = file.name.split(".").pop()?.toLowerCase() ?? "";
  // Windows names a CSV after Excel.
  if (extension === "csv" && (file.type === "application/vnd.ms-excel" || file.type === "text/x-csv")) return "text/csv";
  if (file.type) {
    const type = file.type.toLowerCase().split(";")[0].trim();
    return TYPE_ALIASES[type] ?? type;
  }
  return EXTENSION_TYPES[extension] ?? "";
}

/** The kind a file is on this server, or null when the server takes none like it. */
export function mediaKindOf(file: { type: string; name: string }, limits: MediaLimits): MediaKind | null {
  const type = contentTypeOf(file);
  return limits.kinds.find((entry) => entry.content_types.includes(type))?.kind ?? null;
}

export type CompositionRefusal = "tooMany" | "unsupported" | "videoUnavailable";

/**
 * Which of the newly picked files fit next to what compose already holds:
 * up to `max_items` together and each kind within its own `max_count`.
 * Files past a limit are refused (the first refusal reason is reported once).
 */
export function admitFiles<F extends { type: string; name: string }>(
  existing: MediaKind[],
  picked: F[],
  limits: MediaLimits,
): { accepted: Array<{ file: F; kind: MediaKind }>; refusal: CompositionRefusal | null } {
  const accepted: Array<{ file: F; kind: MediaKind }> = [];
  let refusal: CompositionRefusal | null = null;
  const kinds = [...existing];
  const refuse = (reason: CompositionRefusal) => {
    refusal ??= reason;
  };

  for (const file of picked) {
    const kind = mediaKindOf(file, limits);
    if (!kind) {
      const type = contentTypeOf(file);
      const playable = type.startsWith("video/") || type.startsWith("audio/") || type === "image/gif";
      refuse(playable && !limits.kinds.some((entry) => entry.max_seconds !== null) ? "videoUnavailable" : "unsupported");
      continue;
    }
    const sameKind = kinds.filter((value) => value === kind).length;
    if (kinds.length >= limits.max_items || sameKind >= (limitOf(limits, kind)?.max_count ?? 0)) {
      refuse("tooMany");
      continue;
    }
    kinds.push(kind);
    accepted.push({ file, kind });
  }
  return { accepted, refusal };
}

/** Whether a list of media kinds is a valid post on this server. */
export function validComposition(kinds: MediaKind[], limits: MediaLimits): boolean {
  if (kinds.length > limits.max_items) return false;
  return kinds.every((kind) => {
    const limit = limitOf(limits, kind);
    return limit !== null && kinds.filter((value) => value === kind).length <= limit.max_count;
  });
}

/**
 * Whether one more item of `kind` from a library (a GIPHY or KLIPY GIF, ADR-1070) fits:
 * it needs no upload, so only the counts apply (a kind the server does not
 * upload is bounded by `max_items` alone).
 */
export function admitExternal(existing: MediaKind[], kind: MediaKind, limits: MediaLimits): CompositionRefusal | null {
  const max = limitOf(limits, kind)?.max_count ?? limits.max_items;
  if (existing.length >= limits.max_items || existing.filter((value) => value === kind).length >= max) return "tooMany";
  return null;
}

/** How many more items compose may still take. */
export function roomLeft(kinds: MediaKind[], limits: MediaLimits): number {
  return Math.max(0, limits.max_items - kinds.length);
}

// Upload state machine ---------------------------------------------------------

export type UploadPhase =
  | "preparing" // resizing a photo or reading a clip's duration
  | "uploading" // PUT to storage, with progress
  | "completing" // POST /complete
  | "processing" // server is building renditions; compose may publish now
  | "ready"
  | "failed" // something went wrong on our side or the network; retry is offered
  | "rejected"; // the server refused the file; only remove is offered

export type UploadError =
  | "offline"
  | "network"
  | "quota"
  | "rateLimited"
  | "tooLarge"
  | "tooLong"
  | "unsupported"
  | "videoUnavailable"
  | "storage"
  | "processing"
  | "unknown";

export type UploadState = { phase: UploadPhase; progress: number; error: UploadError | null };

export type UploadEvent =
  | { type: "prepare" }
  | { type: "start" }
  | { type: "progress"; loaded: number; total: number }
  | { type: "uploaded" }
  | { type: "completed"; status: "pending" | "processing" | "ready" | "rejected" }
  | { type: "polled"; status: "pending" | "processing" | "ready" | "rejected" }
  | { type: "fail"; error: UploadError }
  | { type: "reject"; error: UploadError }
  | { type: "retry" };

export const INITIAL_UPLOAD: UploadState = { phase: "preparing", progress: 0, error: null };

const fromServer = (status: "pending" | "processing" | "ready" | "rejected", state: UploadState): UploadState => {
  if (status === "ready") return { phase: "ready", progress: 1, error: null };
  if (status === "rejected") return { phase: "rejected", progress: 1, error: "processing" };
  return { ...state, phase: "processing", progress: 1, error: null };
};

/** One upload's next state; events that do not apply in a phase leave it unchanged. */
export function uploadReducer(state: UploadState, event: UploadEvent): UploadState {
  switch (event.type) {
    case "prepare":
      return { phase: "preparing", progress: 0, error: null };
    case "start":
      return state.phase === "preparing" ? { phase: "uploading", progress: 0, error: null } : state;
    case "progress": {
      if (state.phase !== "uploading" || event.total <= 0) return state;
      const progress = Math.min(1, Math.max(state.progress, event.loaded / event.total));
      return { ...state, progress };
    }
    case "uploaded":
      return state.phase === "uploading" ? { phase: "completing", progress: 1, error: null } : state;
    case "completed":
      return state.phase === "completing" ? fromServer(event.status, state) : state;
    case "polled":
      return state.phase === "processing" ? fromServer(event.status, state) : state;
    case "fail":
      return state.phase === "ready" || state.phase === "rejected" ? state : { ...state, phase: "failed", error: event.error };
    case "reject":
      return { ...state, phase: "rejected", error: event.error };
    case "retry":
      return state.phase === "failed" ? { phase: "preparing", progress: 0, error: null } : state;
  }
}

/** The bytes have reached the server: the post may be published while it processes. */
export function isPublishable(state: UploadState) {
  return state.phase === "processing" || state.phase === "ready";
}

/** Still moving (no user action needed). */
export function isBusy(state: UploadState) {
  return state.phase === "preparing" || state.phase === "uploading" || state.phase === "completing";
}

/** The wait before poll number `attempt` (0-based): 1 s, growing ×1.5, at most 10 s. */
export function pollDelay(attempt: number): number {
  return Math.min(10_000, Math.round(1_000 * 1.5 ** Math.max(0, attempt)));
}

/** An API error code (or status) as an upload error compose can explain. */
export function uploadErrorOf(code: string | undefined, status: number | undefined): UploadError {
  switch (code) {
    case "media_quota_exceeded":
      return "quota";
    case "rate_limited":
      return "rateLimited";
    case "video_unavailable":
      return "videoUnavailable";
    case "media_too_large":
    case "invalid_media_size":
      return "tooLarge";
    case "video_too_long":
    case "audio_too_long":
      return "tooLong";
    case "invalid_media_type":
    case "media_type_mismatch":
    case "media_unreadable":
      return "unsupported";
    case "media_storage_unavailable":
    case "media_upload_missing":
      return "storage";
  }
  if (status === 429) return "rateLimited";
  if (status === 413) return "tooLarge";
  if (status === 415) return "unsupported";
  if (status === 422) return "unsupported";
  if (status !== undefined && status >= 500) return "storage";
  return "unknown";
}

/** Errors that a retry will not fix (the file itself is the problem). */
export function isPermanent(error: UploadError) {
  return error === "tooLarge" || error === "tooLong" || error === "unsupported" || error === "videoUnavailable";
}

// Resize and crop ---------------------------------------------------------------

/** Upload size: photos are resized in the browser to this long side first. */
export const PHOTO_MAX_EDGE = 2560;

export type CropAspect = "original" | "4:5" | "1:1";
export const CROP_ASPECTS: CropAspect[] = ["original", "4:5", "1:1"];

/** Width and height scaled down (never up) so the long side is at most `maxEdge`. */
export function fitWithin(width: number, height: number, maxEdge = PHOTO_MAX_EDGE): { width: number; height: number } {
  if (width <= 0 || height <= 0) return { width: 0, height: 0 };
  const scale = Math.min(1, maxEdge / Math.max(width, height));
  return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) };
}

/** The centred source rectangle of a crop to `aspect` (width / height). */
export function cropRect(width: number, height: number, aspect: CropAspect): { x: number; y: number; width: number; height: number } {
  if (aspect === "original" || width <= 0 || height <= 0) return { x: 0, y: 0, width, height };
  const ratio = aspect === "1:1" ? 1 : 4 / 5;
  if (width / height > ratio) {
    const cropped = Math.round(height * ratio);
    return { x: Math.round((width - cropped) / 2), y: 0, width: cropped, height };
  }
  const cropped = Math.round(width / ratio);
  return { x: 0, y: Math.round((height - cropped) / 2), width, height: cropped };
}

/** The source rectangle and output size of a photo after crop and resize. */
export function photoPlan(width: number, height: number, aspect: CropAspect, maxEdge = PHOTO_MAX_EDGE) {
  const source = cropRect(width, height, aspect);
  return { source, output: fitWithin(source.width, source.height, maxEdge) };
}

// Display ----------------------------------------------------------------------

/** The long side of each WebP rendition (ADR-157 §3). */
export const RENDITION_EDGES = { thumb: 320, feed: 1080, full: 2048 } as const;

/** The pixel width of a rendition of a `width`×`height` photo (renditions never upscale). */
export function renditionWidth(width: number, height: number, longEdge: number): number {
  return fitWithin(width, height, longEdge).width;
}

/**
 * The `srcset` of a processed photo from its thumb, feed and full renditions,
 * each with its real width; duplicates (a small photo) collapse to one.
 */
export function buildSrcSet(media: {
  width?: number | null;
  height?: number | null;
  thumb_url?: string | null;
  feed_url?: string | null;
  full_url?: string | null;
}): string {
  const width = media.width ?? 0;
  const height = media.height ?? 0;
  const entries: Array<[string, number]> = [];
  const add = (url: string | null | undefined, edge: number) => {
    if (!url) return;
    const w = width > 0 && height > 0 ? renditionWidth(width, height, edge) : edge;
    if (entries.some(([, existing]) => existing === w)) return;
    entries.push([url, w]);
  };
  add(media.thumb_url, RENDITION_EDGES.thumb);
  add(media.feed_url, RENDITION_EDGES.feed);
  add(media.full_url, RENDITION_EDGES.full);
  return entries.map(([url, w]) => `${url} ${w}w`).join(", ");
}

/** `sizes` for a photo in a feed card: the full card width up to the 28 rem column. */
export const FEED_IMAGE_SIZES = "(min-width: 640px) 448px, 100vw";

/**
 * The frame's aspect ratio (width / height) for a photo or a carousel's first
 * item, kept between 4:5 (tall) and 1.91:1 (wide) so no post takes the whole
 * screen; the photo is letterboxed inside over its blurred placeholder.
 */
export function frameAspect(width: number | null | undefined, height: number | null | undefined): number {
  if (!width || !height) return 1;
  return Math.min(1.91, Math.max(0.8, width / height));
}

// Carousel ---------------------------------------------------------------------

export function clampIndex(index: number, count: number): number {
  if (count <= 0) return 0;
  return Math.min(count - 1, Math.max(0, Math.round(index)));
}

/** The slide showing in a scroll-snap track (scrollLeft is negative in right-to-left layouts). */
export function indexFromScroll(scrollLeft: number, slideWidth: number, count: number): number {
  if (slideWidth <= 0) return 0;
  return clampIndex(Math.abs(scrollLeft) / slideWidth, count);
}

/** The slide after a step of `delta` (±1), stopping at the ends. */
export function stepIndex(index: number, delta: number, count: number): number {
  return clampIndex(index + delta, count);
}

/** The slide a key press moves to, or null when the key is not a carousel key. */
export function keyIndex(key: string, index: number, count: number, rtl = false): number | null {
  const forward = rtl ? "ArrowLeft" : "ArrowRight";
  const back = rtl ? "ArrowRight" : "ArrowLeft";
  if (key === forward) return stepIndex(index, 1, count);
  if (key === back) return stepIndex(index, -1, count);
  if (key === "Home") return 0;
  if (key === "End") return Math.max(0, count - 1);
  return null;
}

/** Moves one item of a list from one place to another (drag or the move buttons). */
export function moveItem<T>(items: T[], from: number, to: number): T[] {
  if (from === to || from < 0 || from >= items.length) return items;
  const target = clampIndex(to, items.length);
  const next = [...items];
  const [item] = next.splice(from, 1);
  next.splice(target, 0, item);
  return next;
}

/** «m:ss» for a clip's length. */
export function formatDuration(ms: number | null | undefined): string {
  const total = Math.max(0, Math.round((ms ?? 0) / 1000));
  const minutes = Math.floor(total / 60);
  const seconds = String(total % 60).padStart(2, "0");
  return [String(minutes), seconds].join(":");
}

/** A file's size as readers see it: «840 KB», «2,4 MB» (in the reader's locale). */
export function formatFileSize(bytes: number, locale: string): string {
  const kb = bytes / 1024;
  if (kb < 1024) return [new Intl.NumberFormat(locale, { maximumFractionDigits: 0 }).format(Math.max(1, kb)), "KB"].join(" ");
  return [new Intl.NumberFormat(locale, { maximumFractionDigits: 1 }).format(kb / 1024), "MB"].join(" ");
}

/** What the in-app recorder writes, in order of preference: Opus in WebM (Chrome, Firefox), else AAC in MP4 (Safari). */
const RECORDER_TYPES = ["audio/webm;codecs=opus", "audio/webm", "audio/mp4", "audio/ogg;codecs=opus"];

/** The first recording type this browser supports, or "" to let it choose. */
export function recorderMimeType(supported: (type: string) => boolean): string {
  return RECORDER_TYPES.find((type) => supported(type)) ?? "";
}
