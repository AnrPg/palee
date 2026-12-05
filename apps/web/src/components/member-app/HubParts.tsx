"use client";

import Link from "next/link";

import { LockIcon } from "@/components/ui/LockIcon";
import type { CSSProperties, ReactNode } from "react";
import { TopBarActions } from "@/components/nav/top-bar-slot";
import type { GuideAnchor } from "@/lib/guides/anchors";

// Shared building blocks of the four member hubs (ADR-137). Hubs use fixed
// slots: a card keeps its place and shows an empty state instead of moving
// (brief §4.2, §8.5).

/**
 * The Feed's page (both scopes), with no visible page title: the title stays
 * for screen readers as the page's heading. The Palee logo and the bell live in the
 * member top bar (owner, 2026-10-24); `action` (⊕ new post, vision §4
 * principle 3: only on the Feed) goes next to the bell.
 */
export function FeedPage({
  title,
  action,
  wide = false,
  children,
}: {
  title: string;
  action: ReactNode;
  /** Αρχική's three columns (`home/HomeColumns`) need the whole width. */
  wide?: boolean;
  children: ReactNode;
}) {
  return (
    <main className={`motion-stagger mx-auto flex w-full ${wide ? "max-w-7xl" : "max-w-xl"} flex-col gap-4 px-4 pb-6 pt-4`}>
      <h1 className="sr-only">{title}</h1>
      <TopBarActions>{action}</TopBarActions>
      {children}
    </main>
  );
}

export function HubPage({
  title,
  actions,
  back,
  children,
}: {
  title: ReactNode;
  actions?: ReactNode;
  /** A way back above the title, e.g. `<BackToMe />` on Εγώ's sub-pages. */
  back?: ReactNode;
  children: ReactNode;
}) {
  return (
    <main className="mx-auto flex w-full max-w-xl flex-col gap-4 px-4 pb-6 pt-4">
      {back}
      <header className="flex items-center justify-between gap-3">
        <h1 className="text-3xl font-extrabold tracking-tight" style={{ color: "var(--text)" }}>
          {title}
        </h1>
        {actions}
      </header>
      {children}
    </main>
  );
}

export function HubCard({ eyebrow, children, highlighted, guide }: { eyebrow?: string; children: ReactNode; highlighted?: boolean; guide?: GuideAnchor }) {
  return (
    <section
      data-guide={guide}
      className="rounded-3xl p-5"
      style={{
        background: highlighted ? "color-mix(in srgb, var(--primary) 8%, var(--panel))" : "var(--panel)",
        border: `1px solid ${highlighted ? "color-mix(in srgb, var(--primary) 45%, transparent)" : "var(--border)"}`,
      }}
    >
      {eyebrow ? (
        <p className="mb-2 text-xs font-bold uppercase tracking-[0.18em]" style={{ color: "var(--dim)" }}>
          {eyebrow}
        </p>
      ) : null}
      {children}
    </section>
  );
}

/**
 * A card's button. Its label never wraps (a wrapped label sat off-centre,
 * ANR 2026-11-02): put buttons in a `flex flex-wrap` row, where they grow to
 * fill it and move to the next line when they don't fit.
 */
export function HubButton({ href, children, primary }: { href: string; children: ReactNode; primary?: boolean }) {
  return (
    <Link
      href={href}
      className="flex min-h-11 flex-auto items-center justify-center gap-2 whitespace-nowrap rounded-2xl px-4 text-center text-sm font-bold"
      style={{
        background: primary ? "var(--primary)" : "var(--panel-raised)",
        color: primary ? "var(--primary-contrast)" : "var(--text)",
        border: primary ? "none" : "1px solid var(--border)",
      }}
    >
      {children}
    </Link>
  );
}

/**
 * One of Box's action tiles: the icon, the name and, under it, one quiet line
 * saying what it is for (`hint`, ANR 2026-12-02: «Πρόγραμμα» and «Τα workouts
 * μου» side by side read as the same thing). Icon and text sit on one row and
 * the text wraps inside its own column, so a long name never pushes the icon
 * out of line with its neighbours.
 */
export function HubActionTile({
  href,
  label,
  hint,
  icon,
  lockedLabel,
}: {
  href: string;
  label: string;
  hint?: string;
  icon: ReactNode;
  lockedLabel?: string;
}) {
  const className = "flex min-h-16 min-w-0 items-center gap-3 rounded-2xl px-3 py-2.5 text-start";
  const text = (
    <span className="flex min-w-0 flex-1 flex-col">
      <span className="flex items-center gap-1 text-sm font-semibold leading-tight [overflow-wrap:anywhere]">
        {label}
        {lockedLabel ? <LockIcon size={12} /> : null}
      </span>
      {hint ? (
        <span className="mt-0.5 text-xs leading-snug" style={{ color: "var(--dim)" }}>
          {hint}
        </span>
      ) : null}
    </span>
  );
  // ADR-551 (mockup 3 B): shown greyed with a lock and not pressable while the member's access is closed.
  if (lockedLabel) {
    return (
      <span
        role="link"
        aria-disabled="true"
        aria-label={`${label}. ${lockedLabel}`}
        title={lockedLabel}
        className={`${className} cursor-not-allowed opacity-50`}
        style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
      >
        <span className="shrink-0" style={{ color: "var(--dim)" }}>{icon}</span>
        {text}
      </span>
    );
  }
  return (
    <Link
      href={href}
      aria-label={hint ? `${label}. ${hint}` : undefined}
      className={className}
      style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
    >
      <span className="shrink-0" style={{ color: "var(--primary-strong)" }}>{icon}</span>
      {text}
    </Link>
  );
}

/**
 * The grid Box's action tiles sit in: two per row on phones (room for the
 * name and its line), all on one row from `sm` up when they fit.
 */
export function HubActionGrid({ label, count, children }: { label: string; count: number; children: ReactNode }) {
  return (
    <nav
      aria-label={label}
      className="grid grid-cols-2 gap-2 sm:[grid-template-columns:repeat(var(--hub-actions),minmax(0,1fr))]"
      style={{ "--hub-actions": Math.min(Math.max(count, 1), 4) } as CSSProperties}
    >
      {children}
    </nav>
  );
}

export function HubListRow({
  href,
  onClick,
  label,
  detail,
  badge,
}: {
  href?: string;
  onClick?: () => void;
  label: string;
  detail?: string;
  /** A count or marker shown before the chevron (e.g. unread buddy messages). */
  badge?: ReactNode;
}) {
  const body = (
    <>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="text-sm font-semibold" style={{ color: "var(--text)" }}>
          {label}
        </span>
        {detail ? (
          <span className="truncate text-xs" style={{ color: "var(--dim)" }}>
            {detail}
          </span>
        ) : null}
      </span>
      {badge ?? null}
      <span aria-hidden="true" style={{ color: "var(--dim)" }}>
        ›
      </span>
    </>
  );
  const className = "flex min-h-12 w-full items-center justify-between gap-3 px-5 py-3 text-left";
  const style = { borderTop: "1px solid var(--border)" };
  if (href) {
    return (
      <Link href={href} className={className} style={style}>
        {body}
      </Link>
    );
  }
  return (
    <button type="button" onClick={onClick} className={className} style={style}>
      {body}
    </button>
  );
}

export function HubList({ children }: { children: ReactNode }) {
  return (
    <section
      className="overflow-hidden rounded-3xl [&>*:first-child]:border-t-0"
      style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
    >
      {children}
    </section>
  );
}

const iconProps = {
  width: 22,
  height: 22,
  viewBox: "0 0 24 24",
  fill: "none",
  stroke: "currentColor",
  strokeWidth: 1.8,
  strokeLinecap: "round" as const,
  strokeLinejoin: "round" as const,
  "aria-hidden": true,
};

export const HubIcons = {
  calendar: (
    <svg {...iconProps}>
      <rect x="3.5" y="5" width="17" height="15.5" rx="2" />
      <path d="M3.5 10h17M8 3v4M16 3v4" />
    </svg>
  ),
  clock: (
    <svg {...iconProps}>
      <circle cx="12" cy="12" r="8.5" />
      <path d="M12 7.5V12l3 2" />
    </svg>
  ),
  video: (
    <svg {...iconProps}>
      <rect x="3" y="6" width="13" height="12" rx="2" />
      <path d="m16 10.5 5-3v9l-5-3" />
    </svg>
  ),
  chat: (
    <svg {...iconProps}>
      <path d="M4 5h16v11H9l-5 4V5Z" />
    </svg>
  ),
  dumbbell: (
    <svg {...iconProps}>
      <path d="M6.5 6.5v11M17.5 6.5v11M3.5 9v6M20.5 9v6M6.5 12h11" />
    </svg>
  ),
};
