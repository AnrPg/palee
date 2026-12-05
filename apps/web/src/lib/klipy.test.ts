import { describe, expect, it } from "vitest";

import type { GifLibraryConfig } from "@/lib/gif-library";
import { isKlipySlug, klipy, klipyByIdsUrl, klipyContentFilter, klipySearchUrl, parseKlipyGif, parseKlipyList } from "@/lib/klipy";

const config: GifLibraryConfig = { id: "klipy", provider: "klipy", api_key: "key/with?odd", rating: "pg-13", locale: null };
const greek: GifLibraryConfig = { ...config, id: "klipy_gr", locale: "gr" };
const media = (name: string, size: number) => ({
  mp4: { url: `https://static.klipy.com/ii/x/${name}.mp4`, width: size, height: size },
  jpg: { url: `https://static.klipy.com/ii/x/${name}.jpg`, width: size, height: size },
});
// As KLIPY answers (2026-12-05): search slugs carry a `--suffix`, items answer the bare slug.
const raw = { id: 1831421528728728, slug: "pengu-pudgy-312--kLh1Pvodv", title: "Dumbbell", type: "gif", file: { hd: media("hd", 300), sm: media("sm", 220) } };

describe("KLIPY (ADR-1075)", () => {
  it("reads a GIF as KLIPY sends it", () => {
    expect(parseKlipyGif(raw)).toEqual({
      provider: "klipy",
      id: "pengu-pudgy-312--kLh1Pvodv",
      title: "Dumbbell",
      author: "",
      previewMp4: "https://static.klipy.com/ii/x/sm.mp4",
      mp4: "https://static.klipy.com/ii/x/hd.mp4",
      still: "https://static.klipy.com/ii/x/hd.jpg",
      width: 300,
      height: 300,
    });
  });

  it("skips ads, foreign hosts and broken items, and reads both answer shapes", () => {
    expect(parseKlipyGif({ ...raw, type: "ad" })).toBeNull();
    expect(parseKlipyGif({ ...raw, file: { hd: { mp4: { url: "https://evil.example/x.mp4" } } } })).toBeNull();
    expect(parseKlipyGif({ ...raw, slug: "../x" })).toBeNull();
    expect(parseKlipyList({ result: true, data: { data: [raw, { slug: "x" }, null] } }).map((gif) => gif.id)).toEqual([raw.slug]);
    expect(parseKlipyList({ data: [raw] })).toHaveLength(1);
    expect(parseKlipyList({})).toEqual([]);
  });

  it("builds search, trending and by-slug requests with the content filter and the country", () => {
    const search = new URL(klipySearchUrl(greek, " burpees ", "el", 2));
    expect(search.origin).toBe("https://api.klipy.com");
    expect(search.pathname).toBe("/api/v1/key%2Fwith%3Fodd/gifs/search");
    expect(search.searchParams.get("q")).toBe("burpees");
    expect(search.searchParams.get("locale")).toBe("gr");
    expect(search.searchParams.get("content_filter")).toBe("low");
    expect(search.searchParams.get("page")).toBe("2");
    const trending = new URL(klipySearchUrl(config, "", "el"));
    expect(trending.pathname.endsWith("/gifs/trending")).toBe(true);
    expect(trending.searchParams.has("locale")).toBe(false);
    expect(new URL(klipyByIdsUrl(config, ["a-1", "bad/slug", "b_2"])).searchParams.get("slugs")).toBe("a-1,b_2");
  });

  it("maps ratings to KLIPY's filter, matches suffixed slugs, and asks for its placeholder", () => {
    expect(["g", "pg", "pg-13", "r"].map((rating) => klipyContentFilter(rating as "g"))).toEqual(["high", "medium", "low", "off"]);
    expect(isKlipySlug("-x")).toBe(false);
    const bare = { ...parseKlipyGif(raw)!, id: "pengu-pudgy-312" };
    expect(klipy.answers("pengu-pudgy-312--kLh1Pvodv", bare)).toBe(true);
    expect(klipy.answers("pengu-pudgy-3120", bare)).toBe(false);
    expect(klipy.requiredPlaceholder).toBe("Search KLIPY");
  });
});
