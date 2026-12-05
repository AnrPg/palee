"use client";

import { useRef, useState } from "react";
import { useTranslations } from "next-intl";

import { Dialog } from "@/components/ui/Dialog";
import { acceptedTypes, type MediaLimits } from "@/lib/post-media";

import { PinIcon } from "./ComposeAttachments";
import { LocationSheet } from "./LocationSheet";
import type { MessageCompose } from "./useMessageCompose";

const MB = 1024 * 1024;
/** Some systems name these types differently (a CSV as Excel on Windows): the extensions keep them pickable. */
const FILE_EXTENSIONS = ".pdf,.docx,.xlsx,.pptx,.odt,.ods,.odp,.txt,.csv";

/** The picker's `accept` for one group of kinds. */
function accept(limits: MediaLimits, kinds: string[]) {
  return acceptedTypes({ ...limits, kinds: limits.kinds.filter((entry) => kinds.includes(entry.kind)) }).join(",");
}

/**
 * The «+» left of the field (ADR-1090, mockup pick A): one sheet with three
 * big buttons, «Φωτογραφίες & βίντεο», «Αρχείο» and «Τοποθεσία». Files
 * upload as soon as they are picked.
 */
export function AttachButton({ compose, disabled = false }: { compose: MessageCompose; disabled?: boolean }) {
  const t = useTranslations("MessageExtras");
  const [open, setOpen] = useState<"menu" | "location" | null>(null);
  const photos = useRef<HTMLInputElement>(null);
  const files = useRef<HTMLInputElement>(null);
  const { limits } = compose.media;
  const visualAccept = accept(limits, ["photo", "video", "gif"]);
  const fileLimit = limits.kinds.find((entry) => entry.kind === "file");
  const pick = (input: HTMLInputElement | null) => {
    setOpen(null);
    input?.click();
  };

  return (
    <>
      <button
        type="button"
        onClick={() => setOpen("menu")}
        disabled={disabled || compose.full}
        aria-label={t("attach")}
        aria-haspopup="dialog"
        className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full text-2xl font-light disabled:opacity-40"
        style={{ background: "var(--panel-raised)", color: "var(--text)", border: "1px solid var(--border-strong)" }}
        data-testid="message-attach"
      >
        +
      </button>
      <input
        ref={photos}
        type="file"
        multiple
        accept={visualAccept}
        className="hidden"
        data-testid="message-attach-photos-input"
        onChange={(event) => {
          compose.media.add(Array.from(event.target.files ?? []));
          event.target.value = "";
        }}
      />
      <input
        ref={files}
        type="file"
        multiple
        accept={fileLimit ? `${accept(limits, ["file"])},${FILE_EXTENSIONS}` : undefined}
        className="hidden"
        data-testid="message-attach-files-input"
        onChange={(event) => {
          compose.media.add(Array.from(event.target.files ?? []));
          event.target.value = "";
        }}
      />
      {open === "menu" ? (
        <Dialog onClose={() => setOpen(null)} title={t("attachTitle")} size="sm" variant="sheet" testId="message-attach-sheet">
          <div className="flex flex-col gap-2">
            {visualAccept ? (
              <SheetChoice icon={<PhotoIcon />} label={t("photosVideos")} hint={t("photosVideosHint")} onClick={() => pick(photos.current)} />
            ) : null}
            {fileLimit ? (
              <SheetChoice
                icon={<FileIcon />}
                label={t("file")}
                hint={t("fileHint", { size: Math.round(fileLimit.max_bytes / MB) })}
                onClick={() => pick(files.current)}
              />
            ) : null}
            <SheetChoice
              icon={<PinIcon size={24} />}
              label={t("location")}
              hint={t("locationHint")}
              onClick={() => setOpen("location")}
              disabled={Boolean(compose.location)}
            />
          </div>
        </Dialog>
      ) : null}
      {open === "location" ? (
        <LocationSheet
          onClose={() => setOpen(null)}
          onPick={(location) => {
            compose.setLocation(location);
            setOpen(null);
          }}
        />
      ) : null}
    </>
  );
}

function SheetChoice({
  icon,
  label,
  hint,
  onClick,
  disabled = false,
}: {
  icon: React.ReactNode;
  label: string;
  hint: string;
  onClick: () => void;
  disabled?: boolean;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={disabled}
      className="flex min-h-16 items-center gap-3 rounded-2xl px-4 py-3 text-start disabled:opacity-40"
      style={{ background: "var(--panel-raised)", border: "1px solid var(--border)" }}
    >
      <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full" style={{ background: "var(--panel)" }}>
        {icon}
      </span>
      <span className="flex min-w-0 flex-col">
        <span className="text-base font-semibold" style={{ color: "var(--text)" }}>
          {label}
        </span>
        <span className="text-xs" style={{ color: "var(--dim)" }}>
          {hint}
        </span>
      </span>
    </button>
  );
}

function PhotoIcon() {
  return (
    <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true" style={{ color: "var(--primary)" }}>
      <rect x="3" y="5" width="18" height="14" rx="2" />
      <circle cx="9" cy="10" r="1.5" />
      <path d="m21 16-5-5-8 8" />
    </svg>
  );
}

function FileIcon() {
  return (
    <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true" style={{ color: "var(--primary)" }}>
      <path d="M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9z" />
      <path d="M14 3v6h6" />
    </svg>
  );
}
