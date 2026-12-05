import { describe, expect, it } from "vitest";

import {
  DEFAULT_MEDIA_LIMITS,
  acceptedTypes,
  admitExternal,
  limitOf,
  maxClipMinutes,
  mediaKindOf,
  normalizeMediaLimits,
  roomLeft,
  INITIAL_UPLOAD,
  admitFiles,
  buildSrcSet,
  clampIndex,
  contentTypeOf,
  cropRect,
  fitWithin,
  formatDuration,
  frameAspect,
  indexFromScroll,
  isPublishable,
  keyIndex,
  moveItem,
  photoPlan,
  pollDelay,
  renditionWidth,
  stepIndex,
  uploadErrorOf,
  uploadReducer,
  validComposition,
  type MediaLimits,
  type UploadEvent,
  type UploadState,
  isVisualKind,
  isTimedKind,
  formatFileSize,
  recorderMimeType,
} from "@/lib/post-media";

const MB = 1024 * 1024;
const limits: MediaLimits = {
  max_items: 20,
  kinds: [
    { kind: "photo", purpose: "post_photo", content_types: ["image/jpeg", "image/heic"], max_bytes: 25 * MB, max_count: 20, max_seconds: null },
    { kind: "video", purpose: "post_video", content_types: ["video/mp4", "video/quicktime"], max_bytes: 500 * MB, max_count: 20, max_seconds: 600 },
    { kind: "gif", purpose: "post_gif", content_types: ["image/gif"], max_bytes: 15 * MB, max_count: 20, max_seconds: 600 },
  ],
};
const photo = (name = "a.jpg") => ({ name, type: "image/jpeg" });
const video = (name = "clip.mp4") => ({ name, type: "video/mp4" });
const gif = (name = "jump.gif") => ({ name, type: "image/gif" });

describe("composition: up to twenty photos, videos and GIFs in any mix (ADR-1070)", () => {
  it("accepts up to twenty and refuses the twenty-first", () => {
    const picked = Array.from({ length: 21 }, (_, index) => photo(`p${index}.jpg`));
    const { accepted, refusal } = admitFiles([], picked, limits);
    expect(accepted).toHaveLength(20);
    expect(refusal).toBe("tooMany");
  });

  it("mixes kinds and counts what compose already holds", () => {
    const { accepted, refusal } = admitFiles(Array(17).fill("photo"), [video(), gif(), photo(), photo()], limits);
    expect(accepted.map((entry) => entry.kind)).toEqual(["video", "gif", "photo"]);
    expect(refusal).toBe("tooMany");
  });

  it("keeps each kind within its own count", () => {
    const oneVideo: MediaLimits = { ...limits, kinds: limits.kinds.map((entry) => (entry.kind === "video" ? { ...entry, max_count: 1 } : entry)) };
    const { accepted, refusal } = admitFiles([], [video(), photo(), video("b.mov")], oneVideo);
    expect(accepted.map((entry) => entry.kind)).toEqual(["video", "photo"]);
    expect(refusal).toBe("tooMany");
  });

  it("refuses clips where the server cannot transcode, and unknown files", () => {
    const photosOnly: MediaLimits = { ...limits, kinds: [limits.kinds[0]] };
    expect(admitFiles([], [video()], photosOnly)).toEqual({ accepted: [], refusal: "videoUnavailable" });
    expect(admitFiles([], [gif()], photosOnly).refusal).toBe("videoUnavailable");
    expect(admitFiles([], [{ name: "notes.pdf", type: "application/pdf" }], limits).refusal).toBe("unsupported");
  });

  it("reads HEIC and GIF by extension when the browser gives no type", () => {
    expect(contentTypeOf({ name: "IMG_0001.HEIC", type: "" })).toBe("image/heic");
    expect(contentTypeOf({ name: "loop.GIF", type: "" })).toBe("image/gif");
    expect(admitFiles([], [{ name: "IMG_0001.HEIC", type: "" }], limits).accepted).toHaveLength(1);
    expect(mediaKindOf({ name: "loop.gif", type: "" }, limits)).toBe("gif");
  });

  it("validates a whole list and tells the room left", () => {
    expect(validComposition([], limits)).toBe(true);
    expect(validComposition(Array(20).fill("photo"), limits)).toBe(true);
    expect(validComposition(Array(21).fill("photo"), limits)).toBe(false);
    expect(validComposition(["photo", "video", "gif"], limits)).toBe(true);
    expect(validComposition(["gif"], { ...limits, kinds: [limits.kinds[0]] })).toBe(false);
    expect(roomLeft(["photo", "video"], limits)).toBe(18);
    expect(roomLeft(Array(25).fill("photo"), limits)).toBe(0);
  });

  it("admits a GIF from a library by the counts alone", () => {
    expect(admitExternal([], "gif", limits)).toBeNull();
    expect(admitExternal(Array(20).fill("photo"), "gif", limits)).toBe("tooMany");
    expect(admitExternal(["gif"], "gif", { ...limits, kinds: [limits.kinds[0]] })).toBeNull();
  });

  it("offers every type and the longest clip", () => {
    expect(acceptedTypes(limits)).toEqual(["image/jpeg", "image/heic", "video/mp4", "video/quicktime", "image/gif"]);
    expect(maxClipMinutes(limits)).toBe(10);
    expect(maxClipMinutes({ ...limits, kinds: [limits.kinds[0]] })).toBeNull();
    expect(limitOf(limits, "gif")?.purpose).toBe("post_gif");
  });
});

describe("upload state machine", () => {
  const run = (events: UploadEvent[], from: UploadState = INITIAL_UPLOAD) => events.reduce(uploadReducer, from);

  it("goes preparing → uploading → completing → processing → ready", () => {
    const uploading = run([{ type: "start" }, { type: "progress", loaded: 50, total: 100 }]);
    expect(uploading).toEqual({ phase: "uploading", progress: 0.5, error: null });
    const processing = run([{ type: "uploaded" }, { type: "completed", status: "processing" }], uploading);
    expect(processing.phase).toBe("processing");
    expect(isPublishable(processing)).toBe(true);
    expect(run([{ type: "polled", status: "ready" }], processing)).toEqual({ phase: "ready", progress: 1, error: null });
  });

  it("never moves progress backwards and ignores progress outside uploading", () => {
    const state = run([{ type: "start" }, { type: "progress", loaded: 80, total: 100 }, { type: "progress", loaded: 20, total: 100 }]);
    expect(state.progress).toBe(0.8);
    expect(uploadReducer(INITIAL_UPLOAD, { type: "progress", loaded: 1, total: 2 })).toBe(INITIAL_UPLOAD);
  });

  it("is not publishable before the bytes are complete", () => {
    expect(isPublishable(run([{ type: "start" }]))).toBe(false);
    expect(isPublishable(run([{ type: "start" }, { type: "uploaded" }]))).toBe(false);
  });

  it("fails, retries from the start, and ends rejected when the server refuses", () => {
    const failed = run([{ type: "start" }, { type: "fail", error: "network" }]);
    expect(failed).toMatchObject({ phase: "failed", error: "network" });
    expect(uploadReducer(failed, { type: "retry" })).toEqual(INITIAL_UPLOAD);
    const rejected = run([{ type: "start" }, { type: "uploaded" }, { type: "completed", status: "processing" }, { type: "polled", status: "rejected" }]);
    expect(rejected).toMatchObject({ phase: "rejected", error: "processing" });
    expect(uploadReducer(rejected, { type: "retry" })).toBe(rejected);
    expect(uploadReducer(rejected, { type: "fail", error: "network" })).toBe(rejected);
  });

  it("explains API errors", () => {
    expect(uploadErrorOf("media_quota_exceeded", 422)).toBe("quota");
    expect(uploadErrorOf("rate_limited", 429)).toBe("rateLimited");
    expect(uploadErrorOf(undefined, 429)).toBe("rateLimited");
    expect(uploadErrorOf("video_unavailable", 503)).toBe("videoUnavailable");
    expect(uploadErrorOf("media_too_large", 422)).toBe("tooLarge");
    expect(uploadErrorOf("invalid_media_type", 422)).toBe("unsupported");
    expect(uploadErrorOf(undefined, 500)).toBe("storage");
  });

  it("polls with a growing delay capped at ten seconds", () => {
    expect([0, 1, 2].map(pollDelay)).toEqual([1000, 1500, 2250]);
    expect(pollDelay(30)).toBe(10_000);
  });
});

describe("resize and crop math", () => {
  it("fits the long side within 2560 px and never upscales", () => {
    expect(fitWithin(4032, 3024)).toEqual({ width: 2560, height: 1920 });
    expect(fitWithin(3024, 4032)).toEqual({ width: 1920, height: 2560 });
    expect(fitWithin(800, 600)).toEqual({ width: 800, height: 600 });
    expect(fitWithin(0, 600)).toEqual({ width: 0, height: 0 });
  });

  it("crops centred to 1:1 and 4:5, or keeps the original", () => {
    expect(cropRect(4000, 3000, "1:1")).toEqual({ x: 500, y: 0, width: 3000, height: 3000 });
    expect(cropRect(3000, 4500, "4:5")).toEqual({ x: 0, y: 375, width: 3000, height: 3750 });
    expect(cropRect(4000, 3000, "4:5")).toEqual({ x: 800, y: 0, width: 2400, height: 3000 });
    expect(cropRect(1200, 900, "original")).toEqual({ x: 0, y: 0, width: 1200, height: 900 });
  });

  it("plans crop then resize", () => {
    expect(photoPlan(4000, 3000, "1:1").output).toEqual({ width: 2560, height: 2560 });
    expect(photoPlan(4000, 3000, "4:5").output).toEqual({ width: 2048, height: 2560 });
  });
});

describe("srcset", () => {
  const urls = { thumb_url: "/t.webp", feed_url: "/f.webp", full_url: "/x.webp" };

  it("lists each rendition with its real width", () => {
    expect(buildSrcSet({ width: 4000, height: 3000, ...urls })).toBe("/t.webp 320w, /f.webp 1080w, /x.webp 2048w");
    expect(buildSrcSet({ width: 3000, height: 4000, ...urls })).toBe("/t.webp 240w, /f.webp 810w, /x.webp 1536w");
  });

  it("collapses renditions of a small photo and skips missing ones", () => {
    expect(buildSrcSet({ width: 900, height: 600, ...urls })).toBe("/t.webp 320w, /f.webp 900w");
    expect(buildSrcSet({ width: 4000, height: 3000, feed_url: "/f.webp" })).toBe("/f.webp 1080w");
    expect(renditionWidth(1000, 2000, 320)).toBe(160);
  });

  it("keeps the frame between 4:5 and 1.91:1", () => {
    expect(frameAspect(1000, 2000)).toBe(0.8);
    expect(frameAspect(4000, 1000)).toBe(1.91);
    expect(frameAspect(1200, 1000)).toBe(1.2);
    expect(frameAspect(null, 100)).toBe(1);
  });
});

describe("carousel index helpers", () => {
  it("clamps and steps", () => {
    expect(clampIndex(-1, 3)).toBe(0);
    expect(clampIndex(7, 3)).toBe(2);
    expect(clampIndex(1, 0)).toBe(0);
    expect(stepIndex(2, 1, 3)).toBe(2);
    expect(stepIndex(1, -1, 3)).toBe(0);
  });

  it("reads the slide from the scroll position, also right to left", () => {
    expect(indexFromScroll(0, 400, 3)).toBe(0);
    expect(indexFromScroll(390, 400, 3)).toBe(1);
    expect(indexFromScroll(-800, 400, 3)).toBe(2);
    expect(indexFromScroll(5000, 400, 3)).toBe(2);
    expect(indexFromScroll(100, 0, 3)).toBe(0);
  });

  it("maps keys, mirrored for right-to-left", () => {
    expect(keyIndex("ArrowRight", 0, 3)).toBe(1);
    expect(keyIndex("ArrowLeft", 0, 3)).toBe(0);
    expect(keyIndex("ArrowLeft", 0, 3, true)).toBe(1);
    expect(keyIndex("End", 0, 3)).toBe(2);
    expect(keyIndex("Home", 2, 3)).toBe(0);
    expect(keyIndex("Enter", 1, 3)).toBeNull();
  });

  it("moves an item in a list", () => {
    expect(moveItem(["a", "b", "c"], 0, 2)).toEqual(["b", "c", "a"]);
    expect(moveItem(["a", "b", "c"], 2, 1)).toEqual(["a", "c", "b"]);
    expect(moveItem(["a", "b"], 0, 9)).toEqual(["b", "a"]);
  });

  it("formats a video's length", () => {
    expect(formatDuration(83_400)).toBe("1:23");
    expect(formatDuration(null)).toBe("0:00");
  });
});

describe("normalizeMediaLimits", () => {
  it("falls back to photos only for a missing or malformed answer", () => {
    expect(normalizeMediaLimits(undefined)).toEqual(DEFAULT_MEDIA_LIMITS);
    expect(normalizeMediaLimits({})).toEqual(DEFAULT_MEDIA_LIMITS);
    expect(normalizeMediaLimits({ kinds: [{ kind: "sticker" }] })).toEqual(DEFAULT_MEDIA_LIMITS);
    expect(DEFAULT_MEDIA_LIMITS.kinds.map((entry) => entry.kind)).toEqual(["photo"]);
  });

  it("reads each kind the server sends, as compose names them", () => {
    const read = normalizeMediaLimits({
      max_items: 20,
      kinds: [
        { kind: "image", purpose: "post_photo", content_types: ["image/jpeg"], max_bytes: 1, max_count: 20, max_seconds: null },
        { kind: "gif", purpose: "post_gif", content_types: ["image/gif"], max_bytes: 2, max_count: 50, max_seconds: 600 },
        { kind: "image", purpose: "post_photo", content_types: null, max_bytes: 1 },
      ],
    });
    expect(read.max_items).toBe(20);
    expect(read.kinds.map((entry) => [entry.kind, entry.max_count, entry.max_seconds])).toEqual([
      ["photo", 20, null],
      ["gif", 20, 600],
    ]);
  });

  it("understands a server older than ADR-1070 (ten photos or one video)", () => {
    const old = normalizeMediaLimits({ max_photos: 10, max_videos: 1, video: true, max_video_seconds: 120, photo_content_types: ["image/jpeg"], video_content_types: ["video/mp4"] });
    expect(old.max_items).toBe(10);
    expect(old.kinds.map((entry) => [entry.kind, entry.max_count, entry.max_seconds])).toEqual([
      ["photo", 10, null],
      ["video", 1, 120],
    ]);
    expect(normalizeMediaLimits({ max_photos: 4, photo_content_types: null }).kinds).toEqual([
      expect.objectContaining({ kind: "photo", max_count: 4, content_types: DEFAULT_MEDIA_LIMITS.kinds[0].content_types }),
    ]);
  });
});

describe("audio and PDFs (ADR-1070)", () => {
  const limits = normalizeMediaLimits({
    max_items: 20,
    kinds: [
      { kind: "image", purpose: "post_photo", content_types: ["image/jpeg"], max_bytes: 1, max_count: 20, max_seconds: null },
      { kind: "audio", purpose: "post_audio", content_types: ["audio/mpeg", "audio/mp4", "audio/webm"], max_bytes: 1, max_count: 20, max_seconds: 600 },
      { kind: "file", purpose: "post_file", content_types: ["application/pdf"], max_bytes: 1, max_count: 20, max_seconds: null },
    ],
  });

  it("reads audio and file kinds from the server", () => {
    expect(limits.kinds.map((entry) => entry.kind)).toEqual(["photo", "audio", "file"]);
    expect(maxClipMinutes(limits)).toBe(10);
  });

  it("knows a recording and an MP3 by type or extension, without codec parameters", () => {
    expect(contentTypeOf({ type: "audio/webm;codecs=opus", name: "Recording.webm" })).toBe("audio/webm");
    expect(contentTypeOf({ type: "audio/mp3", name: "cue.mp3" })).toBe("audio/mpeg");
    expect(contentTypeOf({ type: "", name: "voice.m4a" })).toBe("audio/mp4");
    expect(contentTypeOf({ type: "", name: "Programme.PDF" })).toBe("application/pdf");
    expect(mediaKindOf({ type: "audio/webm;codecs=opus", name: "r.webm" }, limits)).toBe("audio");
    expect(mediaKindOf({ type: "application/pdf", name: "a.pdf" }, limits)).toBe("file");
  });

  it("mixes them with photos, and refuses what the server takes not", () => {
    const { accepted, refusal } = admitFiles(
      [],
      [
        { type: "image/jpeg", name: "a.jpg" },
        { type: "audio/mpeg", name: "b.mp3" },
        { type: "application/pdf", name: "c.pdf" },
        { type: "application/msword", name: "d.doc" },
      ],
      limits,
    );
    expect(accepted.map((entry) => entry.kind)).toEqual(["photo", "audio", "file"]);
    expect(refusal).toBe("unsupported");
    expect(validComposition(["photo", "audio", "file"], limits)).toBe(true);
  });

  it("puts photos, videos and GIFs in the carousel, the rest below it", () => {
    expect(["image", "video", "gif", "audio", "file"].filter(isVisualKind)).toEqual(["image", "video", "gif"]);
    expect(isTimedKind("audio")).toBe(true);
    expect(isTimedKind("file")).toBe(false);
  });

  it("formats a file size in the reader's locale", () => {
    expect(formatFileSize(500, "en")).toBe("1 KB");
    expect(formatFileSize(840 * 1024, "en")).toBe("840 KB");
    expect(formatFileSize(2.4 * 1024 * 1024, "el")).toBe("2,4 MB");
  });

  it("records Opus in WebM where it can, else what Safari writes", () => {
    expect(recorderMimeType(() => true)).toBe("audio/webm;codecs=opus");
    expect(recorderMimeType((type) => type === "audio/mp4")).toBe("audio/mp4");
    expect(recorderMimeType(() => false)).toBe("");
  });
});

describe("message limits (ADR-1090)", () => {
  it("reads message_kinds, files beyond PDFs included", async () => {
    const { normalizeMessageLimits, contentTypeOf, mediaKindOf } = await import("@/lib/post-media");
    const limits = normalizeMessageLimits({
      message_kinds: [
        { kind: "image", purpose: "post_photo", content_types: ["image/jpeg"], max_bytes: 10, max_count: 10, max_seconds: null },
        { kind: "file", purpose: "message_file", content_types: ["application/pdf", "text/csv"], max_bytes: 26_214_400, max_count: 10 },
      ],
    });
    expect(limits.max_items).toBe(10);
    expect(limits.kinds.map((entry) => entry.kind)).toEqual(["photo", "file"]);
    expect(contentTypeOf({ name: "kg.csv", type: "application/vnd.ms-excel" })).toBe("text/csv");
    expect(contentTypeOf({ name: "Πρόγραμμα.docx", type: "" })).toBe(
      "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    );
    expect(mediaKindOf({ name: "kg.csv", type: "text/csv" }, limits)).toBe("file");
    expect(normalizeMessageLimits({})).toEqual({ max_items: 0, kinds: [] });
  });
});
