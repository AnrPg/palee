"use client";

import { useEffect, useRef, useState } from "react";
import { useTranslations } from "next-intl";

import type { PostMedia } from "@/api/media";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { formatDuration, formatFileSize } from "@/lib/post-media";

/** Only one post audio plays at a time: starting one pauses the others. */
const PLAYING_EVENT = "palee:post-audio-playing";

/**
 * A post's audio clips and PDFs, listed below its carousel (ADR-1070, mockup
 * pick «κάτω από το carousel»): an audio row plays in place with a seek bar;
 * a file row opens the PDF in a new tab, under its own name.
 */
export function PostAttachments({ items, author }: { items: PostMedia[]; author: string }) {
  const t = useTranslations("Media");
  if (items.length === 0) return null;
  return (
    <ul className="flex flex-col gap-2" aria-label={t("attachmentsLabel")}>
      {items.map((item) => (
        <li key={item.id}>
          {item.kind === "audio" ? <AudioRow item={item} author={author} /> : <FileRow item={item} />}
        </li>
      ))}
    </ul>
  );
}

const rowStyle = { background: "var(--panel-raised)", border: "1px solid var(--border)" } as const;

function AudioRow({ item, author }: { item: PostMedia; author: string }) {
  const t = useTranslations("Media");
  const audio = useRef<HTMLAudioElement>(null);
  const [playing, setPlaying] = useState(false);
  const [position, setPosition] = useState(0);
  const [duration, setDuration] = useState(item.duration_ms ?? 0);
  const title = item.alt_text || t("audioBy", { name: author });

  useEffect(() => {
    const pauseOthers = (event: Event) => {
      if ((event as CustomEvent<string>).detail !== item.id) audio.current?.pause();
    };
    window.addEventListener(PLAYING_EVENT, pauseOthers);
    return () => window.removeEventListener(PLAYING_EVENT, pauseOthers);
  }, [item.id]);

  if (!item.audio_url) {
    return (
      <p className="flex min-h-14 items-center gap-3 rounded-2xl px-3 text-sm" style={{ ...rowStyle, color: "var(--text-soft)" }} data-testid="post-audio">
        <NoteIcon />
        {t("itemProcessing")}
      </p>
    );
  }

  function toggle() {
    const element = audio.current;
    if (!element) return;
    if (element.paused) {
      window.dispatchEvent(new CustomEvent(PLAYING_EVENT, { detail: item.id }));
      void element.play().catch(() => setPlaying(false));
    } else {
      element.pause();
    }
  }

  return (
    <div className="flex min-h-14 items-center gap-3 rounded-2xl px-3 py-2" style={rowStyle} data-testid="post-audio">
      <button
        type="button"
        onClick={toggle}
        aria-label={[playing ? t("pause") : t("play"), title].join(" · ")}
        className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full focus-visible:outline-2 focus-visible:outline-offset-2"
        style={{ background: "var(--primary)", color: "var(--primary-contrast)", outlineColor: "var(--primary)" }}
      >
        <svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true" className="rtl:-scale-x-100">
          {playing ? <path d="M7 5h3.5v14H7zM13.5 5H17v14h-3.5z" /> : <path d="M8 5.5v13a1 1 0 0 0 1.5.86l10.5-6.5a1 1 0 0 0 0-1.72L9.5 4.64A1 1 0 0 0 8 5.5Z" />}
        </svg>
      </button>
      <div className="flex min-w-0 grow flex-col gap-1">
        <span className="truncate text-sm font-semibold" style={{ color: "var(--text)" }}>{title}</span>
        <div className="flex items-center gap-2">
          <input
            type="range"
            min={0}
            max={Math.max(1, duration)}
            step={250}
            value={Math.min(position, duration)}
            onChange={(event) => {
              const value = Number(event.target.value);
              setPosition(value);
              if (audio.current) audio.current.currentTime = value / 1000;
            }}
            aria-label={t("seek")}
            aria-valuetext={[formatDuration(position), formatDuration(duration)].join(" / ")}
            className="h-6 min-w-0 grow"
            style={{ accentColor: "var(--primary)" }}
          />
          <span className="shrink-0 text-xs tabular-nums" style={{ color: "var(--dim)" }}>
            {playing || position > 0 ? formatDuration(position) : formatDuration(duration)}
          </span>
        </div>
      </div>
      <audio
        ref={audio}
        src={item.audio_url}
        preload="none"
        onPlay={() => setPlaying(true)}
        onPause={() => setPlaying(false)}
        onEnded={() => {
          setPlaying(false);
          setPosition(0);
        }}
        onTimeUpdate={(event) => setPosition(Math.round(event.currentTarget.currentTime * 1000))}
        onLoadedMetadata={(event) => {
          const seconds = event.currentTarget.duration;
          if (Number.isFinite(seconds)) setDuration(Math.round(seconds * 1000));
        }}
      />
    </div>
  );
}

/** The badge of a file row: its extension (PDF, DOCX, CSV …), at most four letters. */
export function fileBadge(name: string | null | undefined) {
  const extension = name?.includes(".") ? name.split(".").pop() ?? "" : "";
  return extension && extension.length <= 4 ? extension.toUpperCase() : "PDF";
}

/** One file to open (a PDF in a post, any safe file in a message: ADR-1070, ADR-1090). */
export function FileRow({ item }: { item: PostMedia }) {
  const t = useTranslations("Media");
  const locale = useUiLocale();
  const name = item.file_name || t("fileLabel");
  const size = item.byte_size ? formatFileSize(item.byte_size, locale) : null;
  const body = (
    <>
      <span
        aria-hidden="true"
        className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl text-[11px] font-black"
        style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--danger)" }}
      >
        {fileBadge(item.file_name)}
      </span>
      <span className="flex min-w-0 grow flex-col">
        <span className="truncate text-sm font-semibold" style={{ color: "var(--text)" }}>{name}</span>
        <span className="text-xs" style={{ color: "var(--dim)" }}>
          {item.file_url ? [t("fileOpen"), size].filter(Boolean).join(" · ") : t("itemProcessing")}
        </span>
      </span>
    </>
  );
  if (!item.file_url) {
    return (
      <p className="flex min-h-14 items-center gap-3 rounded-2xl px-3 py-2" style={rowStyle} data-testid="post-file">
        {body}
      </p>
    );
  }
  return (
    <a
      href={item.file_url}
      target="_blank"
      rel="noopener noreferrer"
      aria-label={t("fileOpenNamed", { name })}
      className="flex min-h-14 items-center gap-3 rounded-2xl px-3 py-2 focus-visible:outline-2 focus-visible:outline-offset-2"
      style={{ ...rowStyle, outlineColor: "var(--primary)" }}
      data-testid="post-file"
    >
      {body}
    </a>
  );
}

function NoteIcon() {
  return (
    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
      <path d="M9 18V5l11-2v13" />
      <circle cx="6" cy="18" r="3" />
      <circle cx="17" cy="16" r="3" />
    </svg>
  );
}
