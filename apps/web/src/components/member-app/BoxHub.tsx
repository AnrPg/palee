"use client";

import { useTranslations } from "next-intl";
import { Suspense, useState } from "react";

import type { OrganizationMembership } from "@/api/organizations";
import { entitledFeatures, workoutsClosed } from "@/components/client/entitlement";
import { useClientEntitlement } from "@/components/client/use-client-entitlement";
import { aroundKindHref } from "@/components/around/around";
import { MemberActivityHistory } from "@/components/activity-log/MemberActivityHistory";
import { AnnouncementsCard } from "@/components/community/AnnouncementsCard";
import { DocumentsBoxCard, DocumentsButton } from "@/components/documents/DocumentsBoxCard";
import { gymClubFor } from "@/components/community/community";
import { useMyClubs } from "@/components/community/use-community";
import { statusTone, toneStyle } from "@/components/admin/finance/shared/member-standing";
import { AccessNotice, EntitlementCard, formatDate } from "@/components/finance/MembershipEntitlement";
import { BoxToday } from "@/components/member-app/box/BoxToday";
import { RenewButton } from "@/components/payments/BoxSales";
import { PendingPackages } from "@/components/payments/DeskPayment";
import { boxExtensionsFor } from "@/components/member-app/box/box-extensions";
import { CoachActions, NextCoachSession, SessionPackageSummary } from "@/components/member-app/box/CoachBox";
import { HubActionGrid, HubActionTile, HubButton, HubCard, HubIcons, HubPage } from "@/components/member-app/HubParts";
import { ProviderTitle } from "@/components/providers/ProviderSwitcher";
import { BoxResults } from "@/components/social/BoxSearch";
import { PeopleSearchField } from "@/components/social/PeopleSearch";
import { useDebounced } from "@/hooks/useDebounced";
import { TodayAcrossCard } from "@/components/providers/TodayAcrossCard";
import { SeasonsEntry } from "@/components/seasons/MySeasons";
import { useHasBillingProviders } from "@/lib/billing-providers";
import { useSelectedMembershipRole } from "@/lib/membership-role";
import { hasProgramme, onlineOnly } from "@/lib/role-navigation";
import { boxLayoutFor, boxTitle, type BoxLayout } from "@/lib/solo-coach";
import { boxChatHref } from "@/components/trials/box-chat-links";
import { useUiLocale } from "@/i18n/use-ui-locale";

/**
 * Box (brief §6.1, §7.4, mockup 08): "where and with whom do I train?".
 * Fixed order: «Σήμερα» across providers (ADR-162, only with more than one)
 * · today's workout · next booking · actions · membership (with «Φέρε φίλο»,
 * ADR-156, and the provider's seasons, ADR-167) · extensions (PT squads ADR-168, ADR-170) · announcements (the gym club's
 * #ανακοινώσεις, ADR-138). The title ▾ switches provider (board 17 Q1);
 * everything below it is that provider's.
 *
 * An independent coach (ADR-170, vision §7.10) gets the same layout in the
 * coach's words: «Νίκος Π. · Personal coach ▾», the next session instead of
 * the next class, Συνεδρίες · Βίντεο · Διατροφή · Μηνύματα, and the session
 * package; announcements come from the coach's «Team» club.
 *
 * Without a membership at any box or coach the cards mean nothing, so Box
 * shows only «Βρες box» (ANR 2026-10-24).
 */
export function BoxHub() {
  const t = useTranslations("MemberApp");
  const tProviders = useTranslations("Providers");
  const tCoach = useTranslations("SoloCoach");
  const { membership, memberships, isLoading } = useSelectedMembershipRole();
  const { hasBillingProviders } = useHasBillingProviders();
  const { entitlement } = useClientEntitlement();
  const clubs = useMyClubs();
  const gymClub = gymClubFor(clubs.data ?? [], membership?.organization.id);
  const layout = boxLayoutFor(membership?.organization.provider_kind);
  const name = membership?.settings?.brand_name?.trim() || membership?.organization.name || t("boxTitle");
  const title = boxTitle(name, layout, tProviders("kind.coach"));

  if (isLoading) return <HubPage title={t("boxTitle")}>{null}</HubPage>;
  if (memberships.length === 0) return <FindABox />;
  // ADR-595 (2A): someone who left keeps the box here only for the package
  // they kept: schedule, bookings and the WOD, no member channels or groups.
  const left = membership?.left ?? null;
  // ADR-871 (Q3 A): an «Online αθλητής» sees no classes, bookings or check-in.
  const inPerson = !onlineOnly(membership);

  return (
    <HubPage title={<ProviderTitle title={title} />}>
      {membership && left ? <LeftBoxNotice slug={membership.organization.slug} accessUntil={left.access_until} /> : null}
      <TodayAcrossCard />
      {/* ADR-252 (mockup s7 B): only while a mandatory document or the health certificate is missing. */}
      <DocumentsBoxCard />
      {layout === "coach" ? (
        <>
          <BoxToday nextSession={<NextCoachSession />} inPerson={inPerson} />
          <CoachActions entitlement={entitlement} inPerson={inPerson} />
        </>
      ) : (
        <>
          <BoxToday inPerson={inPerson} />
          <GymActions entitlement={entitlement} inPerson={inPerson} athlete={hasProgramme(membership)} />
        </>
      )}

      <HubCard eyebrow={layout === "coach" ? tCoach("box.package") : t("membership")}>
        <div className="mb-4 flex flex-col gap-3">
          <AccessNotice entitlement={entitlement} />
          {layout === "coach" && inPerson ? <SessionPackageSummary entitlement={entitlement} /> : null}
          {entitlement?.plan ? <EntitlementCard entitlement={entitlement} /> : null}
          {/* ADR-291: packages asked for in the app, waiting to be paid at the desk. */}
          {membership ? <PendingPackages slug={membership.organization.slug} /> : null}
          <Suspense fallback={null}>
            <SeasonsEntry />
          </Suspense>
          {/* ADR-760 (5A): what the box shared with the member, as «Το box». */}
          {membership ? <MemberActivityHistory slug={membership.organization.slug} /> : null}
        </div>
        <div className="flex flex-wrap gap-2">
          {/* ADR-248, mockup s4 B: renew online where the box sells packages. */}
          {membership ? <RenewButton slug={membership.organization.slug} /> : null}
          {hasBillingProviders ? (
            <HubButton href={membership ? `/me/payments?box=${encodeURIComponent(membership.organization.slug)}` : "/me/payments"}>
              {t("membershipOpen")}
            </HubButton>
          ) : null}
          {membership && !left ? (
            <HubButton href={`/me/referrals?box=${encodeURIComponent(membership.organization.slug)}`}>{t("membershipReferral")}</HubButton>
          ) : null}
          {/* ADR-282: write to the box about the membership. */}
          {membership && layout !== "coach" ? (
            <HubButton href={boxChatHref(membership.organization.slug, "membership")}>{t("membershipContactBox")}</HubButton>
          ) : null}
          <DocumentsButton />
        </div>
      </HubCard>

      {membership && !left ? <BoxExtensions membership={membership} layout={layout} /> : null}

      {gymClub && !left ? <AnnouncementsCard club={gymClub} /> : null}
    </HubPage>
  );
}

/** ADR-595: «Δεν είσαι μέλος», what the kept package still allows, and the way back in. */
function LeftBoxNotice({ slug, accessUntil }: { slug: string; accessUntil: string | null }) {
  const t = useTranslations("MemberApp");
  const locale = useUiLocale();
  return (
    <HubCard>
      <div className="flex min-w-0 flex-col gap-2" data-testid="box-left-notice">
        <span
          className="self-start rounded-full px-2 py-0.5 text-[11px] font-semibold"
          style={toneStyle(statusTone("former"))}
        >
          {t("boxLeftChip")}
        </span>
        <p className="text-sm" style={{ color: "var(--text)" }}>
          {accessUntil ? t("boxLeftPackage", { date: formatDate(locale, accessUntil) }) : t("boxLeftNoPackage")}
        </p>
        <div>
          <HubButton href={`/b/${encodeURIComponent(slug)}`}>{t("boxRejoin")}</HubButton>
        </div>
      </div>
    </HubCard>
  );
}

/**
 * Box for someone who is not in any box or with any coach yet: near me in
 * Γύρω μου, or by name (ADR-221) when they already know which one.
 */
function FindABox() {
  const t = useTranslations("MemberApp");
  const [query, setQuery] = useState("");
  const term = useDebounced(query.trim(), 250);
  return (
    <HubPage title={t("boxTitle")}>
      <HubCard>
        <h2 className="text-lg font-bold" style={{ color: "var(--text)" }}>{t("boxFindTitle")}</h2>
        <p className="mb-4 mt-1 text-sm" style={{ color: "var(--text-soft)" }}>{t("boxFindBody")}</p>
        <HubButton href={aroundKindHref("boxes")} primary>{t("boxFindAction")}</HubButton>
        <div className="mt-4 flex flex-col gap-3">
          <PeopleSearchField id="find-box-by-name" value={query} onChange={setQuery} label={t("boxFindByName")} />
          <BoxResults term={term} />
        </div>
      </HubCard>
    </HubPage>
  );
}

function GymActions({
  entitlement,
  inPerson,
  athlete,
}: {
  entitlement: ReturnType<typeof useClientEntitlement>["entitlement"];
  inPerson: boolean;
  athlete: boolean;
}) {
  const t = useTranslations("MemberApp");
  const tNav = useTranslations("Navigation");
  const features = entitledFeatures(entitlement, { inPerson });
  const closed = workoutsClosed(entitlement);
  // Each tile says what it is for (ANR 2026-12-02): «Πρόγραμμα» is the class
  // timetable to book, «Τα workouts μου» what the coach programmed for you.
  const actions = [
    { href: "/box/schedule", label: t("actionSchedule"), hint: t("actionScheduleHint"), icon: HubIcons.calendar, shown: inPerson, locked: false },
    // ADR-551 (mockups 2 A, 3 B): the programme one tap from Box; locked while access is closed.
    // ANR 2026-12-02: athletes only; a box member sees their WODs in Σήμερα, the class and «Αρχείο WOD».
    { href: "/box/workouts", label: tNav("myWorkouts"), hint: t("actionWorkoutsHint"), icon: HubIcons.dumbbell, shown: athlete, locked: closed },
    { href: "/box/appointments", label: t("actionAppointments"), hint: t("actionAppointmentsHint"), icon: HubIcons.clock, shown: features.includes("appointments"), locked: false },
    { href: "/box/videos", label: t("actionVideos"), hint: t("actionVideosHint"), icon: HubIcons.video, shown: features.includes("videos"), locked: false },
    { href: "/box/coach", label: t("actionCoach"), hint: t("actionCoachHint"), icon: HubIcons.chat, shown: features.includes("coaching"), locked: false },
  ].filter((action) => action.shown);

  return (
    <HubActionGrid label={t("boxActions")} count={actions.length}>
      {actions.map((action) => (
        <HubActionTile
          key={action.href}
          href={action.href}
          label={action.label}
          hint={action.hint}
          icon={action.icon}
          lockedLabel={action.locked ? t("lockedUntilActive") : undefined}
        />
      ))}
    </HubActionGrid>
  );
}

/** Sections other features plug into Box (`box-extensions.tsx`). */
function BoxExtensions({ membership, layout }: { membership: OrganizationMembership; layout: BoxLayout }) {
  return (
    <>
      {boxExtensionsFor(layout).map(({ id, Component }) => (
        <Component key={id} membership={membership} providerKind={layout} />
      ))}
    </>
  );
}
