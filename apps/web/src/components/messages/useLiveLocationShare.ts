"use client";

import { useEffect, useMemo, useRef } from "react";
import { useTranslations } from "next-intl";

import type { MessageAttachment } from "@/api/conversations";
import { fixOf, liveEntry, liveUntil, shouldSendFix, type Fix } from "@/lib/message-attachments";
import { backgroundLocationSupported, backgroundShares } from "@/lib/platform/background-location";

type Shared = { id: string; mine: boolean; attachments?: MessageAttachment[] | null };

/**
 * Keeps your live location moving while this conversation is open
 * (ADR-1090): the newest message of yours with a live location still
 * running gets a fix every 15 seconds, or sooner after 25 m, until it ends.
 * In a browser it stops when the conversation closes. Inside the store apps
 * it goes on in the background and on other screens (background-location.ts)
 * until it ends or is stopped.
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
  const t = useTranslations("MessageExtras");
  const words = { title: t("liveNoticeTitle"), body: t("liveNoticeBody") };
  const wordsRef = useRef(words);
  useEffect(() => {
    moveRef.current = move;
    wordsRef.current = words;
  });

  const targetId = target?.id ?? null;
  const until = target?.until ?? 0;
  const shownRef = useRef<string | null>(null);

  // In the apps: hand it to the background watcher, which outlives this screen.
  useEffect(() => {
    if (!backgroundLocationSupported()) return;
    const previous = shownRef.current;
    shownRef.current = targetId;
    // Here it stopped («Σταμάτα») or a newer one replaced it.
    if (previous && previous !== targetId) backgroundShares.stop(previous);
    if (!targetId) return;
    if (until <= Date.now()) return backgroundShares.stop(targetId);
    backgroundShares.start({
      messageId: targetId,
      until,
      send: (fix) => moveRef.current(targetId, fix),
      words: wordsRef.current,
    });
  }, [targetId, until]);

  // In a browser: only while this conversation is open.
  useEffect(() => {
    if (backgroundLocationSupported() || !targetId || until <= Date.now() || typeof navigator === "undefined" || !navigator.geolocation) return;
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
