import { describe, expect, it } from "vitest";

import type { MessageAttachment } from "@/api/conversations";
import {
  canSend,
  distanceMeters,
  fixOf,
  isLiveNow,
  liveEntry,
  locationRequest,
  mapLink,
  shouldSendFix,
  splitAttachments,
} from "@/lib/message-attachments";

const NOW = Date.parse("2026-12-05T18:00:00Z");
const live = (until: string): MessageAttachment => ({ kind: "location", mode: "live", lat: 37.9, lng: 23.7, live_until: until });

describe("message attachments", () => {
  it("splits photos and videos from files and locations, in order", () => {
    const entries: MessageAttachment[] = [
      { kind: "file", id: "f" },
      { kind: "image", id: "a" },
      { kind: "location", mode: "pinned", lat: 1, lng: 2 },
      { kind: "video", id: "b" },
    ];
    const split = splitAttachments(entries);
    expect(split.visual.map((entry) => entry.id)).toEqual(["a", "b"]);
    expect(split.files.map((entry) => entry.id)).toEqual(["f"]);
    expect(split.locations).toHaveLength(1);
    expect(splitAttachments(null).visual).toEqual([]);
  });

  it("knows whether a live location still moves", () => {
    expect(isLiveNow(live("2026-12-05T18:10:00Z"), NOW)).toBe(true);
    expect(isLiveNow(live("2026-12-05T17:59:59Z"), NOW)).toBe(false);
    expect(isLiveNow({ kind: "location", mode: "pinned", lat: 1, lng: 2 }, NOW)).toBe(false);
    expect(liveEntry([{ kind: "image" }, live("2026-12-05T18:10:00Z")])?.mode).toBe("live");
    expect(liveEntry([])).toBeNull();
  });

  it("sends a fix every 15 s, or after 25 m but not within 5 s", () => {
    const at = NOW;
    const here = { lat: 37.9, lng: 23.7 };
    const near = { lat: 37.90005, lng: 23.7 }; // ~5.6 m
    const far = { lat: 37.9004, lng: 23.7 }; // ~44 m
    expect(shouldSendFix(null, here, at)).toBe(true);
    expect(shouldSendFix({ fix: here, at }, near, at + 14_000)).toBe(false);
    expect(shouldSendFix({ fix: here, at }, near, at + 15_000)).toBe(true);
    expect(shouldSendFix({ fix: here, at }, far, at + 4_000)).toBe(false);
    expect(shouldSendFix({ fix: here, at }, far, at + 6_000)).toBe(true);
    expect(Math.round(distanceMeters(here, far))).toBe(44);
  });

  it("builds the API's location request", () => {
    const fix = fixOf({ coords: { latitude: 37.98381234, longitude: 23.72754321, accuracy: 12.6 } });
    expect(fix).toEqual({ lat: 37.983812, lng: 23.727543, accuracy_m: 13 });
    expect(locationRequest("live", fix, { liveMinutes: 60 })).toEqual({ mode: "live", lat: 37.983812, lng: 23.727543, accuracy_m: 13, live_minutes: 60 });
    expect(locationRequest("pinned", { lat: 1, lng: 2 }, { label: "  Box   Γλυφάδα " })).toEqual({ mode: "pinned", lat: 1, lng: 2, label: "Box Γλυφάδα" });
  });

  it("opens the point in the device's maps", () => {
    expect(mapLink({ lat: 37.9, lng: 23.7 }, "Mozilla/5.0 (Linux; Android 14)")).toBe(
      "https://www.google.com/maps/search/?api=1&query=37.900000%2C23.700000",
    );
    expect(mapLink({ lat: 37.9, lng: 23.7, label: "Box Γλυφάδα" }, "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0)")).toBe(
      "https://maps.apple.com/?ll=37.900000,23.700000&q=Box%20%CE%93%CE%BB%CF%85%CF%86%CE%AC%CE%B4%CE%B1",
    );
  });

  it("sends text, uploads or a location, never while an upload is unfinished", () => {
    expect(canSend("  ", 0, false, false)).toBe(false);
    expect(canSend("", 1, false, false)).toBe(true);
    expect(canSend("", 0, true, false)).toBe(true);
    expect(canSend("hi", 1, false, true)).toBe(false);
  });
});
