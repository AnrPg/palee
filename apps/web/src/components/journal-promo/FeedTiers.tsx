"use client";

import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import type { CommunityClub } from "@/api/community";
import { fetchWeeklyTheme, WEEKLY_THEME_KEY } from "@/api/journal-nudges";
import { ComposeSheet } from "@/components/community/ComposeSheet";
import { FeedList } from "@/components/community/FeedList";
import { FEED_POSTS_SHAPE, PostFilters, narrowsPosts, postsFeedFilter } from "@/components/community/PostFilters";
import { useListFilter } from "@/components/filters/use-remembered-filter";
import { useFeedTier } from "@/components/journal-promo/feed-tier";
import { PersonAvatar } from "@/components/social/PersonAvatar";
import { useSession } from "@/components/session-provider";

/**
 * ADR-1000 / ADR-1050: the Feed's posts in three tiers. «Φίλοι» (people you
 * follow), «Box» (your clubs, with their filters) and «Palee» (everyone's
 * public posts under the week's theme and athlete). The tier is picked in
 * the Feed's one bar at the top (`ScopeToggle`), shared through `useFeedTier`.
 */
export function FeedTiers({ clubs }: { clubs: CommunityClub[] }) {
  const t = useTranslations("JournalPromo");
  const tCommunity = useTranslations("Community");
  const [tier] = useFeedTier(clubs.length > 0);
  const { filter, setFilter } = useListFilter("feed", FEED_POSTS_SHAPE, "posts");

  if (tier === undefined) return null;

  return (
    <section aria-label={t("tiers.label")} className="flex flex-col gap-3" data-testid="feed-tiers">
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
