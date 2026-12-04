"use client";

import {useUiLocale} from "@/i18n/use-ui-locale";
import {useUiTranslations} from "@/i18n/ui";
import Link from "next/link";
import { useQuery } from "@tanstack/react-query";
import {
  CartesianGrid,
  Line,
  LineChart,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";

import { fetchFinanceAnalyticsSummary, fetchFinanceQueues, fetchFinanceSummary, type FinanceRecord } from "@/api/finance";
import { AnalyticsFilterBar } from "@/components/admin/analytics/AnalyticsFilterBar";
import { KpiSections } from "@/components/admin/analytics/KpiWidgets";
import { MetricHelp } from "@/components/admin/analytics/MetricHelp";
import { expiringWithinDays } from "@/components/admin/finance/finance-queues";
import { useAnalyticsDirectory } from "@/components/admin/analytics/use-analytics-directory";
import { useAnalyticsFilter } from "@/components/admin/analytics/use-analytics-filter";
import type { AnalyticsDimension } from "@/lib/analytics-filter";
import { CHART_FIRST_SIZE } from "@/lib/chart-size";
import { SemanticLabel } from "@/components/semantic-label";
import { useSession } from "@/components/session-provider";
import { useBusinessFeatures } from "@/lib/use-business-features";
import { adminHref, useOrganizationSlug } from "@/lib/organization-slug";
import { PageHeader, pageHeaderActionClass } from "@/components/PageHeader";
import { BranchFilterControl, BranchSplits, useBranchFilter, type BranchSplit } from "@/components/admin/BranchFilter";
import { RevenueStreamsCard } from "@/components/admin/finance/RevenueStreamsCard";
import { BackLink } from "@/components/ui/BackLink";
import { FitFigure } from "@/components/ui/FitFigure";

/** The filter groups of «Στατιστικά › Οικονομικά» (ADR-462 §1). */
export const FINANCE_DIMENSIONS: readonly AnalyticsDimension[] = ["location_ids", "package_ids", "tenure_bands", "age_bands", "genders"];

function money(uiLocale: string, cents: unknown) {
  const amount = typeof cents === "number" ? cents : Number(cents ?? 0);
  return new Intl.NumberFormat(uiLocale, { style: "currency", currency: "EUR" }).format(amount / 100);
}

function percent(value: unknown) {
  const amount = typeof value === "number" ? value : Number(value ?? 0);
  return `${amount.toFixed(1)}%`;
}

function field(record: FinanceRecord | null | undefined, key: string, fallback = "") {
  const value = record?.[key];
  if (value === null || value === undefined) return fallback;
  return String(value);
}

function dateText(value: unknown) {
  if (!value) return "—";
  return String(value).slice(0, 10);
}

function daysOverdue(dateStr: string | null | undefined): number {
  if (!dateStr) return 0;
  return Math.floor((Date.now() - new Date(dateStr).getTime()) / 86_400_000);
}

export function FinanceDashboard({ analyticsMode = false }: { analyticsMode?: boolean }) {
  const uiLocale = useUiLocale();
  const i18n = useUiTranslations();
  const { tokens } = useSession();
  const organizationSlug = useOrganizationSlug();
  const token = tokens?.access_token;
  const enabled = Boolean(token);
  // ADR-186 §7: every figure and list below follows the branch filter. In
  // «Στατιστικά» (ADR-462) the page filter replaces it: period, branches and
  // the other groups, kept in the URL.
  const branchFilter = useBranchFilter(analyticsMode ? "finance-analytics" : "finance-dashboard");
  const analyticsFilter = useAnalyticsFilter();
  const directory = useAnalyticsDirectory();
  const filterLocations = analyticsFilter.filter.location_ids.length > 0 ? analyticsFilter.filter.location_ids.join(",") : undefined;
  const locationIds = analyticsMode ? filterLocations : branchFilter.param;
  const features = useBusinessFeatures({ locationIds });

  const summaryQuery = useQuery({
    queryKey: analyticsMode
      ? ["admin", "finance", "summary", "analytics", analyticsFilter.queryKey]
      : ["admin", "finance", "summary", locationIds ?? "all"],
    enabled,
    queryFn: () => (analyticsMode ? fetchFinanceAnalyticsSummary(token!, analyticsFilter.apiQuery) : fetchFinanceSummary(token!, locationIds)),
  });

  const queuesQuery = useQuery({
    queryKey: ["admin", "finance", "queues", locationIds ?? "all"],
    enabled,
    queryFn: () =>
      fetchFinanceQueues(token!, locationIds ? { location_ids: locationIds } : {}),
  });

  const totals = (summaryQuery.data?.totals ?? {}) as FinanceRecord;
  const expiringDays = expiringWithinDays(totals);
  const monthlyRevenue = (summaryQuery.data?.monthly_revenue ?? []) as FinanceRecord[];
  const queues = (queuesQuery.data?.queues ?? {}) as Record<string, FinanceRecord[]>;

  // [label, value, link, help path (Στατιστικά only)]
  const kpis: Array<[string, string, string, string]> = [
    [i18n("activeMemberships0d117fb"), String(totals.active_memberships ?? 0), adminHref("/admin/finance", organizationSlug), "active_memberships"],
    [i18n("expiringWithinDays", { days: expiringDays }), String(totals.expiring_memberships ?? 0), adminHref("/admin/finance?tab=queues", organizationSlug), "expiring"],
    [analyticsMode ? i18n("paidRevenue64c34e5") : i18n("revenueMtd3ffc292"), money(uiLocale, totals.paid_revenue_cents), adminHref("/admin/metrics/finance", organizationSlug), "revenue"],
    [i18n("creditBalance471f025"), money(uiLocale, totals.credit_balance_cents), adminHref("/admin/finance", organizationSlug), "credit_balance"],
    [i18n("pendingInvoices12d9ca8"), money(uiLocale, totals.outstanding_invoice_balance_cents), adminHref("/admin/finance?tab=queues", organizationSlug), "pending_invoices"],
    [i18n("overdueInvoices747a2d8"), money(uiLocale, totals.overdue_invoice_balance_cents), adminHref("/admin/finance?tab=queues", organizationSlug), "overdue_invoices"],
    [i18n("renewalRatef4370c2"), percent(totals.renewal_conversion_percent), adminHref("/admin/metrics/finance", organizationSlug), "renewal_rate"],
    [i18n("invoiceCreditOffsets9fc1210"), money(uiLocale, totals.invoice_credit_offset_cents), adminHref("/admin/metrics/finance", organizationSlug), "credit_offsets"],
  ];
  const widgetHelp = (name: string, label: string) =>
    analyticsMode ? <MetricHelp label={label} path={`widgets.finance.${name}`} values={{ days: expiringDays }} /> : null;

  const loading = summaryQuery.isLoading;

  return (
    <main className="min-h-screen px-4 py-8 sm:px-6 md:px-10 md:py-14" style={{ background: "var(--bg)" }}>
      <div className="mx-auto max-w-6xl space-y-8">

        {/* Hero */}
        <PageHeader
          title={analyticsMode ? i18n("financeAnalytics107dfa1") : i18n("membershipRevenueOverview8e92aee")}
          actions={
            <>
              {analyticsMode ? null : <BranchFilterControl filter={branchFilter} />}
              <Link href={adminHref("/admin/finance", organizationSlug)} className={pageHeaderActionClass} style={{ background: "var(--text)", color: "var(--bg)" }}>
                {i18n("openFinanceOperationscffd9ab")}
              </Link>
              <BackLink href={adminHref(analyticsMode ? "/admin/metrics" : "/admin", organizationSlug)} className={pageHeaderActionClass} style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text-soft)" }}>
                {analyticsMode ? i18n("analyticsMarketing0ecf7f0") : i18n("dashboard79e4071")}
              </BackLink>
            </>
          }
        />

        {analyticsMode ? (
          <>
            <AnalyticsFilterBar
              filter={analyticsFilter.filter}
              onChange={analyticsFilter.setFilter}
              dimensions={FINANCE_DIMENSIONS}
              days={analyticsFilter.days}
              today={analyticsFilter.today}
              page="finance"
            />
            <KpiSections payload={summaryQuery.data} prefixes={["finance."]} directory={directory} />
          </>
        ) : null}

        {/* KPIs */}
        <section className={analyticsMode ? "grid grid-cols-2 gap-3 md:grid-cols-4" : "grid gap-4 md:grid-cols-4"}>
          {kpis.map(([label, value, href, help]) =>
            analyticsMode ? (
              <article key={label} className="min-w-0 rounded-2xl p-4" style={{ background: "var(--panel)", border: "1px solid var(--border)" }}>
                <div className="flex min-w-0 items-center gap-1.5">
                  <p className="min-w-0 truncate text-xs font-bold uppercase tracking-[0.14em]" style={{ color: "var(--muted)" }} title={label}>{label}</p>
                  {widgetHelp(help, label)}
                </div>
                <FitFigure fitText={loading ? "…" : value} className="mt-2 font-black" style={{ color: "var(--text)" }}>
                  <Link href={href} className="underline-offset-4 hover:underline">{loading ? "…" : value}</Link>
                </FitFigure>
              </article>
            ) : (
              <Link key={label} href={href} className="min-w-0 rounded-[1.9rem] p-5 transition-transform hover:-translate-y-0.5" style={{ background: "var(--panel)", border: "1px solid var(--border)" }}>
                <p className="text-xs font-semibold uppercase tracking-[0.22em]" style={{ color: "var(--dim)" }}>{label}</p>
                <FitFigure className="mt-3 font-semibold tracking-tight" style={{ color: "var(--text)" }}>
                  {loading ? "…" : value}
                </FitFigure>
              </Link>
            ),
          )}
        </section>

        <BranchSplits
          rows={summaryQuery.data?.branches as BranchSplit[] | undefined}
          columns={[
            { key: "active_memberships", label: i18n("activeMemberships0d117fb") },
            { key: "paid_revenue_cents", label: i18n("revenueMtd3ffc292"), format: (value) => money(uiLocale, value) },
            { key: "outstanding_invoice_balance_cents", label: i18n("pendingInvoices12d9ca8"), format: (value) => money(uiLocale, value) },
          ]}
        />

        <RevenueStreamsCard summary={summaryQuery.data} locationIds={locationIds} helpPath={analyticsMode ? "widgets.finance.revenue_streams" : undefined} />

        {/* Chart */}
        <section className="rounded-[2.2rem] p-6" style={{ background: "var(--panel)", border: "1px solid var(--border)" }}>
          <p className="text-sm font-semibold uppercase tracking-[0.24em]" style={{ color: "var(--dim)" }}>{i18n("monthlyRevenue93e061c")}</p>
          <div className="mt-2 flex min-w-0 items-center gap-2">
            <h2 className="min-w-0 text-xl font-semibold tracking-tight" style={{ color: "var(--text)" }}>{i18n("paidVsPending81799fc")}</h2>
            {widgetHelp("monthly_revenue", i18n("paidVsPending81799fc"))}
          </div>
          <div className="mt-6 h-64 w-full">
            <ResponsiveContainer width="100%" height="100%" initialDimension={CHART_FIRST_SIZE}>
              <LineChart data={monthlyRevenue}>
                <CartesianGrid stroke="var(--border)" vertical={false} />
                <XAxis
                  dataKey="period_start"
                  tickFormatter={(v) => String(v).slice(0, 7)}
                  stroke="var(--dim)"
                  tick={{ fill: "var(--dim)", fontSize: 11 }}
                />
                <YAxis
                  tickFormatter={(v) => "€" + (Number(v) / 100)}
                  stroke="var(--dim)"
                  tick={{ fill: "var(--dim)", fontSize: 11 }}
                />
                <Tooltip
                  contentStyle={{ background: "var(--panel)", border: "1px solid var(--border)", borderRadius: "1rem" }}
                  labelStyle={{ color: "var(--muted)" }}
                  itemStyle={{ color: "var(--text)" }}
                  labelFormatter={(v) => String(v).slice(0, 7)}
                  formatter={(v) => money(uiLocale, v)}
                />
                <Line dataKey="paid_revenue_cents" name="Paid" stroke="var(--primary)" strokeWidth={2.5} dot={false} />
                <Line dataKey="pending_revenue_cents" name="Pending" stroke="var(--dim)" strokeWidth={1.5} strokeDasharray="5 4" dot={false} />
              </LineChart>
            </ResponsiveContainer>
          </div>
        </section>

        {/* Queue panels 2x2 */}
        <section className="grid gap-6 md:grid-cols-2">
          <QueuePanel
            title={i18n("expiringWithinDays", { days: expiringDays })}
            help={widgetHelp("expiring_soon", i18n("expiringWithinDays", { days: expiringDays }))}
            href={adminHref("/admin/finance?tab=queues", organizationSlug)}
            rows={queues.expiring_memberships ?? []}
            renderRow={(row) => (
              <>
                <span style={{ color: "var(--text)" }}>{field(row, "nickname", field(row, "user_id"))}</span>
                <span style={{ color: "var(--muted)" }}>{dateText(row.expires_on)}</span>
              </>
            )}
          />
          <QueuePanel
            title={i18n("overdueInvoices739b616")}
            help={widgetHelp("overdue_list", i18n("overdueInvoices739b616"))}
            href={adminHref("/admin/finance?tab=queues", organizationSlug)}
            rows={queues.overdue_invoices ?? []}
            renderRow={(row) => (
              <>
                <span style={{ color: "var(--text)" }}>{field(row, "invoice_number")}</span>
                <span style={{ color: "var(--primary-strong)" }}>
                  {money(uiLocale, row.balance_due_cents)} · {i18n("dayCount", { count: daysOverdue(row.due_date as string) })}
                </span>
              </>
            )}
          />
          <QueuePanel
            title={i18n("pendingPayments9126c11")}
            help={widgetHelp("pending_payments", i18n("pendingPayments9126c11"))}
            href={adminHref("/admin/finance?tab=queues", organizationSlug)}
            rows={queues.pending_payments ?? []}
            renderRow={(row) => (
              <>
                <span style={{ color: "var(--text)" }}>{field(row, "nickname", field(row, "membership_id"))}</span>
                <span style={{ color: "var(--muted)" }}>{money(uiLocale, row.amount_cents)}</span>
              </>
            )}
          />
          {/* ADR-470: rewards only with a referral programme, or while some are still owed. */}
          {features.shows("referrals", (queues.pending_referral_rewards ?? []).length) ? (
          <QueuePanel
            title={i18n("pendingRewardse6d6885")}
            help={widgetHelp("pending_rewards", i18n("pendingRewardse6d6885"))}
            href={adminHref("/admin/marketing/referrals", organizationSlug)}
            rows={queues.pending_referral_rewards ?? []}
            renderRow={(row) => (
              <>
                <span style={{ color: "var(--text)" }}>{field(row, "nickname", field(row, "recipient_user_id"))}</span>
                <span style={{ color: "var(--muted)" }}><SemanticLabel value={field(row, "reward_type")} /> · {field(row, "reward_value")}</span>
              </>
            )}
          />
          ) : null}
        </section>

      </div>
    </main>
  );
}

function QueuePanel({
  title,
  help,
  href,
  rows,
  renderRow,
}: {
  title: string;
  help?: React.ReactNode;
  href: string;
  rows: FinanceRecord[];
  renderRow: (row: FinanceRecord) => React.ReactNode;
}) {
  const i18n = useUiTranslations();
  return (
    <div className="rounded-[2rem] overflow-hidden" style={{ background: "var(--panel)", border: "1px solid var(--border)" }}>
      <div
        className="sticky top-0 z-10 flex items-center justify-between gap-4 px-5 py-4"
        style={{ background: "var(--panel)", borderBottom: "1px solid var(--border)" }}
      >
        <div className="flex min-w-0 items-center gap-2">
          <p className="min-w-0 truncate text-sm font-semibold uppercase tracking-[0.22em]" style={{ color: "var(--dim)" }}>{title}</p>
          {help}
        </div>
        <Link
          href={href}
          className="text-xs font-semibold"
          style={{ color: "var(--primary)" }}
        >
          {i18n("financeOps623df71")}
        </Link>
      </div>
      <div style={{ maxHeight: "18rem", overflowY: "auto" }}>
        {rows.length === 0 ? (
          <p className="px-5 py-4 text-sm" style={{ color: "var(--dim)" }}>{i18n("noItems83d7e52")}</p>
        ) : (
          rows.map((row, i) => (
            <div
              key={field(row, "id", String(i))}
              className="flex items-center justify-between gap-4 px-5 py-3 text-sm"
              style={{ borderBottom: "1px solid var(--border)" }}
            >
              {renderRow(row)}
            </div>
          ))
        )}
      </div>
    </div>
  );
}
