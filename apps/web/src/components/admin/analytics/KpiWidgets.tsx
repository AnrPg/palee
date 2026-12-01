"use client";

import { useTranslations } from "next-intl";
import Link from "next/link";
import { useState, type ReactNode } from "react";

import { SemanticLabel } from "@/components/semantic-label";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { DELTA_COLOR, deltaTone, kpiKeys, readKpi, rowNumber, type Kpi, type KpiRow, type KpiUnit } from "@/lib/analytics-kpi";
import { useOrganizationTimeZone } from "@/lib/organization-slug";
import { dateKeyInZone } from "@/lib/zoned-time";

import { MetricHelp, type HelpContent } from "./MetricHelp";
import type { AnalyticsDirectory } from "./use-analytics-directory";
import { FitFigure } from "@/components/ui/FitFigure";

/** Midday of a gym-local day parsed as UTC midnight, so formatting never slips a day. */
export const NOON_MS = 12 * 60 * 60 * 1000;

/** The registry key as a message path: `metrics.training.no_show_rate`. */
export const metricPath = (key: string) => `metrics.${key}`;

export function useKpiFormat() {
  const locale = useUiLocale();
  const t = useTranslations("StaffAnalytics");
  const decimal = (value: number, digits = 1, sign = false) =>
    new Intl.NumberFormat(locale, { maximumFractionDigits: digits, signDisplay: sign ? "exceptZero" : "auto" }).format(value);

  const value = (unit: KpiUnit, amount: number) => {
    switch (unit) {
      case "percent":
        return new Intl.NumberFormat(locale, { style: "percent", maximumFractionDigits: 1 }).format(amount / 100);
      case "cents":
        return new Intl.NumberFormat(locale, { style: "currency", currency: "EUR", maximumFractionDigits: 0 }).format(amount / 100);
      case "days":
        return t("kpi.days", { count: Math.round(amount * 10) / 10 });
      case "count":
        return decimal(amount, 1);
      default:
        return decimal(amount, 2);
    }
  };

  const delta = (unit: KpiUnit, amount: number) => {
    switch (unit) {
      case "percent":
        return t("kpi.points", { value: decimal(amount, 1, true) });
      case "cents":
        return new Intl.NumberFormat(locale, { style: "currency", currency: "EUR", maximumFractionDigits: 0, signDisplay: "exceptZero" }).format(amount / 100);
      case "days":
        return t("kpi.daysChange", { sign: amount > 0 ? "+" : "−", count: Math.round(Math.abs(amount) * 10) / 10 });
      default:
        return decimal(amount, 2, true);
    }
  };

  return { value, delta, decimal };
}

/** «από 4 Νοε»: the active reset baseline, as the gym's calendar day. */
export function useSinceLabel() {
  const t = useTranslations("StaffAnalytics");
  const locale = useUiLocale();
  const zone = useOrganizationTimeZone();
  return (since: string | null) => {
    if (!since || Number.isNaN(Date.parse(since))) return null;
    const day = dateKeyInZone(since, zone);
    const date = new Intl.DateTimeFormat(locale, { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(Date.parse(day) + NOON_MS));
    return t("kpi.since", { date });
  };
}

/** A widget's title line: the label (truncating), the reset date inline, and the «?». */
function WidgetLabel({
  label,
  since,
  help,
  as = "p",
}: {
  label: string;
  since: string | null;
  help: ReactNode;
  as?: "p" | "h3";
}) {
  const sinceLabel = useSinceLabel()(since);
  const Tag = as;
  return (
    <div className="flex min-w-0 items-center gap-1.5">
      <Tag
        className={
          as === "h3"
            ? "min-w-0 truncate text-base font-black"
            : "min-w-0 truncate text-xs font-bold uppercase tracking-[0.14em]"
        }
        style={{ color: as === "h3" ? "var(--text)" : "var(--muted)" }}
        title={sinceLabel ? `${label} · ${sinceLabel}` : label}
      >
        {label}
        {sinceLabel ? (
          <span className="ms-1.5 text-[11px] font-semibold normal-case tracking-normal" style={{ color: "var(--dim)" }} data-testid="metric-since">
            {sinceLabel}
          </span>
        ) : null}
      </Tag>
      {help}
    </div>
  );
}

/** «+1,2 μον.» in green or red (red when the change is the bad kind), or why there is none. */
export function KpiDelta({ kpi }: { kpi: Kpi }) {
  const t = useTranslations("StaffAnalytics");
  const format = useKpiFormat();
  if (kpi.suppressed) return <span style={{ color: "var(--muted)" }}>{t("kpi.suppressedReason")}</span>;
  if (kpi.delta === null) return <span style={{ color: "var(--muted)" }}>{t("kpi.noPrevious")}</span>;
  const tone = deltaTone(kpi.key, kpi.delta);
  return (
    <span data-tone={tone} style={{ color: DELTA_COLOR[tone] }}>
      {kpi.delta === 0 ? t("kpi.unchanged") : format.delta(kpi.unit, kpi.delta)}
      {kpi.previous !== null ? (
        <span className="ms-1" style={{ color: "var(--muted)" }}>
          {t("kpi.previous", { value: format.value(kpi.unit, kpi.previous) })}
        </span>
      ) : null}
    </span>
  );
}

/** The KPI's headline figure; a long one shrinks to fit its tile (FitFigure). */
export function KpiValue({ kpi, className = "font-black" }: { kpi: Kpi; className?: string }) {
  const t = useTranslations("StaffAnalytics");
  const format = useKpiFormat();
  const style = { color: "var(--text)" };
  if (kpi.suppressed || kpi.value === null) {
    const text = t("kpi.suppressed");
    return (
      <FitFigure fitText={text} className={className} style={style}>
        <span aria-label={kpi.suppressed ? t("kpi.suppressedReason") : t("kpi.noValue")}>{text}</span>
      </FitFigure>
    );
  }
  return <FitFigure className={className} style={style}>{format.value(kpi.unit, kpi.value)}</FitFigure>;
}

/** One KPI: value, change against the previous period, and its own infobox. */
export function KpiTile({ kpi }: { kpi: Kpi }) {
  const t = useTranslations("StaffAnalytics");
  const label = t(`${metricPath(kpi.key)}.label`);
  return (
    <article
      className="min-w-0 rounded-2xl p-4"
      style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
      data-testid={`kpi-${kpi.key}`}
    >
      <WidgetLabel label={label} since={kpi.since} help={<MetricHelp label={label} path={metricPath(kpi.key)} metricKey={kpi.key} />} />
      <KpiValue kpi={kpi} className="mt-2 font-black" />
      <p className="mt-1 text-xs tabular-nums">
        <KpiDelta kpi={kpi} />
      </p>
    </article>
  );
}

/** A plain tile for a figure outside the metric registry (it has no delta and no reset). */
export function PlainTile({
  label,
  value,
  detail,
  helpPath,
  content,
  href,
}: {
  label: string;
  value: string;
  detail?: string;
  helpPath?: string;
  content?: HelpContent;
  /** Where the figure is worked on; the value links there. */
  href?: string;
}) {
  return (
    <article className="min-w-0 rounded-2xl p-4" style={{ background: "var(--panel)", border: "1px solid var(--border)" }}>
      <WidgetLabel label={label} since={null} help={<MetricHelp label={label} path={helpPath} content={content} />} />
      <FitFigure fitText={value} className="mt-2 font-black" style={{ color: "var(--text)" }}>
        {href ? (
          <Link href={href} className="underline-offset-4 hover:underline">
            {value}
          </Link>
        ) : (
          value
        )}
      </FitFigure>
      {detail ? <p className="mt-1 text-xs" style={{ color: "var(--muted)" }}>{detail}</p> : null}
    </article>
  );
}

/** A card with a title line and its own infobox; the body is the caller's. */
export function WidgetCard({
  label,
  since = null,
  helpPath,
  content,
  metricKey,
  aside,
  children,
  testId,
}: {
  label: string;
  since?: string | null;
  helpPath?: string;
  content?: HelpContent;
  metricKey?: string;
  aside?: ReactNode;
  children: ReactNode;
  testId?: string;
}) {
  return (
    <article className="min-w-0 rounded-[1.6rem] p-5" style={{ background: "var(--panel)", border: "1px solid var(--border)" }} data-testid={testId}>
      <div className="mb-4 flex min-w-0 items-start justify-between gap-3">
        <WidgetLabel as="h3" label={label} since={since} help={<MetricHelp label={label} path={helpPath} content={content} metricKey={metricKey} />} />
        {aside}
      </div>
      {children}
    </article>
  );
}

export type BarRow = { id: string; label: ReactNode; value: number | null; text: string; suppressed?: boolean };

export function EmptyFacts() {
  const t = useTranslations("StaffAnalytics");
  return <p className="text-sm" style={{ color: "var(--muted)" }}>{t("kpi.noData")}</p>;
}

/** A labelled horizontal bar per row; a suppressed row shows «—» and no bar. */
export function BarList({ rows }: { rows: BarRow[] }) {
  const t = useTranslations("StaffAnalytics");
  if (rows.length === 0) return <EmptyFacts />;
  const max = Math.max(1, ...rows.map((row) => row.value ?? 0));
  return (
    <ul className="space-y-3">
      {rows.map((row) => {
        const width = row.value && row.value > 0 ? Math.max((row.value / max) * 100, 4) : 0;
        return (
          <li key={row.id}>
            <div className="flex min-w-0 items-center justify-between gap-3 text-sm">
              <span className="min-w-0 truncate" style={{ color: "var(--text-soft)" }}>{row.label}</span>
              <span className="shrink-0 font-bold tabular-nums" style={{ color: "var(--text)" }}>
                {row.suppressed ? <span title={t("kpi.suppressedReason")}>{t("kpi.suppressed")}</span> : row.text}
              </span>
            </div>
            <div className="mt-1.5 h-2 rounded-full" style={{ background: "var(--panel-muted)" }}>
              {width > 0 ? <div className="h-2 rounded-full" style={{ width: `${width}%`, background: "var(--primary)" }} /> : null}
            </div>
          </li>
        );
      })}
    </ul>
  );
}

/** Columns for an ordered breakdown (hours, weekdays), each with its value in its name. */
export function ColumnChart({ rows, ariaLabel }: { rows: BarRow[]; ariaLabel: string }) {
  if (rows.length === 0) return <EmptyFacts />;
  const max = Math.max(1, ...rows.map((row) => row.value ?? 0));
  return (
    <ol aria-label={ariaLabel} className="flex h-36 items-end gap-1">
      {rows.map((row) => (
        <li key={row.id} className="flex h-full min-w-0 flex-1 flex-col items-center justify-end gap-1" aria-label={`${typeof row.label === "string" ? row.label : row.id}: ${row.text}`}>
          <span aria-hidden="true" className="text-[10px] tabular-nums" style={{ color: "var(--dim)" }}>{row.suppressed ? "—" : row.text}</span>
          <span
            aria-hidden="true"
            className="w-full rounded-t-md"
            style={{ height: `${row.value ? Math.max((row.value / max) * 100, 3) : 0}%`, background: "var(--primary)" }}
          />
          <span aria-hidden="true" className="max-w-full truncate text-[10px] tabular-nums" style={{ color: "var(--muted)" }}>{row.label}</span>
        </li>
      ))}
    </ol>
  );
}

/**
 * The rows of a breakdown metric as bars, with the labels and numbers each
 * one needs (coach names, weekdays, package names, opt-in buckets).
 */
export function useBreakdownRows(directory: AnalyticsDirectory) {
  const t = useTranslations("StaffAnalytics");
  const locale = useUiLocale();
  const format = useKpiFormat();
  const count = (value: number) => format.decimal(value, 0);

  const coach = (row: KpiRow) =>
    (typeof row.key === "string" && directory.staffName.get(row.key)) || t("kpi.unknownCoach");

  return (kpi: Kpi): BarRow[] => {
    const id = (row: KpiRow, index: number) => String(row.key ?? index);
    switch (kpi.key) {
      case "training.attendance_by_hour":
        return kpi.rows
          .filter((row) => typeof row.key === "number")
          .sort((a, b) => Number(a.key) - Number(b.key))
          .map((row, index) => ({
            id: id(row, index),
            label: `${String(row.key).padStart(2, "0")}:00`,
            value: rowNumber(row, "count"),
            text: count(rowNumber(row, "count") ?? 0),
            suppressed: row.suppressed,
          }));
      case "training.attendance_by_weekday": {
        const weekday = new Intl.DateTimeFormat(locale, { weekday: "short", timeZone: "UTC" });
        return [1, 2, 3, 4, 5, 6, 7].map((day) => {
          const row = kpi.rows.find((item) => Number(item.key) === day);
          const value = row ? rowNumber(row, "count") ?? 0 : 0;
          return {
            id: String(day),
            // 2024-01-01 was a Monday (ISO weekday 1).
            label: weekday.format(new Date(Date.UTC(2024, 0, day))),
            value,
            text: count(value),
            suppressed: row?.suppressed,
          };
        });
      }
      case "coaching.classes_per_coach":
        return kpi.rows.map((row, index) => ({
          id: id(row, index),
          label: coach(row),
          value: rowNumber(row, "attendances"),
          text: t("kpi.classesAttendances", { classes: rowNumber(row, "classes") ?? 0, attendances: rowNumber(row, "attendances") ?? 0 }),
          suppressed: row.suppressed,
        }));
      case "coaching.athletes_per_coach":
        return kpi.rows.map((row, index) => ({
          id: id(row, index),
          label: coach(row),
          value: rowNumber(row, "athletes"),
          text: t("kpi.athletes", { count: rowNumber(row, "athletes") ?? 0 }),
          suppressed: row.suppressed,
        }));
      case "coaching.review_rating_per_coach":
        return kpi.rows.map((row, index) => ({
          id: id(row, index),
          label: coach(row),
          value: rowNumber(row, "rating"),
          text: t("kpi.rating", { rating: format.decimal(rowNumber(row, "rating") ?? 0, 1), count: rowNumber(row, "count") ?? 0 }),
          suppressed: row.suppressed,
        }));
      case "health.top_body_areas":
        return kpi.rows.map((row, index) => ({
          id: id(row, index),
          label: <SemanticLabel value={row.key} />,
          value: rowNumber(row, "count"),
          text: count(rowNumber(row, "count") ?? 0),
          suppressed: row.suppressed,
        }));
      case "finance.revenue_per_package":
        return kpi.rows.map((row, index) => ({
          id: id(row, index),
          label:
            row.key === "none"
              ? t("kpi.noPackage")
              : (typeof row.key === "string" && directory.packageNameByCode.get(row.key)) || String(row.key ?? ""),
          value: rowNumber(row, "cents"),
          text: format.value("cents", rowNumber(row, "cents") ?? 0),
          suppressed: row.suppressed,
        }));
      case "demographics.age_bands":
      case "demographics.genders": {
        const dimension = kpi.key === "demographics.age_bands" ? "age_bands" : "genders";
        return kpi.rows.map((row, index) => ({
          id: id(row, index),
          label: t.has(["values", dimension, row.key].join(".")) ? t(["values", dimension, row.key].join(".")) : String(row.key ?? ""),
          value: rowNumber(row, "people"),
          text: t("kpi.people", { count: rowNumber(row, "people") ?? 0 }),
          suppressed: row.suppressed,
        }));
      }
      default:
        return kpi.rows.map((row, index) => ({
          id: id(row, index),
          label: <SemanticLabel value={row.key} />,
          value: rowNumber(row, "count"),
          text: count(rowNumber(row, "count") ?? 0),
          suppressed: row.suppressed,
        }));
    }
  };
}

/**
 * A breakdown metric in one card: its headline figure (when it has one,
 * e.g. the average rating) with the change, then its rows.
 */
export function BreakdownCard({ kpi, directory, headline = false, columns = false }: { kpi: Kpi; directory: AnalyticsDirectory; headline?: boolean; columns?: boolean }) {
  const t = useTranslations("StaffAnalytics");
  const rowsOf = useBreakdownRows(directory);
  const label = t(`${metricPath(kpi.key)}.label`);
  // ADR-930 (ANR 2026-12-01): retired packages are left out of the chart
  // unless staff ask for them with «Δείξε και τα αποσυρμένα».
  const [showRetired, setShowRetired] = useState(false);
  const perPackage = kpi.key === "finance.revenue_per_package";
  const retiredRow = (row: KpiRow) => perPackage && typeof row.key === "string" && directory.retiredPackageCodes.has(row.key);
  const hasRetired = perPackage && kpi.rows.some(retiredRow);
  const rows = hasRetired && !showRetired ? rowsOf({ ...kpi, rows: kpi.rows.filter((row) => !retiredRow(row)) }) : rowsOf(kpi);
  const aside = hasRetired ? (
    <button
      type="button"
      aria-pressed={showRetired}
      onClick={() => setShowRetired((value) => !value)}
      className="min-h-9 shrink-0 rounded-full px-3 text-xs font-semibold"
      style={showRetired ? { background: "var(--text)", color: "var(--bg)" } : { border: "1px solid var(--border)", color: "var(--text-soft)" }}
      data-testid="kpi-show-retired-packages"
    >
      {t("filters.showRetired")}
    </button>
  ) : null;
  return (
    <WidgetCard label={label} since={kpi.since} helpPath={metricPath(kpi.key)} metricKey={kpi.key} testId={`kpi-${kpi.key}`} aside={aside}>
      {headline ? (
        <div className="mb-4">
          <KpiValue kpi={kpi} />
          <p className="mt-1 text-xs tabular-nums">
            <KpiDelta kpi={kpi} />
          </p>
        </div>
      ) : null}
      {kpi.suppressed ? (
        <p className="text-sm" style={{ color: "var(--muted)" }}>{t("kpi.suppressedReason")}</p>
      ) : columns ? (
        <ColumnChart rows={rows} ariaLabel={label} />
      ) : (
        <BarList rows={rows} />
      )}
    </WidgetCard>
  );
}

const COLUMN_CHARTS = new Set(["training.attendance_by_hour", "training.attendance_by_weekday"]);
/** Breakdowns whose value is a figure of its own (an average), shown above the rows. */
const HEADLINE = new Set(["coaching.athletes_per_coach", "coaching.review_rating_per_coach"]);
/** The calm default (ANR 2026-11-04): this many key tiles first, the rest below. */
export const KEY_TILES = 6;

/**
 * Every KPI of the payload whose key starts with one of `prefixes`: the
 * first figures as tiles, then the remaining tiles and the breakdowns.
 * `exclude` leaves out the keys a page shows in its own widget.
 */
export function KpiSections({
  payload,
  prefixes,
  exclude = [],
  directory,
}: {
  payload: unknown;
  prefixes: readonly string[];
  exclude?: readonly string[];
  directory: AnalyticsDirectory;
}) {
  const kpis = kpiKeys(payload)
    .filter((key) => prefixes.some((prefix) => key.startsWith(prefix)) && !exclude.includes(key))
    .map((key) => readKpi(payload, key));
  const tiles = kpis.filter((kpi) => kpi.unit !== "rows");
  const breakdowns = kpis.filter((kpi) => kpi.unit === "rows");
  const first = tiles.slice(0, KEY_TILES);
  const rest = tiles.slice(KEY_TILES);

  return (
    <>
      {first.length > 0 ? (
        <section className="grid grid-cols-2 gap-3 lg:grid-cols-3" data-testid="kpi-key-tiles">
          {first.map((kpi) => (
            <KpiTile key={kpi.key} kpi={kpi} />
          ))}
        </section>
      ) : null}
      {rest.length > 0 || breakdowns.length > 0 ? (
        <section className="grid gap-4 lg:grid-cols-2">
          {rest.length > 0 ? (
            <div className="grid grid-cols-2 gap-3 lg:col-span-2 lg:grid-cols-3">
              {rest.map((kpi) => (
                <KpiTile key={kpi.key} kpi={kpi} />
              ))}
            </div>
          ) : null}
          {breakdowns.map((kpi) => (
            <BreakdownCard
              key={kpi.key}
              kpi={kpi}
              directory={directory}
              headline={HEADLINE.has(kpi.key)}
              columns={COLUMN_CHARTS.has(kpi.key)}
            />
          ))}
        </section>
      ) : null}
    </>
  );
}
