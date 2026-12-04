"use client";

import Link from "next/link";
import { Fragment } from "react";
import { useTranslations } from "next-intl";

import { LinkedText } from "@/components/media/LinkedText";
import { mentionLabel, mentionSegments, type MentionInfo } from "@/lib/mentions";

/**
 * ADR-1040: a text with its @mentions shown as today's names. A person,
 * box or coach links to their page; a tag its person removed («Αφαίρεση
 * tag») and group tags (`@all`, `@coaches` …) read as plain text. Web links
 * in the rest stay live (LinkedText). Inline only, so it fits in a <p>.
 */
export function MentionText({ text, mentions }: { text: string | null | undefined; mentions?: readonly MentionInfo[] | null }) {
  const t = useTranslations("Mentions");
  if (!text) return null;
  const segments = mentionSegments(text, mentions ?? []);
  return (
    <>
      {segments.map((segment, index) => {
        if (segment.type === "text") return <LinkedText key={index} text={segment.text} />;
        const label = mentionLabel(segment.text, segment.mention, t("unknown"));
        const href = segment.mention && !segment.mention.removed ? segment.mention.href : null;
        if (!href) return <Fragment key={index}>{label}</Fragment>;
        return (
          <Link
            key={index}
            href={href}
            onClick={(event) => event.stopPropagation()}
            className="font-semibold underline-offset-2 hover:underline"
            style={{ color: "var(--primary-strong)" }}
            data-testid="mention-link"
          >
            {label}
          </Link>
        );
      })}
    </>
  );
}
