"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";

import type { TypedJournalItem } from "@/api/journal";
import type { ShareableAttachmentType } from "@/api/media";
import { ComposeSheet } from "@/components/community/ComposeSheet";
import { useMyClubs } from "@/components/community/use-community";

/** What a Journal entry becomes in a post: an attachment, or a note's own words. */
export function shareOf(item: TypedJournalItem): { attachment?: { type: ShareableAttachmentType; id: string }; body?: string } | null {
  switch (item.kind) {
    case "execution":
      return { attachment: { type: "workout_execution", id: item.entry.id } };
    case "training_log":
      return { attachment: { type: "training_log_entry", id: item.entry.id } };
    case "pr":
      return { attachment: { type: "pr", id: item.entry.id } };
    case "note":
      return { body: item.entry.body };
    default:
      return null;
  }
}

/**
 * ADR-1000 (ANR checkbox «Μοιράσου»): every workout, log, PR and note in the
 * Journal can go to the Feed in one tap. It opens compose with the entry
 * attached (a note's text prefilled), aimed at «Φίλοι» unless the member
 * last chose otherwise; nothing posts before «Δημοσίευση».
 */
export function ShareToFeedButton({ item }: { item: TypedJournalItem }) {
  const t = useTranslations("JournalPromo");
  const [open, setOpen] = useState(false);
  const clubs = useMyClubs();
  const share = shareOf(item);
  if (!share || item.journal_visibility === "posted") return null;

  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        className="inline-flex min-h-8 items-center gap-1 rounded-full px-3 text-xs font-semibold"
        style={{ border: "1px solid var(--border)", color: "var(--text-soft)" }}
        data-testid="journal-share"
      >
        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
          <path d="M4 12v7a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-7M16 6l-4-4-4 4M12 2v13" />
        </svg>
        {t("share")}
      </button>
      {open ? (
        <ComposeSheet
          clubs={clubs.data ?? []}
          initialAttachment={share.attachment ?? null}
          initialBody={share.body}
          onClose={() => setOpen(false)}
        />
      ) : null}
    </>
  );
}
