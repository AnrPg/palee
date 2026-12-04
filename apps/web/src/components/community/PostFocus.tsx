"use client";

import Link from "next/link";
import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import {
  fetchClubPost,
  fetchProfilePost,
  postShowKey,
  type CommunityPostShow,
} from "@/api/community";
import { fetchBoxEvents } from "@/api/events";
import { PostCard } from "@/components/community/PostCard";
import { EventRow } from "@/components/events/EventParts";
import { HubPage } from "@/components/member-app/HubParts";
import { useSession } from "@/components/session-provider";
import { FollowButton } from "@/components/social/FollowButton";
import { JoinBoxButton } from "@/components/social/JoinBoxButton";
import { SPARK_GO_STYLE } from "@/lib/spark";

type GuestClub = NonNullable<CommunityPostShow["club"]>;

/**
 * ADR-1040: a club post as a notification opens it (`/clubs/<club>?post=`),
 * with its comments. Someone in the club gets a link to the whole club;
 * someone tagged in it from outside the club reads it as its guest (30 days,
 * replies only under it) with the club's card: what the club already shows,
 * «Γίνε μέλος» and «Ακολούθησε».
 */
export function ClubPostFocus({ postId }: { postId: string }) {
  const t = useTranslations("Community");
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const shown = useQuery({
    queryKey: postShowKey(postId),
    enabled: Boolean(token),
    queryFn: () => fetchClubPost(token!, postId),
    retry: false,
  });

  if (shown.isPending) return <FocusPage title={t("clubTitle")}><p style={{ color: "var(--dim)" }}>{t("loading")}</p></FocusPage>;
  if (!shown.data) return <FocusPage title={t("clubTitle")}><Gone /></FocusPage>;

  const { post, guest, club } = shown.data;
  const face = post.club;
  return (
    <FocusPage title={face?.name ?? t("clubTitle")}>
      <PostCard post={post} openComments guest={guest} />
      {guest && club ? (
        <GuestClubCard club={club} />
      ) : face ? (
        <Link
          href={`/clubs/${face.id}`}
          className="flex min-h-11 items-center justify-center rounded-2xl text-sm font-semibold"
          style={{ border: "1px solid var(--border)", color: "var(--text)" }}
          data-testid="post-focus-club"
        >
          {t("focusWholeClub", { club: face.name })}
        </Link>
      ) : null}
    </FocusPage>
  );
}

/** ADR-1040: a profile post a notification opens (`/people/<author>?post=`), above the profile. */
export function ProfilePostFocus({ postId }: { postId: string }) {
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const shown = useQuery({
    queryKey: postShowKey(postId),
    enabled: Boolean(token),
    queryFn: () => fetchProfilePost(token!, postId),
    retry: false,
  });
  if (shown.isPending) return null;
  if (!shown.data) return <div className="px-4"><Gone /></div>;
  return (
    <div className="px-4 pt-3" data-testid="profile-post-focus">
      <PostCard post={shown.data} openComments />
    </div>
  );
}

function Gone() {
  const t = useTranslations("Community");
  return (
    <p className="text-sm" style={{ color: "var(--text-soft)" }} data-testid="post-focus-gone">
      {t("focusGone")}
    </p>
  );
}

function FocusPage({ title, children }: { title: string; children: React.ReactNode }) {
  return <HubPage title={title}>{children}</HubPage>;
}

/**
 * The club under a guest's post: its face and description, its open events,
 * then «Γίνε μέλος» (Spark) beside «Ακολούθησε» (outlined), as everywhere a
 * box can be followed.
 */
function GuestClubCard({ club }: { club: GuestClub }) {
  const t = useTranslations("Community");
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const box = club.box ?? null;
  const events = useQuery({
    queryKey: ["community", "guest-club-events", box?.slug ?? null],
    enabled: Boolean(token && box),
    queryFn: () => fetchBoxEvents(token!, box!.slug),
    retry: false,
  });
  const upcoming = (events.data ?? []).slice(0, 3);

  return (
    <section
      className="flex flex-col gap-3 rounded-3xl p-4"
      style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
      aria-label={club.name}
      data-testid="guest-club-card"
    >
      <p className="text-xs font-semibold" style={{ color: "var(--dim)" }}>{t("guestNotice")}</p>
      <header className="flex items-center gap-3">
        {box?.logo_url ? (
          // eslint-disable-next-line @next/next/no-img-element -- the box's own logo
          <img src={box.logo_url} alt="" width={44} height={44} className="h-11 w-11 shrink-0 rounded-xl object-cover" />
        ) : null}
        <div className="min-w-0">
          <h2 className="truncate text-base font-extrabold" style={{ color: "var(--text)" }}>{club.name}</h2>
          {box && box.name !== club.name ? (
            <p className="truncate text-xs" style={{ color: "var(--dim)" }}>{box.name}</p>
          ) : null}
        </div>
      </header>
      {club.description ? (
        <p className="whitespace-pre-wrap text-sm" style={{ color: "var(--text-soft)" }}>{club.description}</p>
      ) : null}
      {upcoming.length > 0 ? (
        <div className="flex flex-col gap-2">
          <p className="text-xs font-bold uppercase tracking-[0.18em]" style={{ color: "var(--dim)" }}>{t("guestEvents")}</p>
          {upcoming.map((event) => (
            <EventRow key={event.id} event={event} />
          ))}
        </div>
      ) : null}
      <div className="flex flex-wrap gap-2">
        {box ? (
          <>
            <JoinBoxButton slug={box.slug} status={null} kind={box.provider_kind} />
            <FollowButton targetType="organization" targetId={box.organization_id} quiet />
          </>
        ) : (
          <Link
            href={`/clubs/${club.id}`}
            className="flex min-h-11 items-center justify-center whitespace-nowrap rounded-2xl px-4 text-sm font-extrabold"
            style={SPARK_GO_STYLE}
            data-testid="join-club"
          >
            {t("guestJoin")}
          </Link>
        )}
      </div>
    </section>
  );
}
