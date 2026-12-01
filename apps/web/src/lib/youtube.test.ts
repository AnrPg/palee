import { describe, expect, it } from "vitest";

import { hasLinks, splitLinkedText, startSeconds, youtubeEmbedUrl, youtubeThumbnailUrl, youtubeVideo } from "@/lib/youtube";

describe("youtubeVideo", () => {
  it.each([
    ["https://www.youtube.com/watch?v=dQw4w9WgXcQ", "dQw4w9WgXcQ", false],
    ["https://youtube.com/watch?feature=share&v=dQw4w9WgXcQ", "dQw4w9WgXcQ", false],
    ["https://m.youtube.com/watch?v=dQw4w9WgXcQ", "dQw4w9WgXcQ", false],
    ["https://youtu.be/dQw4w9WgXcQ?si=abc", "dQw4w9WgXcQ", false],
    ["https://www.youtube.com/shorts/efQNaLz43PM", "efQNaLz43PM", true],
    ["https://www.youtube.com/embed/dQw4w9WgXcQ", "dQw4w9WgXcQ", false],
    ["https://www.youtube.com/live/dQw4w9WgXcQ", "dQw4w9WgXcQ", false],
    ["http://youtu.be/dQw4w9WgXcQ", "dQw4w9WgXcQ", false],
  ])("reads %s", (url, id, portrait) => {
    expect(youtubeVideo(url)).toMatchObject({ id, portrait });
  });

  it.each([
    "https://www.youtube.com/channel/UC123",
    "https://www.youtube.com/watch?v=short",
    "https://vimeo.com/123456",
    "https://evil.com/shorts/efQNaLz43PM",
    "https://youtube.com.evil.com/watch?v=dQw4w9WgXcQ",
    "javascript:alert(1)",
    "not a url",
    "",
    null,
  ])("ignores %s", (url) => {
    expect(youtubeVideo(url)).toBeNull();
  });

  it("keeps the start time", () => {
    expect(youtubeVideo("https://youtu.be/dQw4w9WgXcQ?t=1m30s")?.start).toBe(90);
    expect(youtubeVideo("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42")?.start).toBe(42);
  });
});

describe("startSeconds", () => {
  it("reads seconds and h/m/s", () => {
    expect(startSeconds("75")).toBe(75);
    expect(startSeconds("1h2m3s")).toBe(3723);
    expect(startSeconds("0")).toBeNull();
    expect(startSeconds("abc")).toBeNull();
    expect(startSeconds("")).toBeNull();
  });
});

describe("urls", () => {
  it("builds the thumbnail and the privacy-enhanced embed", () => {
    expect(youtubeThumbnailUrl("efQNaLz43PM")).toBe("https://i.ytimg.com/vi/efQNaLz43PM/hqdefault.jpg");
    const embed = new URL(youtubeEmbedUrl({ id: "efQNaLz43PM", portrait: true, start: 12 }));
    expect(embed.origin).toBe("https://www.youtube-nocookie.com");
    expect(embed.pathname).toBe("/embed/efQNaLz43PM");
    expect(embed.searchParams.get("autoplay")).toBe("1");
    expect(embed.searchParams.get("start")).toBe("12");
  });
});

describe("splitLinkedText", () => {
  it("leaves text without links whole", () => {
    expect(splitLinkedText("5 x 6 strict pull ups")).toEqual([{ kind: "text", text: "5 x 6 strict pull ups" }]);
    expect(hasLinks("5 x 6 strict pull ups")).toBe(false);
  });

  it("drops the brackets around a video link, as coaches write them", () => {
    const text = "B1. Z- press with barbell\n(https://www.youtube.com/shorts/AVoshHZVCAM)\n5 x 6";
    expect(splitLinkedText(text)).toEqual([
      { kind: "text", text: "B1. Z- press with barbell\n" },
      { kind: "video", url: "https://www.youtube.com/shorts/AVoshHZVCAM", video: { id: "AVoshHZVCAM", portrait: true, start: null } },
      { kind: "text", text: "\n5 x 6" },
    ]);
  });

  it("stops a link at a closing bracket that is not its own", () => {
    const text = "θεση hollow (κυκλο https://www.youtube.com/shorts/efQNaLz43PM)\nA3.";
    const segments = splitLinkedText(text);
    expect(segments[1]).toMatchObject({ kind: "video", url: "https://www.youtube.com/shorts/efQNaLz43PM" });
    expect(segments[2]).toEqual({ kind: "text", text: ")\nA3." });
  });

  it("leaves trailing punctuation out of the link and keeps other links as links", () => {
    expect(splitLinkedText("See https://palee.app/help. Then https://youtu.be/dQw4w9WgXcQ!")).toEqual([
      { kind: "text", text: "See " },
      { kind: "link", url: "https://palee.app/help" },
      { kind: "text", text: ". Then " },
      { kind: "video", url: "https://youtu.be/dQw4w9WgXcQ", video: { id: "dQw4w9WgXcQ", portrait: false, start: null } },
      { kind: "text", text: "!" },
    ]);
  });

  it("keeps the text around every link, so nothing the coach wrote is lost", () => {
    const text = "a https://youtu.be/dQw4w9WgXcQ b https://x.org c";
    const rebuilt = splitLinkedText(text)
      .map((segment) => (segment.kind === "text" ? segment.text : segment.url))
      .join("");
    expect(rebuilt).toBe(text);
  });
});
