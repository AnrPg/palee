"use client";

import { useTranslations } from "next-intl";

import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { fileBadge } from "@/components/media/PostAttachments";

import type { MessageCompose } from "./useMessageCompose";

/**
 * The pieces picked for the next message (ADR-1090), above the field: a
 * thumbnail per photo or video, a chip per file or location, each with its
 * progress and ✕. A failed upload offers «Ξανά».
 */
export function ComposeAttachments({ compose }: { compose: MessageCompose }) {
  const t = useTranslations("MessageExtras");
  const tMedia = useTranslations("Media");
  const { media, location } = compose;
  if (!media.items.length && !location && !media.refusal) return null;

  return (
    <div className="mb-2 flex flex-col gap-2" data-testid="compose-attachments">
      {media.refusal ? (
        <ErrorNotice>{t(`refusal_${media.refusal}`, { count: media.limits.max_items })}</ErrorNotice>
      ) : null}
      <ul className="flex gap-2 overflow-x-auto pb-1" aria-label={t("attached")}>
        {media.items.map((item) => {
          const name = item.file?.name ?? t("item");
          const phase = item.upload.phase;
          const visual = item.kind === "photo" || item.kind === "video" || item.kind === "gif";
          return (
            <li
              key={item.key}
              className="relative flex h-16 shrink-0 items-center gap-2 overflow-hidden rounded-xl"
              style={{
                width: visual ? "4rem" : "11rem",
                background: "var(--panel-raised)",
                border: `1px solid ${item.upload.error ? "var(--danger)" : "var(--border)"}`,
              }}
            >
              {visual ? (
                item.kind === "photo" ? (
                  // eslint-disable-next-line @next/next/no-img-element -- a local object URL, not an optimizable image
                  <img src={item.previewUrl} alt="" className="h-full w-full object-cover" />
                ) : (
                  <video src={item.previewUrl} muted playsInline className="h-full w-full object-cover" />
                )
              ) : (
                <>
                  <span className="ms-2 text-[10px] font-black" style={{ color: "var(--danger)" }} aria-hidden="true">
                    {fileBadge(name)}
                  </span>
                  <span className="min-w-0 truncate pe-6 text-xs" style={{ color: "var(--text)" }}>
                    {name}
                  </span>
                </>
              )}
              {phase !== "ready" && phase !== "failed" && phase !== "rejected" ? (
                <span
                  role="progressbar"
                  aria-label={t("uploading", { name })}
                  aria-valuemin={0}
                  aria-valuemax={100}
                  aria-valuenow={Math.round(item.upload.progress * 100)}
                  className="absolute bottom-0 start-0 h-1"
                  style={{ width: `${Math.max(8, item.upload.progress * 100)}%`, background: "var(--primary)" }}
                />
              ) : null}
              {phase === "failed" ? (
                <button
                  type="button"
                  onClick={() => media.retry(item.key)}
                  className="absolute bottom-0 start-0 end-0 text-[10px] font-semibold"
                  style={{ background: "var(--panel)", color: "var(--text)" }}
                >
                  {t("retryUpload")}
                </button>
              ) : null}
              <button
                type="button"
                onClick={() => media.remove(item.key)}
                aria-label={t("remove", { name })}
                className="absolute end-0.5 top-0.5 flex h-6 w-6 items-center justify-center rounded-full text-xs"
                style={{ background: "var(--panel)", color: "var(--text)", border: "1px solid var(--border)" }}
              >
                ✕
              </button>
              {item.upload.error ? <span className="sr-only">{tMedia(`error_${item.upload.error}`, { minutes: 10 })}</span> : null}
            </li>
          );
        })}
        {location ? (
          <li
            className="relative flex h-16 w-44 shrink-0 items-center gap-2 rounded-xl ps-2 pe-7"
            style={{ background: "var(--panel-raised)", border: "1px solid var(--border)" }}
            data-testid="compose-location"
          >
            <PinIcon />
            <span className="min-w-0 text-xs" style={{ color: "var(--text)" }}>
              <span className="block truncate font-semibold">
                {location.label ||
                  (location.mode === "live" ? t("liveLocation") : location.mode === "pinned" ? t("pinnedPoint") : t("myLocation"))}
              </span>
              {location.mode === "live" ? (
                <span className="block" style={{ color: "var(--dim)" }}>
                  {t(`live_${location.live_minutes ?? 15}`)}
                </span>
              ) : null}
            </span>
            <button
              type="button"
              onClick={() => compose.setLocation(null)}
              aria-label={t("remove", { name: t("location") })}
              className="absolute end-0.5 top-0.5 flex h-6 w-6 items-center justify-center rounded-full text-xs"
              style={{ background: "var(--panel)", color: "var(--text)", border: "1px solid var(--border)" }}
            >
              ✕
            </button>
          </li>
        ) : null}
      </ul>
      {media.items.some((item) => item.upload.error) ? (
        <ErrorNotice variant="field">
          {media.items
            .filter((item) => item.upload.error)
            .map((item) => `${item.file?.name ?? ""}: ${tMedia(`error_${item.upload.error}`, { minutes: 10 })}`)
            .join(" · ")}
        </ErrorNotice>
      ) : null}
    </div>
  );
}

export function PinIcon({ size = 20 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true" style={{ color: "var(--primary)" }}>
      <path d="M12 21s-7-6.2-7-11a7 7 0 1 1 14 0c0 4.8-7 11-7 11z" />
      <circle cx="12" cy="10" r="2.5" />
    </svg>
  );
}
