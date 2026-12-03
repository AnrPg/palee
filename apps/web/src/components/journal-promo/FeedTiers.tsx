"use client";

import { useState, useSyncExternalStore } from "react";
import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { FEED_TIERS, type CommunityClub, type FeedTier } from "@/api/community";
import { fetchWeeklyTheme, WEEKLY_THEME_KEY } from "@/api/journal-nudges";
import { ComposeSheet } from "@/components/community/ComposeSheet";
import { FeedList } from "@/components/community/FeedList";
import { FEED_POSTS_SHAPE, PostFilters, narrowsPosts, postsFeedFilter } from "@/components/community/PostFilters";
import { useListFilter } from "@/components/filters/use-remembered-filter";
import { readStorage, writeStorage } from "@/lib/onboarding";
import { PersonAvatar } from "@/components/social/PersonAvatar";
import { useSession } from "@/components/session-provider";

const TIER_KEY = "palee:feed-tier";

function rememberedTier(): FeedTier | null {
  const value = readStorage("local", TIER_KEY);
  return (FEED_TIERS as readonly string[]).includes(value ?? "") ? (value as FeedTier) : null;
}

/**
 * ADR-1000 (ANR pick «global» A): the Feed's posts in three tiers. «Φίλοι»
 * (people you follow), «Box» (your clubs, with their filters) and «Palee»
 * (everyone's public posts under the week's theme and athlete). The last
 * choice is remembered; the first visit opens on «Box» when the member has
 * a club, else on «Palee», so nobody starts on an empty list.
 */
const noSubscription = () => () => {};
/** On the server nothing is remembered yet, so the tabs wait for the browser. */
const serverTier = (): FeedTier | null | undefined => undefined;

export function FeedTiers({ clubs }: { clubs: CommunityClub[] }) {
  const t = useTranslations("JournalPromo");
  const tCommunity = useTranslations("Community");
  const stored = useSyncExternalStore(noSubscription, rememberedTier, serverTier);
  const [chosen, setChosen] = useState<FeedTier | null>(null);
  const { filter, setFilter } = useListFilter("feed", FEED_POSTS_SHAPE, "posts");

  if (stored === undefined) return null;
  const tier: FeedTier = chosen ?? stored ?? (clubs.length > 0 ? "box" : "palee");

  const choose = (next: FeedTier) => {
    setChosen(next);
    writeStorage("local", TIER_KEY, next);
  };

  return (
    <section aria-label={t("tiers.label")} className="flex flex-col gap-3" data-testid="feed-tiers">
      <div
        role="tablist"
        aria-label={t("tiers.label")}
        data-tabs
        className="flex gap-1 rounded-full p-1"
        style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
      >
        {FEED_TIERS.map((value) => (
          <button
            key={value}
            type="button"
            role="tab"
            aria-selected={tier === value}
            onClick={() => choose(value)}
            className="min-h-10 flex-1 rounded-full px-3 text-sm font-bold"
            data-tier={value}
          >
            {t(`tiers.${value}`)}
          </button>
        ))}
      </div>

      {tier === "box" ? (
        <>
          {filter ? <PostFilters shape={FEED_POSTS_SHAPE} filter={filter} onChange={setFilter} clubs={clubs} /> : null}
          <FeedList
            filter={filter && narrowsPosts(filter) ? postsFeedFilter(filter, clubs) : { tier: "box" }}
            empty={filter && narrowsPosts(filter) ? tCommunity("postsNoMatch") : t("tiers.emptyBox")}
          />
        </>
      ) : tier === "friends" ? (
        <FeedList filter={{ tier: "friends" }} empty={t("tiers.emptyFriends")} />
      ) : (
        <>
          <WeeklyThemeCard clubs={clubs} />
          <FeedList filter={{ tier: "palee" }} empty={t("tiers.emptyPalee")} />
        </>
      )}
    </section>
  );
}

/** «Θέμα της εβδομάδας» and the athlete of the week, from the Palee team. */
function WeeklyThemeCard({ clubs }: { clubs: CommunityClub[] }) {
  const t = useTranslations("JournalPromo");
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const [writing, setWriting] = useState(false);
  const theme = useQuery({
    queryKey: WEEKLY_THEME_KEY,
    enabled: Boolean(token),
    queryFn: () => fetchWeeklyTheme(token!),
    staleTime: 60 * 60_000,
  });
  const data = theme.data;
  if (!data) return null;

  return (
    <article className="rounded-3xl p-4" style={{ background: "var(--panel)", border: "1px solid var(--border)" }} data-testid="weekly-theme">
      <p className="text-xs font-bold uppercase tracking-[0.16em]" style={{ color: "var(--primary)" }}>{t("theme.kicker")}</p>
      <h3 className="mt-1 text-base font-semibold" style={{ color: "var(--text)" }}>{data.title}</h3>
      <p className="mt-1 text-sm leading-6" style={{ color: "var(--text-soft)" }}>{data.prompt}</p>
      <button
        type="button"
        onClick={() => setWriting(true)}
        className="mt-3 min-h-10 rounded-2xl px-4 text-sm font-semibold"
        style={{ background: "var(--primary)", color: "var(--primary-contrast, var(--bg))" }}
      >
        {t("theme.cta")}
      </button>
      {data.athlete ? (
        <div className="mt-4 flex items-start gap-3 border-t pt-3" style={{ borderColor: "var(--border)" }} data-testid="athlete-of-week">
          <PersonAvatar url={data.athlete.avatar_url ?? null} personId={data.athlete.user_id} name={data.athlete.nickname} size={40} />
          <div className="min-w-0">
            <p className="text-xs font-semibold" style={{ color: "var(--dim)" }}>{t("theme.athlete")}</p>
            <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>{data.athlete.nickname}</p>
            {data.athlete.story ? <p className="mt-0.5 text-sm" style={{ color: "var(--text-soft)" }}>{data.athlete.story}</p> : null}
          </div>
        </div>
      ) : null}
      {writing ? (
        <ComposeSheet clubs={clubs} initialBody={`${data.title}: `} onClose={() => setWriting(false)} />
      ) : null}
    </article>
  );
}
