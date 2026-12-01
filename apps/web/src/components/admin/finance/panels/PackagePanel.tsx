"use client";






import {useUiLocale} from "@/i18n/use-ui-locale";
import {useUiTranslations} from "@/i18n/ui";
import { localizeError } from "@/i18n/presentation";
import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";

import {
  fetchFinancePackage,
  previewFinancePackageTerms,
  updateFinancePackage,
  type FinanceRecord,
  type PackageTermsPreview,
  type TermsChoice,
} from "@/api/finance";
import { useSession } from "@/components/session-provider";
import { SidePanel } from "@/components/admin/finance/shared/SidePanel";
import { BasicsStep, IncludedStep } from "@/components/admin/finance/packages/PackageWizard";
import { AdvancedSettings, LockStrip, MemberPreview, PackageContractDetails, previewContext, useT } from "@/components/admin/finance/packages/package-ui";
import { usePackageAuthoring } from "@/components/admin/finance/packages/use-package-authoring";
import { SoldOnlineCard } from "@/components/admin/finance/packages/SoldOnlineCard";
import { FeaturedPackageCard, PackageAudienceRow } from "@/components/admin/finance/packages/PackageAudience";
import { PackageAvailabilityRow } from "@/components/admin/finance/packages/PackageAvailability";
import { useSelectedMembershipRole } from "@/lib/membership-role";
import { can } from "@/lib/role-navigation";
import { SoldOnlineBadge } from "@/components/admin/finance/packages/SoldOnlineBadge";
import { PackageTermsApplySheet } from "@/components/admin/finance/packages/PackageTermsApplySheet";
import { PackageDeleteDialog } from "@/components/admin/finance/packages/PackageDeleteDialog";
import { MoreMenu } from "@/components/ui/MoreMenu";
import { useTranslations } from "next-intl";
import {
  applyLocks,
  changedFields,
  changeType,
  draftFromPackage,
  draftIssues,
  findType,
  resetAll,
  selectableTypes,
  toPackageRequest,
  typeLabelKey,
  wizardSteps,
  type PackageDraft,
} from "@/components/admin/finance/packages/package-catalog";
import { ErrorNotice } from "@/components/ui/ErrorNotice";

function field(record: FinanceRecord | null | undefined, key: string, fallback = "") {
  const value = record?.[key];
  if (value === null || value === undefined) return fallback;
  return String(value);
}

function money(uiLocale: string, cents: unknown) {
  const amount = typeof cents === "number" ? cents : Number(cents ?? 0);
  return new Intl.NumberFormat(uiLocale, { style: "currency", currency: "EUR" }).format(amount / 100);
}

export function PackagePanel({
  packageId,
  packages,
  onClose,
  onDuplicate,
}: {
  packageId: string;
  packages: FinanceRecord[];
  onClose: () => void;
  onDuplicate: (draft: PackageDraft, copyOf: string) => void;
}) {
  const uiLocale = useUiLocale();
  const i18n = useUiTranslations();
  const t = useT();
  const actions = useTranslations("PackageActions");
  const { tokens } = useSession();
  const token = tokens?.access_token ?? "";
  const queryClient = useQueryClient();
  const { membership } = useSelectedMembershipRole();
  const canManage = can(membership, "manage_packages");

  const packageQuery = useQuery({
    queryKey: ["admin", "finance", "package", packageId],
    enabled: Boolean(token),
    queryFn: () => fetchFinancePackage(token, packageId),
  });

  const pkg = packageQuery.data?.package ?? null;
  const { catalog, classTypes, locations } = usePackageAuthoring(token);

  // Mockup 2A (ANR 2026-11-28): «Διαθέσιμο» lives at the top of the package,
  // outside editing, so editing never changes it.
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState<PackageDraft | null>(null);
  const [attempted, setAttempted] = useState(false);
  // ADR-770: «Ισχύει και για τα ενεργά μέλη;» after «Αποθήκευση αλλαγών».
  const [termsPreview, setTermsPreview] = useState<PackageTermsPreview | null>(null);
  // ADR-920: «Διαγραφή πακέτου…» and the type picker of «Επεξεργασία».
  const [deleting, setDeleting] = useState(false);
  const [pickingType, setPickingType] = useState(false);
  const [typeChanged, setTypeChanged] = useState<{ from: string; count: number } | null>(null);

  const type = catalog && draft ? findType(catalog, draft.packageType) : undefined;

  function startEdit() {
    if (!pkg || !catalog) return;
    setEditing(true);
    setDraft(draftFromPackage(catalog, pkg));
    setAttempted(false);
    setPickingType(false);
    setTypeChanged(null);
  }

  function cancelEdit() {
    setEditing(false);
    setDraft(null);
    setPickingType(false);
    setTypeChanged(null);
  }

  // ADR-920 (pick ε): the new type's suggestion where it differs, the rest kept.
  function pickType(typeKey: string) {
    if (!catalog || !draft || !pkg) return;
    setPickingType(false);
    const original = field(pkg, "package_type", "membership");
    const result = changeType(catalog, draft, typeKey);
    setDraft(result.draft);
    setTypeChanged(typeKey === original ? null : { from: original, count: result.changed.length });
  }

  function duplicate() {
    if (!catalog || !pkg) return;
    const copy = draftFromPackage(catalog, pkg);
    onDuplicate({ ...copy, name: t("pkgCopyName", { name: copy.name }) }, String(pkg.id));
  }

  const refreshAfterChange = () =>
    Promise.all([
      queryClient.invalidateQueries({ queryKey: ["admin", "finance", "packages"] }),
      queryClient.invalidateQueries({ queryKey: ["admin", "finance", "package", packageId] }),
      queryClient.invalidateQueries({ queryKey: ["admin", "finance", "members"] }),
    ]);

  function setField(key: string, value: unknown) {
    setDraft((previous) => {
      if (!previous || !catalog) return previous;
      const current = findType(catalog, previous.packageType);
      const fields = { ...previous.fields, [key]: value };
      return { ...previous, fields: current ? applyLocks(current, fields) : fields };
    });
  }

  const updateMutation = useMutation({
    mutationFn: (termsChoice?: TermsChoice) => {
      if (!editing || !draft || !catalog) throw new Error(i18n("noForm2807394"));
      return updateFinancePackage(token, packageId, {
        ...toPackageRequest(catalog, draft),
        ...(termsChoice ? { terms_choice: termsChoice } : {}),
      });
    },
    onSuccess: async () => {
      setEditing(false);
      setDraft(null);
      setTermsPreview(null);
      void queryClient.invalidateQueries({ queryKey: ["admin", "finance", "members"] });
      await queryClient.invalidateQueries({ queryKey: ["admin", "finance", "package", packageId] });
      await queryClient.invalidateQueries({ queryKey: ["admin", "finance", "packages"] });
    },
  });

  // ADR-770: what the save would do to the members who hold the package;
  // the sheet opens only when a change would reach them.
  const termsPreviewMutation = useMutation({
    mutationFn: () => {
      if (!editing || !draft || !catalog) throw new Error(i18n("noForm2807394"));
      return previewFinancePackageTerms(token, packageId, toPackageRequest(catalog, draft));
    },
    onSuccess: ({ preview }) => {
      if (preview?.needs_choice) setTermsPreview(preview);
      else updateMutation.mutate(undefined);
    },
  });

  function saveChanges() {
    setAttempted(true);
    if (draft && draftIssues(draft).length > 0) return;
    termsPreviewMutation.mutate();
  }

  return (
    <SidePanel
      title={pkg ? field(pkg, "name", field(pkg, "code")) : i18n("package7431e3d")}
      subtitle={i18n("membershipPackage4602237")}
      onClose={onClose}
      width="md:max-w-[680px]"
      footer={
        editing ? (
          <div className="flex gap-3">
            <button
              className="rounded-full px-5 py-2 text-sm font-semibold disabled:opacity-50"
              style={{ background: "var(--text)", color: "var(--bg)" }}
              disabled={updateMutation.isPending || termsPreviewMutation.isPending}
              onClick={saveChanges}
              type="button"
            >
              {updateMutation.isPending || termsPreviewMutation.isPending ? i18n("checking820d600") : i18n("saveChanges179359b")}
            </button>
            <button
              className="rounded-full px-5 py-2 text-sm font-semibold"
              style={{ background: "var(--border)", color: "var(--text-soft)" }}
              onClick={cancelEdit}
              type="button"
            >
              {i18n("cancel77dfd21")}
            </button>
          </div>
        ) : null
      }
    >
      {packageQuery.isLoading ? (
        <p style={{ color: "var(--dim)" }}>{i18n("loading33ce417")}</p>
      ) : !pkg ? (
        <p style={{ color: "var(--primary-strong)" }}>{i18n("packageNotFound764673f")}</p>
      ) : (
        <div className="space-y-6">
          {/* Mockup 1A + 2A (ANR 2026-11-28): the two things staff change most, first. */}
          {/* ADR-920 (ANR 2026-12-01): one row of chips, then ✎ for edit, copy and delete. */}
          <div className="flex flex-wrap items-center gap-2" data-testid="package-top-controls">
            <PackageAvailabilityRow token={token} pkg={pkg} packages={packages} canManage={canManage} />
            <PackageAudienceRow token={token} pkg={pkg} canManage={canManage} />
            {canManage && !editing ? (
              <MoreMenu
                label={actions("menuLabel")}
                variant="lux"
                icon={<PencilIcon />}
                testId="package-actions"
                items={[
                  { label: i18n("editPackage77c0543"), onSelect: startEdit, disabled: !catalog, testId: "package-action-edit" },
                  { label: actions("copyAsNew"), onSelect: duplicate, disabled: !catalog, testId: "package-action-copy" },
                  { label: actions("deleteMenu"), onSelect: () => setDeleting(true), tone: "danger", testId: "package-action-delete" },
                ]}
              />
            ) : null}
          </div>
      {editing && draft && catalog && type ? (
        <div className="space-y-6">
          <p className="rounded-2xl px-4 py-3 text-sm" style={{ background: "color-mix(in srgb, var(--primary) 8%, transparent)", color: "var(--text-soft)" }}>
            {t("pkgEditSnapshotNotice")}
          </p>
          <div className="flex flex-col gap-2 rounded-2xl px-4 py-3" style={{ background: "var(--panel-muted)" }} data-testid="package-type-strip">
            <div className="flex items-center justify-between gap-3">
              <span className="text-sm font-semibold" style={{ color: "var(--text)" }}>{t("pkgStep_type")}: {t(typeLabelKey(draft.packageType))}</span>
              <button
                type="button"
                className="min-h-10 rounded-full px-3 text-sm font-semibold"
                style={{ color: "var(--primary)" }}
                aria-expanded={pickingType}
                onClick={() => setPickingType((value) => !value)}
                data-testid="package-type-change"
              >
                {actions("typeChange")}
              </button>
            </div>
            {pickingType ? (
              <div className="flex flex-wrap gap-2" role="radiogroup" aria-label={t("pkgStep_type")}>
                {selectableTypes(catalog).map((option) => (
                  <button
                    key={option.key}
                    type="button"
                    role="radio"
                    aria-checked={option.key === draft.packageType}
                    onClick={() => pickType(option.key)}
                    className="min-h-10 rounded-full px-3.5 text-sm font-semibold"
                    style={
                      option.key === draft.packageType
                        ? { background: "var(--text)", color: "var(--bg)" }
                        : { background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }
                    }
                    data-testid={`package-type-option-${option.key}`}
                  >
                    {t(typeLabelKey(option.key))}
                  </button>
                ))}
              </div>
            ) : null}
            {typeChanged ? (
              <p className="text-xs leading-5" style={{ color: "var(--text-soft)" }} data-testid="package-type-changed">
                {actions("typeChangedNote", { from: t(typeLabelKey(typeChanged.from)), count: typeChanged.count })}
              </p>
            ) : null}
          </div>
          <section className="space-y-4">
            <h3 className="text-base font-semibold" style={{ color: "var(--text)" }}>{t("pkgStep_basics")}</h3>
            <BasicsStep draft={draft} catalog={catalog} attempted={attempted} issues={draftIssues(draft)} onChange={(next) => setDraft({ ...next, fields: applyLocks(type, next.fields) })} packages={packages} locale={uiLocale} />
          </section>
          {wizardSteps(draft.packageType).includes("included") ? (
            <section className="space-y-4">
              <h3 className="text-base font-semibold" style={{ color: "var(--text)" }}>{t("pkgStep_included")}</h3>
              <IncludedStep draft={draft} catalog={catalog} attempted={attempted} issues={draftIssues(draft)} onField={setField} classTypes={classTypes} />
            </section>
          ) : null}
          <details className="rounded-2xl" style={{ border: "1px solid var(--border)" }}>
            <summary className="cursor-pointer px-4 py-3 text-sm font-semibold" style={{ color: "var(--text)" }}>
              ⚙ {t("pkgAdvancedSettings")}{changedFields(catalog, draft).length > 0 ? ` · ${changedFields(catalog, draft).length}` : ""}
            </summary>
            <div className="space-y-4 px-4 pb-4">
              <SoldOnlineCard token={token} pkg={pkg} />
              <FeaturedPackageCard token={token} pkg={pkg} />
              <AdvancedSettings
                catalog={catalog}
                type={type}
                draft={draft}
                context={{ classTypes, packages, locations }}
                changedCount={changedFields(catalog, draft).length}
                onFieldChange={setField}
                onResetAll={() => setDraft(resetAll(catalog, draft))}
              />
            </div>
          </details>
          <MemberPreview draft={draft} classTypes={classTypes} compact {...previewContext(catalog, draft, packages)} />
          {updateMutation.error instanceof Error && (
            <ErrorNotice>{localizeError(updateMutation.error, i18n)}</ErrorNotice>
          )}
          {termsPreviewMutation.error instanceof Error && (
            <ErrorNotice>{localizeError(termsPreviewMutation.error, i18n)}</ErrorNotice>
          )}
        </div>
      ) : (
        <div className="space-y-4">
          {catalog ? <MemberPreview draft={draftFromPackage(catalog, pkg)} classTypes={classTypes} {...previewContext(catalog, draftFromPackage(catalog, pkg), packages)} /> : null}
          <div className="grid gap-4 sm:grid-cols-2">
            <Stat label={t("pkgStep_type")} value={t(typeLabelKey(field(pkg, "package_type", "membership")))} />
            <Stat label={i18n("codeadac693")} value={field(pkg, "code")} />
            <Stat label={i18n("billingPeriodda59f5a")} value={t(`pkgBilling_${field(pkg, "billing_period", "monthly")}`)} />
            <Stat label={i18n("basePrice708f3d8")} value={money(uiLocale, pkg.base_price_cents)} />
            <Stat label={t("pkgAdvancedSettings")} value={Array.isArray(pkg.changed_fields) && pkg.changed_fields.length > 0 ? t("pkgChangesFromSuggested", { count: pkg.changed_fields.length }) : t("pkgNoChangesFromSuggested")} />
          </div>
          {/* ADR-271: «Πωλείται online» lives in the package's advanced settings. */}
          <details className="rounded-2xl" style={{ border: "1px solid var(--border)" }} data-testid="package-advanced">
            <summary className="flex cursor-pointer items-center gap-2 px-4 py-3 text-sm font-semibold" style={{ color: "var(--text)" }}>
              <span className="flex-1">⚙ {t("pkgAdvancedSettings")}</span>
              <SoldOnlineBadge pkg={pkg} />
            </summary>
            <div className="space-y-4 px-4 pb-4">
              <SoldOnlineCard token={token} pkg={pkg} />
              <FeaturedPackageCard token={token} pkg={pkg} />
            </div>
          </details>
          {catalog ? <PackageContractDetails catalog={catalog} draft={draftFromPackage(catalog, pkg)} packages={packages} /> : null}
          {Array.isArray(pkg.tags) && (pkg.tags as string[]).length > 0 && (
            <div>
              <p className="text-xs font-semibold uppercase tracking-[0.18em] mb-2" style={{ color: "var(--dim)" }}>{i18n("tags848eed0")}</p>
              <div className="flex flex-wrap gap-2">
                {(pkg.tags as string[]).map((tag) => (
                  <span key={tag} className="rounded-full px-3 py-1 text-xs font-semibold" style={{ background: "var(--border)", color: "var(--text-soft)" }}>{tag}</span>
                ))}
              </div>
            </div>
          )}
          {catalog && findType(catalog, field(pkg, "package_type", "membership")) ? (
            <div className="pt-6">
              <LockStrip type={findType(catalog, field(pkg, "package_type", "membership"))!} />
            </div>
          ) : null}
        </div>
      )}
        </div>
      )}
      {termsPreview ? (
        <PackageTermsApplySheet
          preview={termsPreview}
          classTypeNames={new Map(classTypes.map((classType) => [String(classType.id), String(classType.name)]))}
          saving={updateMutation.isPending}
          error={updateMutation.error ? <ErrorNotice>{localizeError(updateMutation.error, i18n)}</ErrorNotice> : null}
          onCancel={() => setTermsPreview(null)}
          onConfirm={(choice) => updateMutation.mutate(choice)}
          onMoved={refreshAfterChange}
          packages={packages}
          packageId={packageId}
        />
      ) : null}
      {deleting && pkg ? (
        <PackageDeleteDialog
          token={token}
          pkg={pkg}
          packages={packages}
          onClose={() => setDeleting(false)}
          onRetired={refreshAfterChange}
          onDeleted={async () => {
            queryClient.removeQueries({ queryKey: ["admin", "finance", "package", packageId] });
            await queryClient.invalidateQueries({ queryKey: ["admin", "finance", "packages"] });
            onClose();
          }}
        />
      ) : null}
    </SidePanel>
  );
}

function Stat({ label, value }: { label: string; value: React.ReactNode }) {
  return (
    <div>
      <p className="text-xs font-semibold uppercase tracking-[0.18em]" style={{ color: "var(--dim)" }}>{label}</p>
      <p className="mt-1 text-sm font-semibold" style={{ color: "var(--text)" }}>{value || "—"}</p>
    </div>
  );
}

/** ANR pick 2026-12-01: a thin, delicate ✎ (1.7 stroke). */
function PencilIcon() {
  return (
    <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" className="block">
      <path d="M4.5 19.5l.9-3.7L15.9 5.3a1.9 1.9 0 0 1 2.7 0l.1.1a1.9 1.9 0 0 1 0 2.7L8.2 18.6z" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinejoin="round" strokeLinecap="round" />
      <path d="M14 7.2l2.8 2.8" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" />
    </svg>
  );
}
