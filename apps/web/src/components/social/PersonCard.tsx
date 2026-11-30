"use client";

import { useCallback, useEffect, useRef, useState, type ReactNode } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { fetchPersonCard, personCardKey, type PersonCard as StaffCard } from "@/api/admin-users";
import { fetchPerson, personKey, type PersonProfile } from "@/api/social";
import { formatDate } from "@/components/finance/MembershipEntitlement";
import { StandingBadge } from "@/components/finance/StandingBadge";
import type { Standing } from "@/components/finance/standing";
import { useSession } from "@/components/session-provider";
import { profileHref } from "@/components/social/AvatarViewer";
import { FollowButton } from "@/components/social/FollowButton";
import { PersonAvatar } from "@/components/social/PersonAvatar";
import { CoachBadges, type CoachBadge } from "@/components/social/CoachBadges";
import { Dialog } from "@/components/ui/Dialog";
import { useAnchoredPosition } from "@/components/ui/floating";
import { Layer } from "@/components/ui/Layer";
import { roleLabel } from "@/i18n/presentation";
import { useUiTranslations } from "@/i18n/ui";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { adminHref, useOrganizationMemberships, useOrganizationTimeZone } from "@/lib/organization-slug";
import { isConsolePath } from "@/lib/view-mode";
import { formatInZone } from "@/lib/zoned-time";

/** ANR 2026-11-29 pick 6: a pointer resting this long opens the card (passing over does not). */
export const PERSON_CARD_HOVER_MS = 400;
/** ANR pick 7β: on a touch screen, holding this long opens the card as a sheet. */
export const PERSON_CARD_LONG_PRESS_MS = 500;
const CLOSE_GRACE_MS = 150;
const MOVE_TOLERANCE_PX = 10;

type Mode = "hover" | "sheet";

/**
 * The person card (ANR 2026-11-29, mockup C): photo, name and what the
 * viewer may know about the person, over whatever shows them. On a computer
 * it opens when the pointer rests on the person's photo or name, or when the
 * keyboard focuses them; on a touch screen a long press opens it as a sheet,
 * and a plain tap does what it always did (the photo opens full size).
 *
 * In the staff console it is the box's card (roles, package, standing,
 * last class, member since, contact, by the caller's rights); elsewhere the
 * social one (@handle, followers, the box, «Ακολούθησε»).
 */
export function PersonCardTrigger({
  personId,
  name,
  children,
  className,
}: {
  personId: string;
  name: string;
  children: ReactNode;
  className?: string;
}) {
  const anchor = useRef<HTMLSpanElement>(null);
  const [mode, setMode] = useState<Mode | null>(null);
  const openTimer = useRef<number | undefined>(undefined);
  const closeTimer = useRef<number | undefined>(undefined);
  const press = useRef<{ x: number; y: number } | null>(null);
  const swallowClick = useRef(false);

  const clearTimers = () => {
    window.clearTimeout(openTimer.current);
    window.clearTimeout(closeTimer.current);
  };
  useEffect(() => clearTimers, []);

  const close = useCallback(() => {
    clearTimers();
    setMode(null);
  }, []);
  const scheduleClose = () => {
    window.clearTimeout(openTimer.current);
    window.clearTimeout(closeTimer.current);
    closeTimer.current = window.setTimeout(() => setMode((current) => (current === "hover" ? null : current)), CLOSE_GRACE_MS);
  };
  const keepOpen = () => window.clearTimeout(closeTimer.current);

  return (
    <>
      <span
        ref={anchor}
        className={`[-webkit-touch-callout:none] ${className ?? "inline-flex shrink-0"}`}
        data-person-card-trigger={personId}
        onPointerEnter={(event) => {
          if (event.pointerType === "touch") return;
          keepOpen();
          if (mode) return;
          window.clearTimeout(openTimer.current);
          openTimer.current = window.setTimeout(() => setMode("hover"), PERSON_CARD_HOVER_MS);
        }}
        onPointerLeave={(event) => {
          if (event.pointerType === "touch") return;
          scheduleClose();
        }}
        onPointerDown={(event) => {
          if (event.pointerType !== "touch") {
            // A press is not a hover: let the click do its own thing.
            window.clearTimeout(openTimer.current);
            return;
          }
          press.current = { x: event.clientX, y: event.clientY };
          window.clearTimeout(openTimer.current);
          openTimer.current = window.setTimeout(() => {
            press.current = null;
            swallowClick.current = true;
            setMode("sheet");
          }, PERSON_CARD_LONG_PRESS_MS);
        }}
        onPointerMove={(event) => {
          const start = press.current;
          if (!start) return;
          if (Math.hypot(event.clientX - start.x, event.clientY - start.y) > MOVE_TOLERANCE_PX) {
            press.current = null;
            window.clearTimeout(openTimer.current);
          }
        }}
        onPointerUp={() => {
          if (press.current) window.clearTimeout(openTimer.current);
          press.current = null;
        }}
        onPointerCancel={() => {
          press.current = null;
          window.clearTimeout(openTimer.current);
        }}
        onContextMenu={(event) => {
          // The long press is the card's, not the browser's menu.
          if (swallowClick.current || mode === "sheet") event.preventDefault();
        }}
        onClickCapture={(event) => {
          if (!swallowClick.current) return;
          swallowClick.current = false;
          event.preventDefault();
          event.stopPropagation();
        }}
        onFocus={(event) => {
          if (event.target instanceof Element && event.target.matches(":focus-visible")) setMode("hover");
        }}
        onBlur={scheduleClose}
        onKeyDown={(event) => {
          if (event.key === "Escape" && mode) {
            event.stopPropagation();
            close();
          }
        }}
      >
        {children}
      </span>
      {/* The card is portalled, but React still bubbles its events to the
          row that showed the person (a link, a notification): they stay here. */}
      <span className="contents" onClick={stop} onPointerDown={stop} onKeyDown={stop}>
      {mode === "hover" ? (
        <HoverCard anchorRef={anchor} personId={personId} name={name} onEnter={keepOpen} onLeave={scheduleClose} onClose={close} />
      ) : null}
      {mode === "sheet" ? (
        <Dialog onClose={close} ariaLabel={name} variant="sheet" size="sm" testId="person-card-sheet">
          <PersonCardBody personId={personId} name={name} onNavigate={close} />
        </Dialog>
      ) : null}
      </span>
    </>
  );
}

const stop = (event: { stopPropagation: () => void }) => event.stopPropagation();

function HoverCard({
  anchorRef,
  personId,
  name,
  onEnter,
  onLeave,
  onClose,
}: {
  anchorRef: React.RefObject<HTMLSpanElement | null>;
  personId: string;
  name: string;
  onEnter: () => void;
  onLeave: () => void;
  onClose: () => void;
}) {
  const t = useTranslations("Social");
  const card = useRef<HTMLDivElement>(null);
  const position = useAnchoredPosition(anchorRef, card, { width: 300 });
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose]);

  return (
    <Layer hidesBottomNav={false}>
      <div
        ref={card}
        role="dialog"
        aria-label={t("personCardLabel", { name })}
        data-testid="person-card"
        className="rounded-[1.2rem] p-4 text-sm shadow-xl"
        style={{
          position: "fixed",
          left: position?.left ?? -10_000,
          top: position?.top ?? -10_000,
          width: 300,
          maxHeight: position?.maxHeight,
          overflowY: "auto",
          zIndex: "var(--z-popover)",
          background: "var(--panel)",
          border: "1px solid var(--border)",
          color: "var(--text)",
        }}
        onPointerEnter={onEnter}
        onPointerLeave={onLeave}
      >
        <PersonCardBody personId={personId} name={name} onNavigate={onClose} />
      </div>
    </Layer>
  );
}

/** The card's content: the box's card in the console, the social one elsewhere. */
export function PersonCardBody({ personId, name, onNavigate }: { personId: string; name: string; onNavigate: () => void }) {
  const pathname = usePathname();
  return isConsolePath(pathname) ? (
    <StaffCardBody personId={personId} name={name} pathname={pathname} onNavigate={onNavigate} />
  ) : (
    <MemberCardBody personId={personId} name={name} onNavigate={onNavigate} />
  );
}

function CardHeader({
  name,
  handle,
  url,
  badge,
}: {
  name: string;
  handle?: string | null;
  url?: string | null;
  badge?: CoachBadge | null;
}) {
  return (
    <div className="flex items-center gap-3">
      <PersonAvatar name={name} url={url} size={56} />
      <p className="min-w-0">
        <span className="block truncate text-base font-extrabold">{name}</span>
        <CoachBadges badge={badge} />
        {handle ? (
          <span className="block truncate text-xs" style={{ color: "var(--dim)" }}>
            @{handle}
          </span>
        ) : null}
      </p>
    </div>
  );
}

function Row({ label, children, testId }: { label: string; children: ReactNode; testId?: string }) {
  return (
    <>
      <dt style={{ color: "var(--dim)" }}>{label}</dt>
      <dd className="m-0 min-w-0 font-semibold [overflow-wrap:anywhere]" data-testid={testId}>
        {children}
      </dd>
    </>
  );
}

const buttonClass = "flex min-h-10 items-center justify-center rounded-xl px-3 text-[13px] font-bold";

/** The org slug of a console URL (/org/:slug/admin…), else the unprefixed console. */
function consoleSlug(pathname: string | null) {
  return pathname?.match(/^\/org\/([^/]+)/)?.[1] ?? null;
}

function StaffCardBody({ personId, name, pathname, onNavigate }: { personId: string; name: string; pathname: string | null; onNavigate: () => void }) {
  const t = useTranslations("Social");
  const ui = useUiTranslations();
  const locale = useUiLocale();
  const zone = useOrganizationTimeZone();
  const token = useSession().tokens?.access_token ?? null;
  const card = useQuery({
    queryKey: personCardKey(personId),
    enabled: Boolean(token),
    staleTime: 60_000,
    queryFn: () => fetchPersonCard(token!, personId),
  });
  const data: StaffCard | undefined = card.data;
  const slug = consoleSlug(pathname);
  const profile = adminHref(`/admin/users/${encodeURIComponent(personId)}`, slug);
  const standing = (data?.membership?.standing ?? null) as Standing | null;
  const owes = (standing?.outstanding_cents ?? 0) > 0;
  const pkg = data?.membership?.package;
  const directory = data?.directory;
  const contact = data?.contact;

  return (
    <div className="grid gap-3">
      <CardHeader name={data?.person.nickname ?? name} handle={data?.person.handle} url={data?.person.avatar_url} badge={data?.person.coach_badge} />
      {card.isPending ? (
        <p className="text-xs" style={{ color: "var(--dim)" }}>
          {ui("loading33ce417")}
        </p>
      ) : null}
      {data && (directory || data.membership || contact) ? (
        <dl className="m-0 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1.5 text-[13px]">
          {directory ? (
            <Row label={t("cardRoles")} testId="person-card-roles">
              {directory.roles.map((role) => roleLabel(role, ui)).join(" · ")}
            </Row>
          ) : null}
          {data.membership ? (
            <Row label={t("cardPackage")} testId="person-card-package">
              {pkg?.name
                ? pkg.ends_on
                  ? t(pkg.renews ? "cardPackageRenews" : "cardPackageEnds", { name: pkg.name, date: formatDate(locale, pkg.ends_on) })
                  : pkg.name
                : t("cardNoPackage")}
            </Row>
          ) : null}
          {standing ? (
            <Row label={t("cardStanding")} testId="person-card-standing">
              <StandingBadge standing={standing} />
            </Row>
          ) : null}
          {directory ? (
            <Row label={t("cardLastVisit")} testId="person-card-last-visit">
              {directory.last_visit_at ? formatInZone(directory.last_visit_at, zone, locale, "day-time") : t("cardLastVisitNever")}
            </Row>
          ) : null}
          {directory?.member_since ? (
            <Row label={t("cardMemberSince")} testId="person-card-member-since">
              {new Intl.DateTimeFormat(locale, { month: "short", year: "numeric" }).format(new Date(directory.member_since))}
            </Row>
          ) : null}
          {contact && (contact.email || contact.phone_e164) ? (
            <Row label={t("cardContact")} testId="person-card-contact">
              <span className="grid">
                {contact.phone_e164 ? (
                  <a href={`tel:${contact.phone_e164}`} dir="ltr" className="underline-offset-2 hover:underline" style={{ color: "var(--primary)" }}>
                    {contact.phone_e164}
                  </a>
                ) : null}
                {contact.email ? (
                  <a href={`mailto:${contact.email}`} className="truncate underline-offset-2 hover:underline" style={{ color: "var(--primary)" }}>
                    {contact.email}
                  </a>
                ) : null}
              </span>
            </Row>
          ) : null}
        </dl>
      ) : null}
      <div className={`grid gap-2 ${data?.finance_access ? "grid-cols-2" : "grid-cols-1"}`}>
        <Link href={profile} onClick={onNavigate} className={buttonClass} style={{ background: "var(--panel-raised)", color: "var(--text)" }}>
          {t("avatarViewerProfile")}
        </Link>
        {data?.finance_access ? (
          <Link
            href={`${profile}?tab=finance`}
            onClick={onNavigate}
            className={buttonClass}
            style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
            data-testid="person-card-finance"
          >
            {t(owes ? "cardCollect" : "cardFinance")}
          </Link>
        ) : null}
      </div>
    </div>
  );
}

function MemberCardBody({ personId, name, onNavigate }: { personId: string; name: string; onNavigate: () => void }) {
  const t = useTranslations("Social");
  const ui = useUiTranslations();
  const token = useSession().tokens?.access_token ?? null;
  const memberships = useOrganizationMemberships();
  const person = useQuery({
    queryKey: personKey(personId),
    enabled: Boolean(token),
    staleTime: 60_000,
    queryFn: () => fetchPerson(token!, personId),
  });
  const data: PersonProfile | undefined = person.data;
  const mine = Boolean(data?.is_me);
  const myBoxes = new Set((Array.isArray(memberships.data) ? memberships.data : []).map((membership) => membership.organization.slug));
  const box = data?.box ?? null;

  return (
    <div className="grid gap-3">
      <CardHeader name={data?.nickname ?? name} handle={data?.handle} url={data?.avatar_url} badge={data?.coach_badge} />
      {person.isPending ? (
        <p className="text-xs" style={{ color: "var(--dim)" }}>
          {ui("loading33ce417")}
        </p>
      ) : null}
      {data ? (
        <p className="m-0 grid gap-0.5 text-[13px]" style={{ color: "var(--text-soft)" }}>
          <span data-testid="person-card-followers">{t("cardFollowers", { count: data.followers_count })}</span>
          {box ? (
            <span data-testid="person-card-box">{t(myBoxes.has(box.slug) ? "cardSharedBox" : "cardBox", { name: box.name })}</span>
          ) : null}
        </p>
      ) : null}
      <div className={`grid gap-2 ${data && !mine ? "grid-cols-2" : "grid-cols-1"}`}>
        <Link href={profileHref(personId, mine)} onClick={onNavigate} className={buttonClass} style={{ background: "var(--panel-raised)", color: "var(--text)" }}>
          {t("avatarViewerProfile")}
        </Link>
        {data && !mine ? (
          <FollowButton targetType="user" targetId={personId} initialStatus={data.my_status} followsMe={data.follows_me} buddy={data.buddy} wide />
        ) : null}
      </div>
    </div>
  );
}
