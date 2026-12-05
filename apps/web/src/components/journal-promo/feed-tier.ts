"use client";

import { useCallback, useSyncExternalStore } from "react";

import { FEED_TIERS, type FeedTier } from "@/api/community";
import { readStorage, writeStorage } from "@/lib/onboarding";

const TIER_KEY = "palee:feed-tier";
const TIER_EVENT = "palee:feed-tier";

function rememberedTier(): FeedTier | null {
  const value = readStorage("local", TIER_KEY);
  return (FEED_TIERS as readonly string[]).includes(value ?? "") ? (value as FeedTier) : null;
}

function subscribe(onChange: () => void) {
  window.addEventListener(TIER_EVENT, onChange);
  window.addEventListener("storage", onChange);
  return () => {
    window.removeEventListener(TIER_EVENT, onChange);
    window.removeEventListener("storage", onChange);
  };
}

/** On the server nothing is remembered yet, so the Feed waits for the browser. */
const serverTier = (): FeedTier | null | undefined => undefined;

/** Remember the Feed's tier: the bar at the top and the posts below read the same choice. */
export function chooseFeedTier(tier: FeedTier) {
  writeStorage("local", TIER_KEY, tier);
  window.dispatchEvent(new Event(TIER_EVENT));
}

/**
 * ADR-1050: the Feed's tier, shared by «Φίλοι · Box · Palee · Γύρω μου» and
 * the posts. The last choice is remembered; the first visit opens on «Box»
 * when the member has a club, else on «Palee», so nobody starts on an empty
 * list. `undefined` until the browser has answered.
 */
export function useFeedTier(hasClubs: boolean): [FeedTier | undefined, (tier: FeedTier) => void] {
  const stored = useSyncExternalStore(subscribe, rememberedTier, serverTier);
  const choose = useCallback((tier: FeedTier) => chooseFeedTier(tier), []);
  if (stored === undefined) return [undefined, choose];
  return [stored ?? (hasClubs ? "box" : "palee"), choose];
}
