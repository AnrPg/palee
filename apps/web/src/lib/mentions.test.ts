import { describe, expect, it } from "vitest";

import {
  activeMention,
  insertMention,
  mentionPlainText,
  mentionSegments,
  serializeMentions,
  taggedMe,
  type MentionInfo,
} from "./mentions";

const ANNA = "11111111-1111-4111-8111-111111111111";
const annaToken = `@[u:${ANNA}]`;
const anna: MentionInfo = { token: annaToken, kind: "user", id: ANNA, name: "Άννα", href: `/people/${ANNA}`, removed: false };

describe("mentions (ADR-1040)", () => {
  it("splits a body into text and tokens with what they stand for", () => {
    const segments = mentionSegments(`Fran με ${annaToken} και @[all]!`, [anna]);
    expect(segments.map((segment) => segment.type)).toEqual(["text", "mention", "text", "mention", "text"]);
    expect(mentionPlainText(`Fran με ${annaToken} και @[all]!`, [anna])).toBe("Fran με @Άννα και @all!");
  });

  it("shows a token nobody describes with the fallback", () => {
    expect(mentionPlainText(annaToken, [], "@…")).toBe("@…");
  });

  it("finds the @word being typed only after a space or at the start", () => {
    expect(activeMention("Γεια @Άν", 8)).toEqual({ start: 5, query: "Άν" });
    expect(activeMention("@", 1)).toEqual({ start: 0, query: "" });
    expect(activeMention("mail@x", 6)).toBeNull();
    expect(activeMention("@Άννα Μ", 7)).toBeNull();
  });

  it("puts the picked name in and turns picks into tokens on send", () => {
    const { text, caret } = insertMention("Γεια @Άν", 5, 8, "Άννα");
    expect(text).toBe("Γεια @Άννα ");
    expect(caret).toBe(11);
    expect(serializeMentions(`${text}και @Άνναμπελ`, [{ label: "Άννα", token: annaToken }])).toBe(
      `Γεια ${annaToken} και @Άνναμπελ`,
    );
    // A longer name is replaced before a shorter one it starts with.
    expect(
      serializeMentions("@Άννα Μ. και @Άννα", [
        { label: "Άννα", token: annaToken },
        { label: "Άννα Μ.", token: "@[u:22222222-2222-4222-8222-222222222222]" },
      ]),
    ).toBe(`@[u:22222222-2222-4222-8222-222222222222] και ${annaToken}`);
  });

  it("knows when the viewer is tagged and has not removed it", () => {
    expect(taggedMe([anna], ANNA)).toBe(true);
    expect(taggedMe([{ ...anna, removed: true }], ANNA)).toBe(false);
    expect(taggedMe([anna], "someone-else")).toBe(false);
  });
});

describe("@class (ADR-1040)", () => {
  const token = "@[class:55555555-5555-4555-8555-555555555555]";

  it("reads as the class's time on the box's clock", () => {
    const mention: MentionInfo = { token, kind: "special", name: "class", local_time: "18:00", removed: false };
    expect(mentionPlainText(`${token} σχοινιά`, [mention])).toBe("@class 18:00 σχοινιά");
  });

  it("goes back to its token when picked", () => {
    expect(serializeMentions("@class 18:00 σχοινιά", [{ label: "class 18:00", token }])).toBe(`${token} σχοινιά`);
  });
});
