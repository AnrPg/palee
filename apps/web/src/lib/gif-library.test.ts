import { describe, expect, it } from "vitest";

import { gifRef, libraryFor, normalizeGifLibraries } from "@/lib/gif-library";
import { GIF_ADAPTERS, GIF_API_ORIGINS, GIF_MEDIA_ORIGINS } from "@/lib/gif-providers";

describe("GIF libraries (ADR-1075)", () => {
  it("reads the server's libraries in order, each id once, dropping unknown ones", () => {
    const libraries = normalizeGifLibraries({
      gif_libraries: [
        { id: "giphy", provider: "giphy", api_key: "g", rating: "pg-13", locale: null },
        { id: "klipy", provider: "klipy", api_key: "k", rating: "pg-13", locale: null },
        { id: "klipy_gr", provider: "klipy", api_key: "k", rating: "pg-13", locale: "GR" },
        { id: "klipy", provider: "klipy", api_key: "k2", rating: "pg-13", locale: null },
        { id: "tenor", provider: "tenor", api_key: "t", rating: "g", locale: null },
        { id: "x", provider: "klipy", api_key: "", rating: "g", locale: null },
      ],
    });
    expect(libraries.map((library) => [library.id, library.locale])).toEqual([
      ["giphy", null],
      ["klipy", null],
      ["klipy_gr", "gr"],
    ]);
    expect(libraryFor(libraries, "klipy")?.id).toBe("klipy");
    expect(libraryFor(libraries, "tenor")).toBeNull();
  });

  it("falls back to gif_search from servers older than ADR-1075, and a strict default rating", () => {
    expect(normalizeGifLibraries({ gif_search: { provider: "giphy", api_key: "g" } })).toEqual([
      { id: "giphy", provider: "giphy", api_key: "g", rating: "g", locale: null },
    ]);
    expect(normalizeGifLibraries({ gif_libraries: [], gif_search: null })).toEqual([]);
    expect(normalizeGifLibraries(null)).toEqual([]);
  });

  it("names GIFs as posts keep them and lists every provider's origins for the CSP", () => {
    expect(gifRef({ provider: "klipy", id: "a-1" })).toBe("klipy:a-1");
    expect(Object.keys(GIF_ADAPTERS).sort()).toEqual(["giphy", "klipy"]);
    expect(GIF_API_ORIGINS).toContain("https://api.klipy.com");
    expect(GIF_MEDIA_ORIGINS).toContain("https://*.klipy.com");
  });
});
