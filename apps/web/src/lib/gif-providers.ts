/**
 * Every GIF provider adapter, by provider (ADR-1075). A new provider is one
 * adapter here, one `PostMediaRef` entry and one key on the server.
 */

import type { GifProvider, GifProviderAdapter } from "@/lib/gif-library";
import { giphy } from "@/lib/giphy";
import { klipy } from "@/lib/klipy";

export const GIF_ADAPTERS: Record<GifProvider, GifProviderAdapter> = { giphy, klipy };

export const gifAdapter = (provider: GifProvider) => GIF_ADAPTERS[provider];

/** CSP origins of every provider: their APIs (connect) and their media (img, media). */
export const GIF_API_ORIGINS = Object.values(GIF_ADAPTERS).map((adapter) => adapter.apiOrigin);
export const GIF_MEDIA_ORIGINS = Object.values(GIF_ADAPTERS).map((adapter) => adapter.mediaOrigin);
