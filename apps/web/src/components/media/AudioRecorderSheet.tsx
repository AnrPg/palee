"use client";

import { useEffect, useId, useRef, useState } from "react";
import { useTranslations } from "next-intl";

import { Sheet, SheetButton } from "@/components/community/Sheet";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { formatDuration, recorderMimeType } from "@/lib/post-media";

type Phase = "idle" | "asking" | "recording" | "recorded";
type Failure = "denied" | "unavailable" | null;

/** Whether this browser can record audio at all (the button shows only then). */
export function canRecordAudio() {
  return typeof window !== "undefined" && typeof window.MediaRecorder !== "undefined" && Boolean(navigator.mediaDevices?.getUserMedia);
}

/**
 * «Ηχογράφηση» in compose (ADR-1070, pick «ηχογράφηση μέσα στην εφαρμογή»):
 * record with the microphone, stop by hand or at the server's length cap,
 * listen back, then add it to the post (it uploads like a picked audio file)
 * or record again. Chrome and Firefox record WebM/Opus, Safari MP4/AAC.
 */
export function AudioRecorderSheet({
  maxSeconds,
  onAdd,
  onClose,
}: {
  maxSeconds: number;
  onAdd: (blob: Blob, name: string) => void;
  onClose: () => void;
}) {
  const t = useTranslations("Media");
  const labelId = useId();
  const [phase, setPhase] = useState<Phase>("idle");
  const [failure, setFailure] = useState<Failure>(null);
  const [elapsed, setElapsed] = useState(0);
  const [recording, setRecording] = useState<{ blob: Blob; url: string } | null>(null);
  const recorder = useRef<MediaRecorder | null>(null);
  const stream = useRef<MediaStream | null>(null);
  const started = useRef(0);
  const timer = useRef<number | null>(null);

  const stopTracks = () => {
    stream.current?.getTracks().forEach((track) => track.stop());
    stream.current = null;
    if (timer.current !== null) window.clearInterval(timer.current);
    timer.current = null;
  };

  // Closing the sheet stops the microphone and frees the recording.
  useEffect(
    () => () => {
      if (recorder.current?.state === "recording") recorder.current.stop();
      stopTracks();
    },
    [],
  );
  useEffect(() => () => (recording ? URL.revokeObjectURL(recording.url) : undefined), [recording]);

  async function start() {
    setFailure(null);
    setPhase("asking");
    try {
      const media = await navigator.mediaDevices.getUserMedia({ audio: true });
      stream.current = media;
      const mimeType = recorderMimeType((type) => MediaRecorder.isTypeSupported(type));
      const next = new MediaRecorder(media, mimeType ? { mimeType } : undefined);
      const chunks: Blob[] = [];
      next.ondataavailable = (event) => {
        if (event.data.size > 0) chunks.push(event.data);
      };
      next.onstop = () => {
        stopTracks();
        const blob = new Blob(chunks, { type: next.mimeType || mimeType || "audio/webm" });
        setRecording({ blob, url: URL.createObjectURL(blob) });
        setPhase("recorded");
      };
      recorder.current = next;
      started.current = Date.now();
      setElapsed(0);
      next.start(1_000);
      setPhase("recording");
      timer.current = window.setInterval(() => {
        const ms = Date.now() - started.current;
        setElapsed(ms);
        // The server takes at most `maxSeconds`: stop there.
        if (ms >= maxSeconds * 1000) stop();
      }, 250);
    } catch (caught) {
      stopTracks();
      setPhase("idle");
      const name = caught instanceof DOMException ? caught.name : "";
      setFailure(name === "NotAllowedError" || name === "SecurityError" ? "denied" : "unavailable");
    }
  }

  function stop() {
    if (recorder.current?.state === "recording") recorder.current.stop();
    if (timer.current !== null) window.clearInterval(timer.current);
    timer.current = null;
  }

  function again() {
    setRecording(null);
    setElapsed(0);
    void start();
  }

  function add() {
    if (!recording) return;
    const extension = recording.blob.type.includes("mp4") ? "m4a" : recording.blob.type.includes("ogg") ? "ogg" : "webm";
    onAdd(recording.blob, [t("recordingName"), extension].join("."));
    onClose();
  }

  const footer =
    phase === "recorded" ? (
      <>
        <SheetButton onClick={again}>{t("recordAgain")}</SheetButton>
        <SheetButton primary onClick={add}>
          {t("recordAdd")}
        </SheetButton>
      </>
    ) : (
      <SheetButton onClick={onClose}>{t("cancel")}</SheetButton>
    );

  return (
    <Sheet labelId={labelId} title={t("recordTitle")} onClose={onClose} footer={footer}>
      <div className="flex flex-col items-center gap-4 py-2 text-center">
        <p className="text-3xl font-black tabular-nums" style={{ color: "var(--text)" }} aria-live="off" data-testid="record-elapsed">
          {formatDuration(elapsed)}
          <span className="ms-2 text-sm font-semibold" style={{ color: "var(--dim)" }}>
            / {formatDuration(maxSeconds * 1000)}
          </span>
        </p>
        {phase === "recording" ? (
          <button
            type="button"
            onClick={stop}
            className="flex min-h-14 items-center gap-2 rounded-full px-6 text-base font-bold focus-visible:outline-2 focus-visible:outline-offset-2"
            style={{ background: "var(--danger)", color: "var(--primary-contrast)", outlineColor: "var(--primary)" }}
          >
            <span aria-hidden="true" className="h-3 w-3 rounded-sm" style={{ background: "currentColor" }} />
            {t("recordStop")}
          </button>
        ) : phase === "recorded" && recording ? (
          <audio src={recording.url} controls className="w-full" data-testid="record-preview" />
        ) : (
          <button
            type="button"
            onClick={() => void start()}
            disabled={phase === "asking"}
            className="flex min-h-14 items-center gap-2 rounded-full px-6 text-base font-bold disabled:opacity-60 focus-visible:outline-2 focus-visible:outline-offset-2"
            style={{ background: "var(--primary)", color: "var(--primary-contrast)", outlineColor: "var(--primary)" }}
          >
            <MicIcon />
            {t("recordStart")}
          </button>
        )}
        <p className="text-xs" style={{ color: "var(--dim)" }} role="status">
          {phase === "recording" ? t("recordingNow") : t("recordHint", { minutes: Math.round(maxSeconds / 60) })}
        </p>
        {failure ? <ErrorNotice variant="field">{t(failure === "denied" ? "recordDenied" : "recordUnavailable")}</ErrorNotice> : null}
      </div>
    </Sheet>
  );
}

export function MicIcon() {
  return (
    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
      <rect x="9" y="3" width="6" height="11" rx="3" />
      <path d="M5 11a7 7 0 0 0 14 0M12 18v3" />
    </svg>
  );
}
