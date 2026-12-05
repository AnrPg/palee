import { readFileSync } from "node:fs";
import { join } from "node:path";

import { describe, expect, it } from "vitest";

import { MOTION, canAnimate, motionAllowed } from "./motion-policy";

const css = readFileSync(join(__dirname, "..", "..", "app", "globals.css"), "utf8");
const token = (name: string) => css.match(new RegExp(`${name}:\\s*([^;]+);`))?.[1]?.trim();

describe("motion policy", () => {
  it("allows motion only where the person did not ask for less of it", () => {
    const media = (matches: boolean) => ({ matchMedia: () => ({ matches }) as unknown as MediaQueryList });
    expect(motionAllowed(media(true))).toBe(true);
    expect(motionAllowed(media(false))).toBe(false);
    expect(motionAllowed(undefined)).toBe(false);
    expect(motionAllowed({} as Pick<Window, "matchMedia">)).toBe(false);
    expect(motionAllowed({ matchMedia: () => { throw new Error("old WebView"); } })).toBe(false);
  });

  it("is off in unit tests (jsdom has no matchMedia)", () => {
    expect(motionAllowed()).toBe(false);
  });

  it("keeps the CSS tokens equal to the JavaScript ones", () => {
    expect(token("--motion-dur")).toBe(`${MOTION.durationMs}ms`);
    expect(token("--motion-dur-fast")).toBe(`${MOTION.fastMs}ms`);
    expect(token("--motion-ease")).toBe(MOTION.ease);
    expect(token("--motion-ease-out")).toBe(MOTION.easeOut);
    expect(token("--motion-distance")).toBe(`${MOTION.distancePx}px`);
  });

  it("puts every looping or entrance animation of the motion layer behind no-preference", () => {
    const section = css.slice(css.indexOf("Palee motion (ANR 2026-12-05)"));
    const gated = section.slice(section.indexOf("@media (prefers-reduced-motion: no-preference)"));
    for (const rule of [".motion-rise", ".motion-stagger > *", ".motion-flame", "[data-error-notice]", '[data-motion="sheet"]', "[data-reveal] > .quote-word"]) {
      expect(gated, rule).toContain(rule);
    }
  });

  it("knows when an element can run Web Animations", () => {
    expect(canAnimate(null)).toBe(false);
    expect(canAnimate({ animate: () => ({}) } as unknown as Element)).toBe(true);
  });
});
