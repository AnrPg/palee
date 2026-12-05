"use client";

import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { MEDIA_CAPABILITIES_KEY, fetchMediaCapabilities, type PostMedia } from "@/api/media";
import { InlineVideo } from "@/components/media/PostMediaView";
import { useSession } from "@/components/session-provider";
import { isGifProvider, libraryFor, normalizeGifLibraries, type GifLibraryConfig, type LibraryGif } from "@/lib/gif-library";
import { gifAdapter } from "@/lib/gif-providers";

/** The GIF libraries this server hands out, in its order (empty when none). */
export function useGifLibraries(): GifLibraryConfig[] {
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const capabilities = useQuery({
    queryKey: MEDIA_CAPABILITIES_KEY,
    enabled: Boolean(token),
    queryFn: () => fetchMediaCapabilities(token!),
    staleTime: 10 * 60_000,
  });
  return normalizeGifLibraries(capabilities.data);
}

// One request per provider for every GIF a feed page shows at once: ids
// asked for within a short window are fetched together, up to the
// provider's limit per request.
type Waiter = { resolve: (gif: LibraryGif | null) => void; reject: (error: unknown) => void };
type Batch = { config: GifLibraryConfig; pending: Map<string, Waiter[]>; timer: ReturnType<typeof setTimeout> | null };
const batches = new Map<string, Batch>();

function flush(batch: Batch) {
  batch.timer = null;
  const adapter = gifAdapter(batch.config.provider);
  const asked = new Map([...batch.pending.entries()].slice(0, adapter.maxIds));
  for (const id of asked.keys()) batch.pending.delete(id);
  if (batch.pending.size) batch.timer = setTimeout(() => flush(batch), 0);
  fetch(adapter.byIdsUrl(batch.config, [...asked.keys()]), { credentials: "omit", referrerPolicy: "no-referrer" })
    .then(async (response) => {
      if (!response.ok) throw new Error([batch.config.provider, response.status].join(" "));
      const found = adapter.parseList(await response.json());
      for (const [id, waiters] of asked) {
        const gif = found.find((candidate) => adapter.answers(id, candidate)) ?? null;
        waiters.forEach((waiter) => waiter.resolve(gif));
      }
    })
    .catch((error: unknown) => {
      for (const waiters of asked.values()) waiters.forEach((waiter) => waiter.reject(error));
    });
}

function loadLibraryGif(config: GifLibraryConfig, id: string): Promise<LibraryGif | null> {
  const key = [config.provider, config.api_key].join(" ");
  const batch = batches.get(key) ?? { config, pending: new Map(), timer: null };
  batches.set(key, batch);
  return new Promise((resolve, reject) => {
    batch.pending.set(id, [...(batch.pending.get(id) ?? []), { resolve, reject }]);
    batch.timer ??= setTimeout(() => flush(batch), 20);
  });
}

/**
 * A GIF from a library in a post (ADR-1070, ADR-1075): resolved from its
 * provider by id in the reader's browser and played like an uploaded GIF
 * (muted, looping, while in view), with the provider named on its badge.
 */
export function LibraryGifMedia({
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
  const provider = isGifProvider(item.source) ? item.source : null;
  const config = libraryFor(useGifLibraries(), provider);
  const id = item.external_id ?? "";
  const gif = useQuery({
    queryKey: ["gif-library", provider, "gif", id],
    enabled: Boolean(config && id),
    queryFn: () => loadLibraryGif(config!, id),
    staleTime: 30 * 60_000,
    retry: 1,
  });

  if (!gif.data || !provider) {
    return (
      <div className="flex h-full w-full items-center justify-center p-4 text-center text-xs" style={{ color: "var(--on-media-soft)" }} data-testid="post-library-gif">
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
  const name = gifAdapter(provider).name;
  return (
    <div className="relative h-full w-full" data-testid="post-library-gif">
      <InlineVideo item={playable} label={label} onOpen={onOpen} loopOnly tabbable={tabbable} badge={gif.data.author ? [name, gif.data.author].join(" · ") : name} />
    </div>
  );
}
