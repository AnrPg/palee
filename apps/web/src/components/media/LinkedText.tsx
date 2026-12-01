"use client";

import { Fragment, useState, type ReactNode } from "react";
import { useTranslations } from "next-intl";

import { Dialog } from "@/components/ui/Dialog";
import { splitLinkedText, youtubeEmbedUrl, youtubeThumbnailUrl, youtubeVideo, type YouTubeVideo } from "@/lib/youtube";

/**
 * Free text written by a coach or member (a WOD's sections, notes, cues),
 * with its links made live: a YouTube link becomes a thumbnail with a play
 * button that opens the video in a large centred player, any other web link
 * opens in a new tab. Text without links renders as the same plain string.
 *
 * It renders only inline content, so it can sit inside a <p> or <pre>.
 */
export function LinkedText({ text }: { text: string | null | undefined }) {
  if (!text) return null;
  const segments = splitLinkedText(text);
  if (segments.length === 1 && segments[0]?.kind === "text") return <>{text}</>;
  return (
    <>
      {segments.map((segment, index) => {
        if (segment.kind === "text") return <Fragment key={index}>{segment.text}</Fragment>;
        if (segment.kind === "video") return <VideoThumbnail key={index} url={segment.url} video={segment.video} />;
        return <ExternalLink key={index} href={segment.url}>{segment.url}</ExternalLink>;
      })}
    </>
  );
}

/**
 * A link inside rich text (a TipTap `link` mark): a YouTube link becomes the
 * thumbnail card, any other link opens in a new tab with the given content.
 */
export function RichTextLink({ href, children }: { href: string; children: ReactNode }) {
  const video = youtubeVideo(href);
  if (video) return <VideoThumbnail url={href} video={video} />;
  return <ExternalLink href={href}>{children}</ExternalLink>;
}

function ExternalLink({ href, children }: { href: string; children: ReactNode }) {
  return (
    <a
      href={href}
      target="_blank"
      rel="noopener noreferrer nofollow"
      className="break-all underline underline-offset-2"
      style={{ color: "var(--primary-strong)" }}
    >
      {children}
    </a>
  );
}

export function VideoThumbnail({ url, video }: { url: string; video: YouTubeVideo }) {
  const t = useTranslations("VideoLink");
  const [open, setOpen] = useState(false);
  return (
    <>
      <span className="my-2 block w-full max-w-[20rem]" data-video-link={video.id}>
        <button
          type="button"
          onClick={(event) => {
            // The text may sit inside a card that opens on a press.
            event.stopPropagation();
            setOpen(true);
          }}
          aria-label={t("play")}
          title={url}
          className="group relative block aspect-video w-full overflow-hidden rounded-2xl border focus-visible:outline-2 focus-visible:outline-offset-2"
          style={{ borderColor: "var(--border)", background: "var(--panel-muted)", outlineColor: "var(--focus-ring)" }}
        >
          {/* eslint-disable-next-line @next/next/no-img-element -- YouTube's own thumbnail host */}
          <img
            src={youtubeThumbnailUrl(video.id)}
            alt=""
            loading="lazy"
            decoding="async"
            referrerPolicy="no-referrer"
            className="absolute inset-0 h-full w-full object-cover transition-transform duration-200 group-hover:scale-[1.03]"
          />
          <span
            aria-hidden="true"
            className="absolute inset-0 grid place-items-center transition-colors"
            style={{ background: "color-mix(in srgb, var(--bg) 18%, transparent)" }}
          >
            <span
              className="grid h-14 w-14 place-items-center rounded-full transition-transform duration-200 group-hover:scale-110"
              style={{ background: "var(--primary)", color: "var(--primary-contrast)", boxShadow: "var(--shadow-lg)" }}
            >
              <svg viewBox="0 0 24 24" className="ms-1 h-7 w-7" fill="currentColor">
                <path d="M8 5.14v13.72a1 1 0 0 0 1.52.85l10.6-6.86a1 1 0 0 0 0-1.7L9.52 4.29A1 1 0 0 0 8 5.14Z" />
              </svg>
            </span>
          </span>
        </button>
      </span>
      {open ? <VideoPlayerDialog video={video} url={url} onClose={() => setOpen(false)} /> : null}
    </>
  );
}

/**
 * The player: a large centred stage over the darkened page. The size follows
 * the video's shape (Shorts are portrait) and never grows past the screen.
 * Escape, the close button and the backdrop close it; closing removes the
 * iframe, so playback stops.
 */
export function VideoPlayerDialog({ video, url, onClose }: { video: YouTubeVideo; url: string; onClose: () => void }) {
  const t = useTranslations("VideoLink");
  const maxWidth = video.portrait
    ? "min(28rem, calc((100dvh - 7rem) * 9 / 16), 100%)"
    : "min(80rem, calc((100dvh - 7rem) * 16 / 9), 100%)";
  return (
    <Dialog
      onClose={onClose}
      variant="center"
      size="full"
      bare
      backdrop="media"
      ariaLabel={t("title")}
      panelClassName="!overflow-visible !rounded-none !border-0"
      panelStyle={{ maxWidth, background: "transparent", boxShadow: "none", color: "var(--on-media)" }}
      testId="video-player-dialog"
    >
      <div className="flex items-center justify-end gap-2 pb-2">
        <a
          href={url}
          target="_blank"
          rel="noopener noreferrer nofollow"
          className="flex min-h-11 items-center rounded-full px-4 text-sm font-semibold"
          style={{ background: "var(--media-control-inverse)", color: "var(--on-media)" }}
        >
          {t("openOnYouTube")}
        </a>
        <button
          type="button"
          data-dialog-close=""
          onClick={onClose}
          aria-label={t("close")}
          className="grid h-11 w-11 shrink-0 place-items-center rounded-full"
          style={{ background: "var(--media-control-inverse)", color: "var(--on-media)" }}
        >
          <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round">
            <path d="M6 6l12 12M18 6 6 18" />
          </svg>
        </button>
      </div>
      <div
        className={`relative w-full overflow-hidden rounded-2xl ${video.portrait ? "aspect-[9/16]" : "aspect-video"}`}
        style={{ background: "var(--media)", boxShadow: "var(--shadow-lg)" }}
      >
        <iframe
          src={youtubeEmbedUrl(video)}
          title={t("title")}
          allow="autoplay; encrypted-media; picture-in-picture; fullscreen"
          allowFullScreen
          referrerPolicy="strict-origin-when-cross-origin"
          className="absolute inset-0 h-full w-full border-0"
        />
      </div>
    </Dialog>
  );
}
