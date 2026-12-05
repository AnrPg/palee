"use client";

import { useCallback, useState } from "react";

import type { MessageLocationRequest } from "@/api/conversations";
import { useComposeMedia } from "@/components/media/useComposeMedia";
import { canSend } from "@/lib/message-attachments";

/**
 * What a message carries besides its text while it is written (ADR-1090):
 * uploads that start as soon as they are picked (with progress), and one
 * location. `sendable` once something is there and no upload is unfinished.
 */
export function useMessageCompose() {
  const media = useComposeMedia({ surface: "message" });
  const [location, setLocation] = useState<MessageLocationRequest | null>(null);
  const { release } = media;

  /** After a send: the uploads now belong to the message, so they are kept. */
  const clear = useCallback(() => {
    release(false);
    setLocation(null);
  }, [release]);

  /** Leaving without sending: the uploads are given back. */
  const discard = useCallback(() => {
    release(true);
    setLocation(null);
  }, [release]);

  const count = media.count + (location ? 1 : 0);
  return {
    media,
    location,
    setLocation,
    clear,
    discard,
    count,
    /** Room for one more piece (a message holds at most `max_items`, a location included). */
    full: media.limits.max_items > 0 && count >= media.limits.max_items,
    available: media.limits.kinds.length > 0,
    sendable: (body: string) => canSend(body, media.count, Boolean(location), media.blocked),
    extras: { media_ids: media.mediaIds, location },
  };
}

export type MessageCompose = ReturnType<typeof useMessageCompose>;
