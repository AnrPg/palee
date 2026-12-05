"use client";

import { useEffect, useMemo, useRef } from "react";

import type { MessageAttachment } from "@/api/conversations";
import { fixOf, liveEntry, liveUntil, shouldSendFix, type Fix } from "@/lib/message-attachments";

type Shared = { id: string; mine: boolean; attachments?: MessageAttachment[] | null };

/**
 * Keeps your live location moving while this conversation is open
 * (ADR-1090): the newest message of yours with a live location still
 * running gets a fix every 15 seconds, or sooner after 25 m, until it ends.
 * It stops with the app (no background tracking).
 */
export function useLiveLocationShare<M extends Shared>(
  messages: M[],
  move: (messageId: string, fix: Fix) => Promise<unknown>,
) {
  // The newest live location of yours; whether it still runs is checked when sharing starts.
  const target = useMemo(() => {
    for (let index = messages.length - 1; index >= 0; index -= 1) {
      const message = messages[index];
      const entry = message.mine ? liveEntry(message.attachments) : null;
      const until = entry ? liveUntil(entry) : null;
      if (until) return { id: message.id, until: until.getTime() };
    }
    return null;
  }, [messages]);
  const moveRef = useRef(move);
  useEffect(() => {
    moveRef.current = move;
  });

  const targetId = target?.id ?? null;
  const until = target?.until ?? 0;
  useEffect(() => {
    if (!targetId || until <= Date.now() || typeof navigator === "undefined" || !navigator.geolocation) return;
    let last: { fix: Fix; at: number } | null = null;
    let stopped = false;
    let watch = -1;
    let timer = 0;
    const stop = () => {
      stopped = true;
      navigator.geolocation.clearWatch(watch);
      window.clearTimeout(timer);
    };
    watch = navigator.geolocation.watchPosition(
      (position) => {
        const now = Date.now();
        if (stopped || now >= until) return stop();
        const fix = fixOf(position);
        if (!shouldSendFix(last, fix, now)) return;
        last = { fix, at: now };
        void moveRef.current(targetId, fix).catch((error: unknown) => {
          // Stopped elsewhere (another device, «Σταμάτα») or ended: nothing more to send.
          const code = (error as { payload?: { code?: string } })?.payload?.code;
          if (code === "live_location_ended") stop();
        });
      },
      () => undefined,
      { enableHighAccuracy: true, maximumAge: 10_000 },
    );
    timer = window.setTimeout(stop, Math.max(0, until - Date.now()));
    return stop;
  }, [targetId, until]);
}
