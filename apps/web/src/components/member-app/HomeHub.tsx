"use client";

import { useEffect } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";

import { ScopeToggle } from "@/components/around/ScopeToggle";
import { useHomeScope } from "@/components/around/use-around";

import { ClubBar } from "@/components/community/ClubBar";
import { gymClubFor } from "@/components/community/community";
import { ComposeButton } from "@/components/community/ComposeSheet";
import { FeedTiers } from "@/components/journal-promo/FeedTiers";
import { JournalPromptCard } from "@/components/journal-promo/JournalPromptCard";
import { useClubRealtime, useMyClubs } from "@/components/community/use-community";
import { WodCard } from "@/components/community/WodCard";
import { SupportInbox } from "@/components/buddy/SupportRequestCard";
import { MyEventsCard } from "@/components/events/MyEventsCard";
import { ChallengesCard } from "@/components/member-app/home/ChallengesCard";
import { GreetingCard } from "@/components/member-app/home/GreetingCard";
import { HomeColumns, useHomeLayout } from "@/components/member-app/home/HomeColumns";
import { LeaderboardCard } from "@/components/member-app/home/LeaderboardCard";
import { FeedPage } from "@/components/member-app/HubParts";
import { WellnessStrip } from "@/components/member-app/wellness/WellnessStrip";
import { useLanding } from "@/components/member-app/progress/use-landing";
import { useSession } from "@/components/session-provider";
import { HomeFollowSuggestions } from "@/components/social/FollowSuggestions";
import { ReviewAskCard } from "@/components/reviews/ReviewAskCard";
import { MyTrialsCard } from "@/components/trials/MyTrialsCard";
import { useSelectedMembershipRole } from "@/lib/membership-role";

/**
 * Αρχική (brief §6.1, §7.1): what is happening at my gym. Fixed order:
 * greeting, the gym's WOD of the day, «Τα events μου» (ADR-153), challenges,
 * leaderboard (trials at other boxes and their follow-up after the greeting,
 * board 6), «Ίσως γνωρίζεις» (ADR-561), then the feed of the member's clubs (ADR-138) under the club
 * bar, with ⊕ to post and ♡ for notifications and follow requests. The WOD slot is the selected gym club's #wod-σήμερα
 * card with its leaderboard (ADR-138 D6). ADR-1000: the day's Journal/Feed card
 * sits under the scope switch, and the posts come in «Φίλοι · Box · Palee». «Οι δικοί μου | Γύρω μου» switches
 * to /around (ADR-154) and is remembered.
 *
 * A card with nothing in it is not shown at all (ANR 2026-10-24, vision §4
 * principle 2): no WOD, no events, no challenges or no posts means no card,
 * and the gym's cards need a gym. The order of the cards that are shown never
 * changes.
 *
 * On wider screens (ANR 2026-11-09, `home/HomeColumns`) «Ίσως γνωρίζεις»
 * moves to a right column from 1024px, and from 1280px the reminders and the
 * quote move to a left one; side columns stay in view while the feed scrolls.
 */
export function HomeHub() {
  const t = useTranslations("MemberApp");
  const { currentUser } = useSession();
  const { membership } = useSelectedMembershipRole();
  const landing = useLanding();
  const gamification = landing.data?.gamification;
  const clubs = useMyClubs();
  useClubRealtime(clubs.data);
  const gymClub = gymClubFor(clubs.data ?? [], membership?.organization.id);
  const router = useRouter();
  const scope = useHomeScope();
  const layout = useHomeLayout();
  // «Remember the last choice» (vision §7.1): Αρχική opens in Γύρω μου when that was it.
  const openAround = scope.settled && scope.scope === "around";
  useEffect(() => {
    if (openAround) router.replace("/around");
  }, [openAround, router]);

  return (
    <FeedPage
      title={t("homeTitle")}
      action={<ComposeButton clubs={clubs.data ?? []} />}
      wide={layout !== "one"}
    >
      <HomeColumns
        layout={layout}
        cards={[
          // Always there, so «+ Βρες» is reachable before the first club (vision §6.1).
          { key: "clubs", column: "feed", node: <ClubBar clubs={clubs.data ?? []} /> },
          { key: "scope", column: "feed", node: <ScopeToggle current="feed" hasClubs={(clubs.data ?? []).length > 0} /> },
          // ADR-1000: one Journal/Feed card a day, at the top of the Feed.
          { key: "prompt", column: "feed", node: <JournalPromptCard clubs={clubs.data ?? []} /> },
          {
            key: "greeting",
            column: "reminders",
            node: <GreetingCard nickname={currentUser?.nickname ?? ""} quote={landing.data?.quote} compact={layout === "three"} />,
          },
          { key: "support", column: "reminders", node: <SupportInbox /> },
          { key: "wellness", column: "reminders", node: <WellnessStrip /> },
          { key: "trials", column: "reminders", node: <MyTrialsCard /> },
          // ADR-386: after the 10th, 50th or 100th class only, once.
          { key: "review", column: "reminders", node: <ReviewAskCard /> },
          { key: "wod", column: "feed", node: gymClub ? <WodCard club={gymClub} /> : null },
          { key: "events", column: "reminders", node: <MyEventsCard /> },
          { key: "challenges", column: "feed", node: <ChallengesCard challenges={gamification?.active_challenges ?? []} /> },
          {
            key: "leaderboard",
            column: "feed",
            node: gamification && membership ? <LeaderboardCard leaderboard={gamification.leaderboard} /> : null,
          },
          // ADR-561: «Ίσως γνωρίζεις», right above the posts (on the right on wide screens).
          { key: "suggestions", column: "people", node: <HomeFollowSuggestions list={layout !== "one"} /> },
          // ADR-1000: the posts of the tier picked in the bar above (ADR-1050).
          { key: "posts", column: "feed", node: <FeedTiers clubs={clubs.data ?? []} /> },
        ]}
      />
    </FeedPage>
  );
}
