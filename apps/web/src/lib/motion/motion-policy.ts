/**
 * Palee motion (ANR 2026-12-05, «Παιχνιδιάρικη» feel): one set of values for
 * the whole app. globals.css carries the same numbers as --motion-* variables
 * for CSS motion; this module is the source for motion driven from JavaScript
 * (Web Animations, the celebration canvas). Change both together: the guard
 * test in motion-policy.test.ts keeps them equal.
 */
export const MOTION = {
  /** Main duration: entrances, sheets, pops. */
  durationMs: 460,
  /** Fades and small state changes. */
  fastMs: 220,
  /** The playful spring: overshoots, then settles. */
  ease: "cubic-bezier(0.34, 2, 0.6, 1)",
  /** No overshoot: things that must not pass their resting place (sheets). */
  easeOut: "cubic-bezier(0.2, 0, 0, 1)",
  /** How far things travel when they enter, in px. */
  distancePx: 30,
  /** How much a pressed control shrinks. */
  pressScale: 0.86,
} as const;

/**
 * Motion runs only where the person has not asked for less of it and the
 * page can tell: no window (server render), no matchMedia (old WebViews,
 * jsdom in unit tests) or «Μείωση κίνησης» all mean no motion.
 */
export function motionAllowed(win: Pick<Window, "matchMedia"> | undefined = typeof window === "undefined" ? undefined : window): boolean {
  if (!win || typeof win.matchMedia !== "function") return false;
  try {
    return win.matchMedia("(prefers-reduced-motion: no-preference)").matches;
  } catch {
    return false;
  }
}

/** Element.animate exists (Safari 13.1+, every evergreen browser). */
export function canAnimate(element: Element | null | undefined): element is Element & { animate: Element["animate"] } {
  return Boolean(element) && typeof (element as Element).animate === "function";
}
