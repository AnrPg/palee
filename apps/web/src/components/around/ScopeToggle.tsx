"use client";

import Link from "next/link";
import { useTranslations } from "next-intl";

import { FEED_TIERS, type FeedTier } from "@/api/community";
import { useFeedTier } from "@/components/journal-promo/feed-tier";

import { useHomeScope } from "./use-around";

/**
 * ADR-1050 (ANR pick A, 2026-12-05): the Feed's one bar, «Φίλοι · Box ·
 * Palee · Γύρω μου», from the closest people to the farthest. It replaced
 * «Οι δικοί μου | Γύρω μου» over a second «Φίλοι · Box · Palee» bar. The
 * tiers are on Αρχική ("/"), Γύρω μου is the deep-linkable /around; the
 * choice is remembered so Αρχική opens where the person left it.
 */
export function ScopeToggle({ current, hasClubs = false }: { current: "feed" | "around"; hasClubs?: boolean }) {
  const t = useTranslations("Around");
  const tTiers = useTranslations("JournalPromo");
  const { setScope } = useHomeScope();
  const [tier, chooseTier] = useFeedTier(hasClubs);

  const item = (key: FeedTier | "around", label: string) => {
    const on = key === "around" ? current === "around" : current === "feed" && tier === key;
    return (
      <Link
        key={key}
        href={key === "around" ? "/around" : "/"}
        replace
        aria-current={on ? "page" : undefined}
        onClick={() => {
          if (key === "around") {
            setScope("around");
          } else {
            chooseTier(key);
            setScope("clubs");
          }
        }}
        data-tier={key}
        className="flex min-h-10 flex-1 items-center justify-center whitespace-nowrap rounded-full px-2 text-sm font-bold"
        style={{ color: "var(--dim)" }}
      >
        {label}
      </Link>
    );
  };
  return (
    <nav
      data-tabs
      aria-label={t("scopeLabel")}
      className="flex gap-1 rounded-full p-1"
      style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
      data-testid="feed-switch"
    >
      {FEED_TIERS.map((value) => item(value, tTiers(`tiers.${value}`)))}
      {item("around", t("scopeAround"))}
    </nav>
  );
}
