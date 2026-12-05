"use client";

import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";

import { isAtBottom, isNearTop, keptScrollTop } from "@/lib/message-search";

/**
 * Scrolling a conversation (ADR-1090, mockup pick A): older messages load
 * by themselves before the reader reaches the top and the view does not
 * jump; the day of the topmost message floats while scrolling; away from
 * the end, «↓» goes back to the newest. The list's messages carry
 * `data-message-id` and `data-day`.
 */
export function useChatScroll({
  itemsKey,
  newestKey,
  hasOlder,
  loadOlder,
  hasNewer = false,
  loadNewer,
}: {
  /** Changes whenever the shown messages change (count and ends). */
  itemsKey: string;
  /** The newest message's key: a new one scrolls down when the reader is at the end. */
  newestKey: string | null;
  hasOlder: boolean;
  loadOlder: () => Promise<unknown>;
  hasNewer?: boolean;
  loadNewer?: () => Promise<unknown>;
}) {
  const container = useRef<HTMLDivElement | null>(null);
  const restore = useRef<{ top: number; height: number } | null>(null);
  const loading = useRef(false);
  const stuck = useRef(true);
  const dayTimer = useRef(0);
  const [atBottom, setAtBottom] = useState(true);
  const [unseen, setUnseen] = useState(0);
  const [day, setDay] = useState<string | null>(null);
  const [flash, setFlash] = useState<string | null>(null);

  const scrollToBottom = useCallback((smooth = false) => {
    const element = container.current;
    if (!element) return;
    stuck.current = true;
    setUnseen(0);
    element.scrollTo?.({ top: element.scrollHeight, behavior: smooth ? "smooth" : "auto" });
    if (!element.scrollTo) element.scrollTop = element.scrollHeight;
  }, []);

  /** Puts a message in the middle of the view and marks it for a moment; false when it is not shown. */
  const scrollToMessage = useCallback((messageId: string) => {
    const element = container.current?.querySelector<HTMLElement>(`[data-message-id="${CSS.escape(messageId)}"]`);
    if (!element) return false;
    stuck.current = false;
    element.scrollIntoView?.({ block: "center" });
    setFlash(messageId);
    window.setTimeout(() => setFlash((current) => (current === messageId ? null : current)), 1600);
    return true;
  }, []);

  const run = useCallback(async (load: () => Promise<unknown>, keep: boolean) => {
    const element = container.current;
    if (loading.current || !element) return;
    loading.current = true;
    if (keep) restore.current = { top: element.scrollTop, height: element.scrollHeight };
    try {
      await load();
    } finally {
      loading.current = false;
    }
  }, []);

  const onScroll = useCallback(() => {
    const element = container.current;
    if (!element) return;
    const bottom = isAtBottom(element.scrollTop, element.clientHeight, element.scrollHeight);
    stuck.current = bottom;
    setAtBottom(bottom);
    if (bottom) setUnseen(0);
    if (hasOlder && isNearTop(element.scrollTop)) void run(loadOlder, true);
    if (hasNewer && loadNewer && bottom) void run(loadNewer, false);

    // The day of the topmost message shown, while scrolling.
    const top = element.getBoundingClientRect().top;
    const rows = element.querySelectorAll<HTMLElement>("[data-day]");
    for (const row of Array.from(rows)) {
      if (row.getBoundingClientRect().bottom > top + 4) {
        setDay(row.dataset.day ?? null);
        break;
      }
    }
    window.clearTimeout(dayTimer.current);
    dayTimer.current = window.setTimeout(() => setDay(null), 1500);
  }, [hasNewer, hasOlder, loadNewer, loadOlder, run]);

  // Older messages went in above: keep the reader where they were.
  useLayoutEffect(() => {
    const element = container.current;
    const kept = restore.current;
    if (!element || !kept) return;
    restore.current = null;
    element.scrollTop = keptScrollTop(kept.top, kept.height, element.scrollHeight);
  }, [itemsKey]);

  // A new message: follow it when at the end, else count it for «↓».
  const lastNewest = useRef<string | null>(null);
  useEffect(() => {
    if (!newestKey || newestKey === lastNewest.current) return;
    const first = lastNewest.current === null;
    lastNewest.current = newestKey;
    if (first || stuck.current) {
      requestAnimationFrame(() => scrollToBottom(!first));
    } else {
      queueMicrotask(() => setUnseen((count) => count + 1));
    }
  }, [newestKey, scrollToBottom]);

  // A short list never scrolls: let it fill the view with older ones.
  useEffect(() => {
    const element = container.current;
    if (element && hasOlder && element.scrollHeight <= element.clientHeight + 8) void run(loadOlder, true);
  }, [hasOlder, itemsKey, loadOlder, run]);

  useEffect(() => () => window.clearTimeout(dayTimer.current), []);

  return { container, onScroll, atBottom, unseen, day, flash, scrollToBottom, scrollToMessage };
}
