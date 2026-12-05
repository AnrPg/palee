"use client";

import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { MEDIA_CAPABILITIES_KEY, fetchMediaCapabilities, type PostMedia } from "@/api/media";
import { InlineVideo } from "@/components/media/PostMediaView";
import { useSession } from "@/components/session-provider";
import { giphyByIdsUrl, normalizeGifSearch, parseGiphyList, type GifSearchConfig, type GiphyGif } from "@/lib/giphy";

/** The GIF library config this server hands out (null when it has none). */
export function useGifSearchConfig(): GifSearchConfig | null {
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const capabilities = useQuery({
    queryKey: MEDIA_CAPABILITIES_KEY,
    enabled: Boolean(token),
    queryFn: () => fetchMediaCapabilities(token!),
    staleTime: 10 * 60_000,
  });
  return normalizeGifSearch(capabilities.data?.gif_search);
}

// One request for every GIPHY GIF a feed page shows at once: ids asked for
// within a short window are fetched together (GIPHY takes up to 100 ids).
type Waiter = { resolve: (gif: GiphyGif | null) => void; reject: (error: unknown) => void };
const pending = new Map<string, Waiter[]>();
let timer: ReturnType<typeof setTimeout> | null = null;
let batchConfig: GifSearchConfig | null = null;

function flush() {
  timer = null;
  const config = batchConfig;
  const batch = new Map([...pending.entries()].slice(0, 100));
  for (const id of batch.keys()) pending.delete(id);
  if (pending.size) timer = setTimeout(flush, 0);
  if (!config) return;
  fetch(giphyByIdsUrl(config, [...batch.keys()]), { credentials: "omit", referrerPolicy: "no-referrer" })
    .then(async (response) => {
      if (!response.ok) throw new Error(["giphy", response.status].join(" "));
      const found = new Map(parseGiphyList(await response.json()).map((gif) => [gif.id, gif]));
      for (const [id, waiters] of batch) waiters.forEach((waiter) => waiter.resolve(found.get(id) ?? null));
    })
    .catch((error: unknown) => {
      for (const waiters of batch.values()) waiters.forEach((waiter) => waiter.reject(error));
    });
}

function loadGiphyGif(config: GifSearchConfig, id: string): Promise<GiphyGif | null> {
  batchConfig = config;
  return new Promise((resolve, reject) => {
    pending.set(id, [...(pending.get(id) ?? []), { resolve, reject }]);
    timer ??= setTimeout(flush, 20);
  });
}

/**
 * A GIF from GIPHY in a post (ADR-1070): resolved from GIPHY by its id in
 * the reader's browser and played like an uploaded GIF (muted, looping,
 * while in view), with GIPHY named on its badge.
 */
export function GiphyMedia({
  item,
  label,
  onOpen,
  tabbable = true,
}: {
  item: PostMedia;
  label: string;
  onOpen?: () => void;
  tabbable?: boolean;
}) {
  const t = useTranslations("Media");
  const config = useGifSearchConfig();
  const id = item.external_id ?? "";
  const gif = useQuery({
    queryKey: ["giphy", "gif", id],
    enabled: Boolean(config && id),
    queryFn: () => loadGiphyGif(config!, id),
    staleTime: 30 * 60_000,
    retry: 1,
  });

  if (!gif.data) {
    return (
      <div className="flex h-full w-full items-center justify-center p-4 text-center text-xs" style={{ color: "var(--on-media-soft)" }} data-testid="post-giphy">
        {gif.isPending && config ? null : t("gifUnavailable")}
      </div>
    );
  }

  const playable: PostMedia = {
    ...item,
    video_url: gif.data.mp4,
    feed_url: gif.data.still || null,
    width: gif.data.width || item.width,
    height: gif.data.height || item.height,
  };
  return (
    <div className="relative h-full w-full" data-testid="post-giphy">
      <InlineVideo item={playable} label={label} onOpen={onOpen} loopOnly tabbable={tabbable} badge={gif.data.username ? ["GIPHY", gif.data.username].join(" · ") : "GIPHY"} />
    </div>
  );
}
