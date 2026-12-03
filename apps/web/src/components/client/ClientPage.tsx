"use client";

import Link from "next/link";
import { useId, useState } from "react";

import { useUiTranslations } from "@/i18n/ui";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { PageHeader } from "@/components/PageHeader";
import {
  FEATURE_CAPABILITIES,
  featureOfCapability,
  isNotEntitledError,
  missingCapability,
  type ClientCapability,
  type ClientFeature,
} from "@/components/client/entitlement";
import { clientErrorMessage } from "@/components/client/errors";
import { ErrorNotice } from "@/components/ui/ErrorNotice";

/** Shared frame for client (member/athlete) pages. */
export function ClientPage({
  title,
  actions,
  children,
}: {
  title: string;
  intro?: string;
  actions?: React.ReactNode;
  children: React.ReactNode;
}) {
  return (
    <main className="min-h-screen px-4 py-8 md:px-10 md:py-10" style={{ background: "var(--bg)" }}>
      <div className="mx-auto flex max-w-4xl flex-col gap-6">
        <div className="flex flex-wrap items-end justify-between gap-3">
          <PageHeader title={title} />
          {actions}
        </div>
        {children}
      </div>
    </main>
  );
}

/**
 * A ClientCard closed by default: its header is one tap target (title, a
 * one-line summary, a non-interactive badge such as an allowance, and a
 * chevron) and the body shows only once opened. For a section most visits
 * never use (a form, a history) so the page stays calm.
 */
export function CollapsibleClientCard({
  title,
  summary,
  badge,
  defaultOpen = false,
  children,
  id,
  testId,
}: {
  title: string;
  /** One quiet line under the title saying what opening it is for. */
  summary?: string;
  /** Plain text or a pill, never a control: it sits inside the header button. */
  badge?: React.ReactNode;
  defaultOpen?: boolean;
  children: React.ReactNode;
  id?: string;
  testId?: string;
}) {
  const [open, setOpen] = useState(defaultOpen);
  const bodyId = useId();
  return (
    <section
      id={id}
      aria-label={title}
      className="rounded-2xl"
      style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
      data-testid={testId}
    >
      <button
        type="button"
        aria-expanded={open}
        aria-controls={bodyId}
        onClick={() => setOpen((value) => !value)}
        className="flex min-h-14 w-full items-center gap-3 rounded-2xl p-4 text-start sm:px-5"
      >
        <span className="flex min-w-0 flex-1 flex-col gap-0.5">
          <span className="flex flex-wrap items-center gap-2">
            <span className="text-sm font-bold" style={{ color: "var(--text)" }}>{title}</span>
            {badge}
          </span>
          {summary ? <span className="text-xs" style={{ color: "var(--dim)" }}>{summary}</span> : null}
        </span>
        <svg
          aria-hidden="true"
          viewBox="0 0 20 20"
          width="18"
          height="18"
          className="shrink-0 transition-transform"
          style={{ color: "var(--dim)", transform: open ? "rotate(180deg)" : undefined }}
        >
          <path d="M5 7.5l5 5 5-5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      </button>
      {open ? (
        <div id={bodyId} className="px-4 pb-4 sm:px-5 sm:pb-5">
          {children}
        </div>
      ) : null}
    </section>
  );
}

export function ClientCard({
  title,
  children,
  aside,
  titleAside,
  id,
}: {
  title?: string;
  children: React.ReactNode;
  aside?: React.ReactNode;
  /** Small things right after the title (a «?», a «since» badge); they never make the header wrap. */
  titleAside?: React.ReactNode;
  id?: string;
}) {
  return (
    <section
      id={id}
      aria-label={title}
      className="rounded-2xl p-4 sm:p-5"
      style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
    >
      {title || aside ? (
        <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
          {title && titleAside ? (
            <div className="flex min-w-0 grow items-center gap-1.5">
              <h2 className="text-sm font-semibold uppercase tracking-[0.18em]" style={{ color: "var(--dim)" }}>
                {title}
              </h2>
              {titleAside}
            </div>
          ) : title ? (
            <h2 className="text-sm font-semibold uppercase tracking-[0.18em]" style={{ color: "var(--dim)" }}>
              {title}
            </h2>
          ) : <span />}
          {aside}
        </div>
      ) : null}
      {children}
    </section>
  );
}

/** The package option a capability is switched on by (its name in the package wizard). */
const CAPABILITY_LABEL_KEYS: Record<ClientCapability, string> = {
  watch_on_demand: "pkgFieldContentOnDemandVideo",
  view_advanced_analytics: "pkgFieldContentAdvancedAnalytics",
  request_form_reviews: "pkgFieldOnlineCoachingFormReviews",
  receive_nutrition_plan: "pkgFieldOnlineCoachingNutritionPlan",
  book_pt_sessions: "pkgSectionPersonalTraining",
  book_assessments: "pkgFieldPersonalTrainingAssessments",
};

/** The feature's name, as the page that offers it is titled. */
const FEATURE_TITLE_KEYS: Record<ClientFeature, string> = {
  videos: "clVideosTitle",
  progress: "progress1b90271",
  coaching: "clCoachingTitle",
  appointments: "clAppointmentsTitle",
};

/**
 * Friendly state for a service the client's package does not include.
 * ADR-990: it names the service, and the package options that unlock it, so
 * the person knows what to ask their box for.
 */
export function NotIncluded({
  feature,
  capabilities,
}: {
  feature?: ClientFeature;
  capabilities?: readonly ClientCapability[];
}) {
  const i18n = useUiTranslations();
  const locale = useUiLocale();
  const options = capabilities ?? (feature ? FEATURE_CAPABILITIES[feature] : []);
  const names = options.map((capability) => i18n(CAPABILITY_LABEL_KEYS[capability]));
  const ask = names.length > 0 ? new Intl.ListFormat(locale, { type: "disjunction" }).format(names) : null;
  return (
    <section
      className="rounded-2xl p-6 text-center"
      style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
      data-testid="not-included"
    >
      {feature ? (
        <h2 className="text-lg font-semibold" style={{ color: "var(--text)" }}>
          {i18n(FEATURE_TITLE_KEYS[feature])}
        </h2>
      ) : null}
      {feature ? (
        <p className="mt-1 text-sm font-semibold" style={{ color: "var(--text-soft)" }}>
          {i18n("clNotIncludedTitle")}
        </p>
      ) : (
        <h2 className="text-lg font-semibold" style={{ color: "var(--text)" }}>
          {i18n("clNotIncludedTitle")}
        </h2>
      )}
      <p className="mx-auto mt-2 max-w-md text-sm" style={{ color: "var(--muted)" }}>
        {ask ? i18n("clNotIncludedAsk", { options: ask }) : i18n("clNotIncludedBody")}
      </p>
      <Link
        href="/me/payments"
        className="mt-4 inline-block rounded-full px-4 py-2 text-sm font-semibold"
        style={{ background: "var(--border)", color: "var(--text)" }}
      >
        {i18n("clViewMyPackage")}
      </Link>
    </section>
  );
}

export function LoadingLine() {
  const i18n = useUiTranslations();
  return (
    <p className="text-sm" role="status" style={{ color: "var(--dim)" }}>
      {i18n("loading33ce417")}
    </p>
  );
}

/** Error line for a failed load; a 403 shows the not-included state instead. */
export function QueryProblem({ error, onRetry }: { error: unknown; onRetry?: () => void }) {
  const i18n = useUiTranslations();
  if (isNotEntitledError(error)) {
    const capability = missingCapability(error);
    return capability ? (
      <NotIncluded feature={featureOfCapability(capability)} capabilities={[capability]} />
    ) : (
      <NotIncluded />
    );
  }
  return (
    <ErrorNotice
      action={
        onRetry ? (
          <button
            type="button"
            onClick={onRetry}
            className="rounded-full px-3 py-1 text-xs font-semibold"
            style={{ background: "var(--panel)", color: "var(--text)", border: "1px solid var(--danger-border)" }}
          >
            {i18n("retry9f5cd8a")}
          </button>
        ) : null
      }
    >
      {clientErrorMessage(error, i18n)}
    </ErrorNotice>
  );
}

export function EmptyLine({ children }: { children: React.ReactNode }) {
  return (
    <p className="rounded-xl px-4 py-4 text-sm" style={{ background: "var(--panel-muted)", color: "var(--dim)" }}>
      {children}
    </p>
  );
}
