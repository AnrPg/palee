"use client";

/**
 * ADR-770 (ANR's pick 1A): after «Αποθήκευση αλλαγών», when the package has
 * holders and a change would reach them, staff choose «Και στα ενεργά μέλη»
 * or «Μόνο στις νέες αγορές». Nothing is chosen in advance. Each change
 * says when it reaches a holder; the holders can be left out one by one.
 */
import { useTranslations } from "next-intl";
import { useRouter, useSearchParams } from "next/navigation";
import { useState } from "react";

import type { FinanceRecord, PackageTermsPreview, TermChange, TermsChoice, TermTiming } from "@/api/finance";
import { RemovePackageDialog } from "@/components/admin/finance/shared/RemovePackageDialog";
import { Select } from "@/components/ui/Select";
import { typeLabelKey } from "./package-catalog";
import { replacementCandidates } from "./package-availability";
import { formatDate } from "@/components/finance/MembershipEntitlement";
import { termLabel, termValue } from "@/components/finance/package-terms";
import { Dialog } from "@/components/ui/Dialog";
import type { UiTranslator } from "@/i18n/presentation";
import { useUiTranslations } from "@/i18n/ui";
import { useUiLocale } from "@/i18n/use-ui-locale";

const TIMING_STYLE: Record<TermTiming, { background: string; color: string }> = {
  now: { background: "color-mix(in srgb, var(--success) 16%, var(--panel))", color: "var(--success)" },
  next_period: { background: "color-mix(in srgb, var(--warning) 16%, var(--panel))", color: "var(--warning)" },
  never: { background: "var(--border)", color: "var(--dim)" },
  purchase_only: { background: "var(--border)", color: "var(--dim)" },
};

export function PackageTermsApplySheet({
  preview,
  classTypeNames,
  saving,
  error,
  onCancel,
  onConfirm,
  onMoved,
  packages = [],
  packageId = "",
}: {
  preview: PackageTermsPreview;
  /** ADR-930: after a member who cannot follow a type change was moved. */
  onMoved?: () => Promise<unknown>;
  packages?: FinanceRecord[];
  packageId?: string;
  classTypeNames?: Map<string, string>;
  saving: boolean;
  error?: React.ReactNode;
  onCancel: () => void;
  onConfirm: (choice: TermsChoice) => void;
}) {
  const actions = useTranslations("PackageActions");
  const router = useRouter();
  const searchParams = useSearchParams();
  const typeChange = preview.type_change ?? null;
  const typeHolders = typeChange?.holders ?? [];
  const switching = typeHolders.filter((holder) => holder.outcome === "switch").length;
  const keeping = typeHolders.filter((holder) => holder.outcome === "keeps").length;
  const [moved, setMoved] = useState<Set<string>>(new Set());
  const stranded = typeHolders.filter((holder) => holder.outcome === "needs_base" && !moved.has(holder.subscription_id));
  const candidates = replacementCandidates(packages, packageId);
  const [moveTo, setMoveTo] = useState("");
  const [queue, setQueue] = useState<string[]>([]);
  const target = candidates.find((candidate) => String(candidate.id) === moveTo);
  const nameOf = (subscriptionId: string) => preview.holders.find((holder) => holder.subscription_id === subscriptionId)?.nickname ?? "—";
  const moving = queue[0] ? typeHolders.find((holder) => holder.subscription_id === queue[0]) : undefined;

  function openMember(userId: string) {
    const params = new URLSearchParams(searchParams.toString());
    params.delete("package");
    params.set("tab", "members");
    params.set("member", userId);
    setQueue([]);
    router.replace(`?${params.toString()}`, { scroll: false });
  }

  const t = useUiTranslations() as unknown as UiTranslator;
  const locale = useUiLocale();
  const [applyTo, setApplyTo] = useState<TermsChoice["apply_to"] | null>(null);
  const [excluded, setExcluded] = useState<Set<string>>(new Set());
  const [showMembers, setShowMembers] = useState(false);
  const count = preview.holders_count;

  function toggle(subscriptionId: string) {
    setExcluded((previous) => {
      const next = new Set(previous);
      if (next.has(subscriptionId)) next.delete(subscriptionId);
      else next.add(subscriptionId);
      return next;
    });
  }

  function confirm() {
    if (!applyTo) return;
    onConfirm({ apply_to: applyTo, excluded_subscription_ids: applyTo === "active" ? [...excluded] : [] });
  }

  return (
    <Dialog
      onClose={onCancel}
      title={t("pkgTermsSheetTitle", { count })}
      titleId="package-terms-apply-title"
      size="lg"
      variant="sheet"
      footer={
        <div className="flex w-full flex-wrap items-center gap-3">
          <button
            type="button"
            className="rounded-full px-5 py-2 text-sm font-semibold disabled:opacity-40"
            style={{ background: "var(--text)", color: "var(--bg)" }}
            disabled={!applyTo || saving}
            onClick={confirm}
            data-testid="package-terms-save"
          >
            {saving ? t("checking820d600") : t("pkgTermsSave")}
          </button>
          <button
            type="button"
            className="rounded-full px-5 py-2 text-sm font-semibold"
            style={{ background: "var(--border)", color: "var(--text-soft)" }}
            onClick={onCancel}
          >
            {t("pkgCancel")}
          </button>
          {!applyTo ? <span className="text-xs" style={{ color: "var(--dim)" }}>{t("pkgTermsPick")}</span> : null}
        </div>
      }
    >
      <div className="flex flex-col gap-3">
        <p className="text-sm" style={{ color: "var(--text-soft)" }}>{t("pkgTermsSheetLead")}</p>

        <div role="radiogroup" aria-labelledby="package-terms-apply-title" className="flex flex-col gap-3">
          <Option
            checked={applyTo === "active"}
            onSelect={() => setApplyTo("active")}
            title={t("pkgTermsApplyActive")}
            hint={t("pkgTermsApplyActiveHint")}
            testId="package-terms-active"
          />
          {preview.changes.length > 0 ? (
            <ul className="flex flex-col rounded-[1rem] px-3" style={{ background: "var(--panel)", border: "1px solid var(--border)" }}>
              {preview.changes.map((change) => (
                <ChangeRow key={change.key} t={t} locale={locale} change={change} names={classTypeNames} earliest={preview.earliest_next_on} />
              ))}
            </ul>
          ) : null}
          {typeChange ? (
            <div className="flex flex-col gap-1 rounded-[1rem] px-3 py-2 text-sm" style={{ background: "var(--panel)", border: "1px solid var(--border)" }} data-testid="package-type-change-summary">
              <span className="font-semibold" style={{ color: "var(--text)" }}>
                {actions("typeChangeLine", { from: t(typeLabelKey(typeChange.from)), to: t(typeLabelKey(typeChange.to)) })}
              </span>
              {switching > 0 ? <span style={{ color: "var(--text-soft)" }}>{actions("typeSwitch", { count: switching })}</span> : null}
              {keeping > 0 ? <span style={{ color: "var(--dim)" }}>{actions("typeKeeps", { count: keeping })}</span> : null}
            </div>
          ) : null}
          <Option
            checked={applyTo === "new_only"}
            onSelect={() => setApplyTo("new_only")}
            title={t("pkgTermsNewOnly")}
            hint={t("pkgTermsNewOnlyHint", { count })}
            testId="package-terms-new-only"
          />
        </div>

        <button
          type="button"
          className="self-start text-sm font-semibold"
          style={{ color: "var(--primary)", minHeight: 44 }}
          aria-expanded={showMembers}
          onClick={() => setShowMembers((value) => !value)}
        >
          {t("pkgTermsMembersLink", { count })}
          {excluded.size > 0 ? ` · ${t("pkgTermsExcluded", { count: excluded.size })}` : ""}
        </button>

        {applyTo === "active" && stranded.length > 0 ? (
          <div className="flex flex-col gap-2 rounded-[1rem] px-3 py-3" style={{ border: "1px solid var(--warning)" }} data-testid="package-type-needs-base">
            <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>{actions("needsBaseTitle", { count: stranded.length })}</p>
            <p className="text-xs" style={{ color: "var(--dim)" }}>{actions("needsBaseHint")}</p>
            {candidates.length > 0 ? (
              <label className="flex flex-col gap-1">
                <span className="text-xs font-semibold" style={{ color: "var(--text-soft)" }}>{actions("moveTo")}</span>
                <Select
                  className="min-h-11 w-full rounded-xl px-3 text-sm"
                  style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
                  value={moveTo}
                  onValueChange={setMoveTo}
                >
                  <option value="">{actions("pickPackage")}</option>
                  {candidates.map((candidate) => (
                    <option key={String(candidate.id)} value={String(candidate.id)}>{String(candidate.name ?? candidate.code ?? "")}</option>
                  ))}
                </Select>
              </label>
            ) : null}
            <ul className="flex flex-col">
              {stranded.map((holder) => (
                <li key={holder.subscription_id} className="flex items-center gap-3 py-1.5 text-sm" style={{ borderBottom: "1px solid var(--border)" }}>
                  <span className="min-w-0 flex-1 truncate font-semibold" style={{ color: "var(--text)" }}>{nameOf(holder.subscription_id)}</span>
                  {target ? (
                    <button
                      type="button"
                      className="min-h-10 shrink-0 rounded-full px-3 text-sm font-semibold"
                      style={{ color: "var(--primary)" }}
                      onClick={() => setQueue([holder.subscription_id])}
                      data-testid="package-type-move-one"
                    >
                      {actions("moveOne")}
                    </button>
                  ) : null}
                </li>
              ))}
            </ul>
            {target && stranded.length > 1 ? (
              <button
                type="button"
                className="min-h-10 self-start rounded-full px-4 text-sm font-semibold"
                style={{ background: "var(--border)", color: "var(--text)" }}
                onClick={() => setQueue(stranded.map((holder) => holder.subscription_id))}
                data-testid="package-type-move-all"
              >
                {actions("moveAll", { count: stranded.length })}
              </button>
            ) : null}
          </div>
        ) : null}

        {showMembers ? (
          <div className="flex flex-col gap-1" data-testid="package-terms-members">
            {applyTo === "active" ? <p className="text-xs" style={{ color: "var(--dim)" }}>{t("pkgTermsExcludeHint")}</p> : null}
            <ul className="flex flex-col">
              {preview.holders.map((holder) => (
                <li key={holder.subscription_id} className="flex items-center gap-3 py-2 text-sm" style={{ borderBottom: "1px solid var(--border)" }}>
                  {applyTo === "active" ? (
                    <input
                      type="checkbox"
                      className="h-5 w-5 shrink-0"
                      checked={!excluded.has(holder.subscription_id)}
                      onChange={() => toggle(holder.subscription_id)}
                      aria-label={holder.nickname ?? holder.user_id}
                    />
                  ) : null}
                  <span className="min-w-0 flex-1 truncate font-semibold" style={{ color: "var(--text)" }}>{holder.nickname ?? "—"}</span>
                  <span className="text-xs text-end" style={{ color: "var(--dim)" }}>
                    {[
                      holder.next_period_on ? t("pkgTermsMemberNext", { date: formatDate(locale, holder.next_period_on) }) : null,
                      ...holder.notes.map((note) => t(`pkgTermsNote_${note}`)),
                    ]
                      .filter(Boolean)
                      .join(" · ")}
                  </span>
                </li>
              ))}
            </ul>
          </div>
        ) : null}

        {error}
      </div>
      {moving && target ? (
        <RemovePackageDialog
          userId={moving.user_id}
          memberName={nameOf(moving.subscription_id)}
          subscriptionId={moving.subscription_id}
          replacement={{ id: String(target.id), name: String(target.name ?? target.code ?? "") }}
          onClose={() => setQueue([])}
          onOpenRefund={() => openMember(moving.user_id)}
          onRemoved={() => {
            setMoved((previous) => new Set(previous).add(moving.subscription_id));
            setQueue((previous) => previous.slice(1));
            void onMoved?.();
          }}
        />
      ) : null}
    </Dialog>
  );
}

function Option({
  checked,
  onSelect,
  title,
  hint,
  testId,
}: {
  checked: boolean;
  onSelect: () => void;
  title: string;
  hint: string;
  testId: string;
}) {
  return (
    <button
      type="button"
      role="radio"
      aria-checked={checked}
      onClick={onSelect}
      data-testid={testId}
      className="flex w-full items-center justify-between gap-3 rounded-[1rem] px-4 py-3 text-start"
      style={{
        background: "var(--panel)",
        border: `1px solid ${checked ? "var(--primary)" : "var(--border)"}`,
        boxShadow: checked ? "0 0 0 1px var(--primary)" : undefined,
        minHeight: 52,
      }}
    >
      <span className="min-w-0">
        <span className="block text-sm font-semibold" style={{ color: "var(--text)" }}>{title}</span>
        <span className="block text-xs" style={{ color: "var(--dim)" }}>{hint}</span>
      </span>
      <span aria-hidden className="text-base font-bold" style={{ color: "var(--primary)" }}>{checked ? "✓" : ""}</span>
    </button>
  );
}

function ChangeRow({
  t,
  locale,
  change,
  names,
  earliest,
}: {
  t: UiTranslator;
  locale: string;
  change: TermChange;
  names?: Map<string, string>;
  earliest: string | null;
}) {
  const style = TIMING_STYLE[change.timing];
  return (
    <li className="flex items-center gap-3 py-2" style={{ borderBottom: "1px solid var(--border)" }}>
      <span className="min-w-0 flex-1">
        <span className="block break-words text-sm font-semibold" style={{ color: "var(--text)" }}>
          {termLabel(t, change.key)}: {termValue(t, locale, change.key, change.from, names)} → {termValue(t, locale, change.key, change.to, names)}
        </span>
        {change.timing === "next_period" && earliest ? (
          <span className="block text-xs" style={{ color: "var(--dim)" }}>{t("pkgTermsNextHint", { date: formatDate(locale, earliest) })}</span>
        ) : null}
      </span>
      <span className="shrink-0 rounded-full px-2.5 py-0.5 text-xs font-bold" style={style}>
        {t(`pkgTermsTiming_${change.timing}`)}
      </span>
    </li>
  );
}
