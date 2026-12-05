import { describe, expect, it } from "vitest";

import type { GifLibraryConfig } from "@/lib/gif-library";
import { giphy, giphyByIdsUrl, giphyLang, giphySearchUrl, isGiphyId, parseGiphyGif, parseGiphyList } from "@/lib/giphy";

const config: GifLibraryConfig = { id: "giphy", provider: "giphy", api_key: "k", rating: "pg-13", locale: null };
const raw = {
  id: "abc123",
  title: "Jump",
  username: "palee",
  images: {
    original: { url: "https://media2.giphy.com/media/abc123/giphy.gif", mp4: "https://media2.giphy.com/media/abc123/giphy.mp4", width: "480", height: "270" },
    fixed_width: { mp4: "https://media2.giphy.com/media/abc123/200w.mp4" },
    original_still: { url: "https://media2.giphy.com/media/abc123/giphy_s.gif" },
  },
};

describe("GIPHY (ADR-1070)", () => {
  it("reads a GIF as GIPHY sends it", () => {
    expect(parseGiphyGif(raw)).toEqual({
      provider: "giphy",
      id: "abc123",
      title: "Jump",
      author: "palee",
      previewMp4: "https://media2.giphy.com/media/abc123/200w.mp4",
      mp4: "https://media2.giphy.com/media/abc123/giphy.mp4",
      still: "https://media2.giphy.com/media/abc123/giphy_s.gif",
      width: 480,
      height: 270,
    });
  });

  it("keeps only GIPHY's own https URLs and skips unusable GIFs", () => {
    expect(parseGiphyGif({ ...raw, images: { original: { mp4: "https://evil.example/x.mp4" } } })).toBeNull();
    expect(parseGiphyGif({ ...raw, images: { original: { mp4: "http://media.giphy.com/x.mp4" } } })).toBeNull();
    expect(parseGiphyGif({ ...raw, images: { original: { mp4: "https://not a url" } } })).toBeNull();
    expect(parseGiphyGif({ ...raw, id: "../x" })).toBeNull();
    expect(parseGiphyGif(null)).toBeNull();
    expect(parseGiphyList({ data: [raw, { id: "x" }, null] }).map((gif) => gif.id)).toEqual(["abc123"]);
    expect(parseGiphyList({})).toEqual([]);
  });

  it("builds search, trending and by-id requests with the rating", () => {
    const search = new URL(giphySearchUrl(config, "  burpees ", "pt-PT", 2));
    expect(search.pathname).toBe("/v1/gifs/search");
    expect(search.searchParams.get("q")).toBe("burpees");
    expect(search.searchParams.get("lang")).toBe("pt");
    expect(search.searchParams.get("rating")).toBe("pg-13");
    expect(search.searchParams.get("offset")).toBe("24");
    expect(new URL(giphySearchUrl(config, "", "el")).pathname).toBe("/v1/gifs/trending");
    expect(new URL(giphyByIdsUrl(config, ["a1", "bad/id", "b2"])).searchParams.get("ids")).toBe("a1,b2");
    expect(giphyLang("el")).toBe("el");
  });

  it("is an adapter that matches answers by id and uses our placeholder", () => {
    expect(isGiphyId("abc")).toBe(true);
    expect(isGiphyId("a b")).toBe(false);
    const gif = parseGiphyGif(raw)!;
    expect(giphy.answers("abc123", gif)).toBe(true);
    expect(giphy.answers("abc1234", gif)).toBe(false);
    expect(giphy.requiredPlaceholder).toBeNull();
  });
});
