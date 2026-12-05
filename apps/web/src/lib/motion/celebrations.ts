/**
 * Celebrations (ANR 2026-12-05): the app cheers when something good happens.
 * ANR's pick «Σε κάθε επιτυχία»: every booking, check-in, payment and logged
 * workout gets confetti, and the big moments get their own show.
 *
 * Screens never draw effects themselves. They announce WHAT happened with
 * `celebrate(...)`; the policy below decides HOW it looks, and the one
 * CelebrationLayer (mounted in the root layout) draws it. So a new success
 * needs one line at its call site, and the look changes in one place.
 */
import type { OutboxCommandKind } from "@/lib/offline-command-outbox";

export type Origin = { x: number; y: number };

export type Celebration =
  | { kind: "booking" | "checkin" | "payment" | "workout"; origin?: Origin }
  | { kind: "pr"; label?: string | null }
  | { kind: "streak"; weeks: number; label: string }
  | { kind: "weeklyGoal"; label?: string | null }
  | { kind: "badge"; label: string; symbol?: string | null }
  | { kind: "kudos"; origin: Origin };

export type CelebrationKind = Celebration["kind"];

/** What the layer draws: particles on the canvas, and at most one card. */
export type Effect =
  | { type: "confetti"; amount: "small" | "big"; origin?: Origin }
  | { type: "fireworks" }
  | { type: "hearts"; origin: Origin }
  | { type: "stamp"; label: string | null }
  | { type: "flame"; weeks: number; label: string }
  | { type: "badge"; label: string; symbol: string | null };

/** The one place that turns a success into effects. Pure, so it is tested. */
export function effectsFor(celebration: Celebration): Effect[] {
  switch (celebration.kind) {
    case "booking":
    case "checkin":
    case "payment":
    case "workout":
      return [{ type: "confetti", amount: "small", origin: celebration.origin }];
    case "pr":
      return [{ type: "stamp", label: celebration.label ?? null }, { type: "confetti", amount: "big" }];
    case "streak":
      return [{ type: "flame", weeks: celebration.weeks, label: celebration.label }, { type: "confetti", amount: "small" }];
    case "weeklyGoal":
      return [{ type: "fireworks" }];
    case "badge":
      return [{ type: "badge", label: celebration.label, symbol: celebration.symbol ?? null }, { type: "confetti", amount: "small" }];
    case "kudos":
      return [{ type: "hearts", origin: celebration.origin }];
  }
}

/**
 * Outbox commands (ADR-120) that are a person's own success. Staff approving
 * or rejecting and comment edits are routine work, not a moment to cheer.
 */
export function celebrationForCommand(kind: OutboxCommandKind): Celebration | null {
  switch (kind) {
    case "booking.request":
      return { kind: "booking" };
    case "training_log.create":
      return { kind: "workout" };
    default:
      return null;
  }
}

type Listener = (celebration: Celebration) => void;
const listeners = new Set<Listener>();

/** Announce a success. Nothing happens when no layer is mounted (tests, SSR). */
export function celebrate(celebration: Celebration): void {
  for (const listener of listeners) {
    try {
      listener(celebration);
    } catch {
      // A broken effect must never break the action that succeeded.
    }
  }
}

/** The CelebrationLayer's subscription. Returns the unsubscribe function. */
export function onCelebrate(listener: Listener): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

/** The centre of an element on screen, where a burst starts. */
export function originOf(element: Element | null | undefined): Origin | undefined {
  if (!element) return undefined;
  const rect = element.getBoundingClientRect();
  return { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 };
}
