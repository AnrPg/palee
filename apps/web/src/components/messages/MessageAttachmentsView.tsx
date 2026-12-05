"use client";

import dynamic from "next/dynamic";
import { useEffect, useState } from "react";
import { useTranslations } from "next-intl";

import type { MessageAttachment } from "@/api/conversations";
import { MediaViewer } from "@/components/media/MediaViewer";
import { PostMediaView } from "@/components/media/PostMediaView";
import { FileRow } from "@/components/media/PostAttachments";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { formatClock } from "@/lib/clock";
import { isLiveNow, liveUntil, mapLink, splitAttachments, type LocationAttachment } from "@/lib/message-attachments";

const LocationPreviewMap = dynamic(() => import("./LocationPreviewMap"), { ssr: false });

/**
 * What a message carries besides its text (ADR-1090): photos, videos and
 * GIFs as in a post (tap to open), files under them, and a location card
 * with its map, «Άνοιγμα σε χάρτες» and, while a live location moves,
 * until when; its author can stop it at any time.
 */
export function MessageAttachmentsView({
  attachments,
  status,
  author,
  mine,
  onStopLive,
}: {
  attachments: MessageAttachment[] | null | undefined;
  status?: string | null;
  author: string;
  mine: boolean;
  onStopLive?: () => void;
}) {
  const t = useTranslations("MessageExtras");
  const [viewing, setViewing] = useState<number | null>(null);
  const { visual, files, locations } = splitAttachments(attachments);
  if (!visual.length && !files.length && !locations.length) return null;

  return (
    <div className="flex w-full min-w-0 flex-col gap-2" data-testid="message-attachments">
      {status === "processing" ? (
        <p role="status" className="text-xs" style={{ color: "var(--dim)" }}>
          {t("processing")}
        </p>
      ) : status === "failed" ? (
        <p className="text-xs" style={{ color: "var(--danger)" }}>
          {t("failed")}
        </p>
      ) : null}
      {visual.length ? (
        <div className="w-64 max-w-full">
          <PostMediaView media={visual} author={author} onOpen={setViewing} />
        </div>
      ) : null}
      {files.length ? (
        <ul className="flex w-64 max-w-full flex-col gap-2" aria-label={t("files")}>
          {files.map((item) => (
            <li key={item.id}>
              <FileRow item={item} />
            </li>
          ))}
        </ul>
      ) : null}
      {locations.map((entry, index) => (
        <LocationCard key={`location-${index}`} entry={entry} mine={mine} onStop={onStopLive} />
      ))}
      {viewing !== null ? <MediaViewer media={visual} startIndex={viewing} author={author} onClose={() => setViewing(null)} /> : null}
    </div>
  );
}

/** Re-renders every 30 seconds while a live location runs, so it ends on time. */
function useNow(active: boolean) {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    if (!active) return;
    const timer = window.setInterval(() => setNow(Date.now()), 30_000);
    return () => window.clearInterval(timer);
  }, [active]);
  return now;
}

function LocationCard({ entry, mine, onStop }: { entry: LocationAttachment; mine: boolean; onStop?: () => void }) {
  const t = useTranslations("MessageExtras");
  const locale = useUiLocale();
  const until = liveUntil(entry);
  const now = useNow(until !== null);
  const live = isLiveNow(entry, now);
  const userAgent = typeof navigator === "undefined" ? "" : navigator.userAgent;
  const title =
    entry.label || (entry.mode === "live" ? t("liveLocation") : entry.mode === "pinned" ? t("pinnedPoint") : t("myLocation"));
  const time = (date: Date) => formatClock(date, locale);

  return (
    <div
      className="flex w-64 max-w-full flex-col overflow-hidden rounded-2xl"
      style={{ background: "var(--panel-raised)", border: "1px solid var(--border)" }}
      data-testid="message-location"
    >
      <div className="relative h-32 w-full" style={{ background: "var(--media)" }}>
        <LocationPreviewMap lat={entry.lat} lng={entry.lng} live={live} />
        {live ? (
          <span
            className="absolute start-2 top-2 rounded-full px-2 py-0.5 text-[11px] font-bold"
            style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
          >
            {t("liveBadge")}
          </span>
        ) : null}
      </div>
      <div className="flex flex-col gap-1 px-3 py-2">
        <span className="truncate text-sm font-semibold" style={{ color: "var(--text)" }}>
          {title}
        </span>
        {until ? (
          <span className="text-xs" style={{ color: "var(--dim)" }}>
            {live ? t("liveUntil", { time: time(until) }) : t("liveEnded")}
          </span>
        ) : entry.accuracy_m ? (
          <span className="text-xs" style={{ color: "var(--dim)" }}>
            {t("accuracy", { meters: entry.accuracy_m })}
          </span>
        ) : null}
        <div className="flex flex-wrap items-center gap-2 pt-1">
          <a
            href={mapLink(entry, userAgent)}
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex min-h-9 items-center rounded-full px-3 text-xs font-semibold"
            style={{ border: "1px solid var(--border-strong)", color: "var(--text)" }}
          >
            {t("openInMaps")}
          </a>
          {mine && live && onStop ? (
            <button
              type="button"
              onClick={onStop}
              className="inline-flex min-h-9 items-center rounded-full px-3 text-xs font-semibold"
              style={{ border: "1px solid var(--danger)", color: "var(--danger)" }}
              data-testid="stop-live-location"
            >
              {t("stopLive")}
            </button>
          ) : null}
        </div>
      </div>
    </div>
  );
}
