"use client";

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";
import { useState } from "react";

import { fetchFinanceMembers, retireFinancePackage, updateFinancePackage, type FinanceRecord } from "@/api/finance";
import { RoleLabel } from "@/components/semantic-label";
import { Dialog } from "@/components/ui/Dialog";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { Select } from "@/components/ui/Select";
import { localizeError } from "@/i18n/presentation";
import { useUiTranslations } from "@/i18n/ui";

import { holdersByRole, isAvailable, replacementCandidates } from "./package-availability";

/**
 * Mockup 2A (ANR 2026-11-28): «Διαθέσιμο» is a switch at the top of the
 * package, outside «Επεξεργασία». Withdrawing asks first and, when members
 * hold the package, moves them to another package in the same dialog (the
 * server retires and reassigns in one transaction). Turning it back on is
 * immediate. Staff without «Πακέτα» see the state only.
 */
export function PackageAvailabilityRow({
  token,
  pkg,
  packages,
  canManage,
}: {
  token: string;
  pkg: FinanceRecord;
  packages: FinanceRecord[];
  canManage: boolean;
}) {
  const t = useTranslations("PackageAvailability");
  const ui = useUiTranslations();
  const queryClient = useQueryClient();
  const packageId = String(pkg.id ?? "");
  const available = isAvailable(pkg);
  const [confirming, setConfirming] = useState(false);

  const refresh = () =>
    Promise.all([
      queryClient.invalidateQueries({ queryKey: ["admin", "finance", "package", packageId] }),
      queryClient.invalidateQueries({ queryKey: ["admin", "finance", "packages"] }),
      queryClient.invalidateQueries({ queryKey: ["admin", "finance", "members"] }),
    ]);

  const restore = useMutation({
    mutationFn: () => updateFinancePackage(token, packageId, { active: true }),
    onSuccess: refresh,
  });
  const pending = restore.isPending;
  const shown = pending ? true : available;

  // ADR-920 (ANR 2026-12-01): a compact chip in the package's top row, not
  // a block with a subtitle and a switch. Green while it sells.
  const chipStyle = shown
    ? { background: "color-mix(in srgb, var(--success) 14%, var(--panel))", border: "1px solid var(--success)", color: "var(--success)" }
    : { background: "var(--panel)", border: "1px solid var(--border)", color: "var(--dim)" };
  const label = shown ? t("available") : t("retired");
  const dot = <span aria-hidden="true" className="size-2.5 shrink-0 rounded-full" style={{ background: shown ? "var(--success)" : "var(--dim)" }} />;

  return (
    <>
      <span className="inline-flex" data-testid="package-availability-row" data-available={shown}>
        {canManage ? (
          <button
            type="button"
            role="switch"
            aria-checked={shown}
            aria-label={label}
            title={shown ? t("availableHint") : t("retiredHint")}
            disabled={pending}
            onClick={() => (shown ? setConfirming(true) : restore.mutate())}
            className="inline-flex min-h-10 items-center gap-2 whitespace-nowrap rounded-full px-3.5 text-sm font-semibold disabled:opacity-60"
            style={chipStyle}
            data-testid="package-availability-switch"
          >
            {dot}
            {label}
          </button>
        ) : (
          <span className="inline-flex min-h-10 items-center gap-2 whitespace-nowrap rounded-full px-3.5 text-sm font-semibold" style={chipStyle} title={shown ? t("availableHint") : t("retiredHint")}>
            {dot}
            {label}
          </span>
        )}
      </span>
      {restore.error ? <ErrorNotice>{localizeError(restore.error, ui)}</ErrorNotice> : null}
      {confirming ? (
        <RetireDialog token={token} pkg={pkg} packages={packages} onClose={() => setConfirming(false)} onRetired={refresh} />
      ) : null}
    </>
  );
}

export function RetireDialog({
  token,
  pkg,
  packages,
  onClose,
  onRetired,
}: {
  token: string;
  pkg: FinanceRecord;
  packages: FinanceRecord[];
  onClose: () => void;
  onRetired: () => Promise<unknown>;
}) {
  const t = useTranslations("PackageAvailability");
  const ui = useUiTranslations();
  const packageId = String(pkg.id ?? "");
  const name = String(pkg.name ?? pkg.code ?? "");
  const [replacements, setReplacements] = useState<Record<string, string>>({});

  const holdersQuery = useQuery({
    queryKey: ["admin", "finance", "package-retirement-impact", packageId],
    enabled: Boolean(token),
    queryFn: () => fetchFinanceMembers(token, { limit: "5000" }),
  });
  const byRole = holdersByRole(holdersQuery.data?.members ?? [], packageId);
  const roles = Object.keys(byRole);
  const holders = roles.reduce((sum, role) => sum + byRole[role], 0);
  const candidates = replacementCandidates(packages, packageId);

  const retire = useMutation({
    mutationFn: () => retireFinancePackage(token, packageId, replacements),
    onSuccess: async () => {
      await onRetired();
      onClose();
    },
  });

  const ready = holdersQuery.isSuccess && roles.every((role) => Boolean(replacements[role])) && (roles.length === 0 || candidates.length > 0);

  return (
    <Dialog
      onClose={onClose}
      title={t("confirmTitle", { name })}
      titleId="package-retire-title"
      size="sm"
      variant="center"
      testId="package-retire-dialog"
      footer={
        <div className="flex w-full flex-wrap gap-3">
          <button
            type="button"
            className="min-h-11 rounded-full px-5 text-sm font-semibold disabled:opacity-40"
            style={{ background: "color-mix(in srgb, var(--danger) 12%, var(--panel))", color: "var(--danger)" }}
            disabled={!ready || retire.isPending}
            onClick={() => retire.mutate()}
            data-testid="package-retire-confirm"
          >
            {retire.isPending ? t("retiring") : t("confirm")}
          </button>
          <button type="button" className="min-h-11 rounded-full px-5 text-sm font-semibold" style={{ background: "var(--border)", color: "var(--text-soft)" }} onClick={onClose}>
            {t("cancel")}
          </button>
        </div>
      }
    >
      <div className="flex flex-col gap-4">
        <p className="text-sm leading-6" style={{ color: "var(--text-soft)" }}>{t("confirmBody")}</p>
        {holdersQuery.isLoading ? <p className="text-sm" style={{ color: "var(--dim)" }}>{t("checking")}</p> : null}
        {holdersQuery.isError ? <ErrorNotice>{t("checkFailed")}</ErrorNotice> : null}
        {holders > 0 ? (
          <div className="flex flex-col gap-3" data-testid="package-retire-replacements">
            <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>{t("holders", { count: holders })}</p>
            {roles.map((role) => (
              <label key={role} className="flex flex-col gap-1">
                <span className="text-xs font-semibold" style={{ color: "var(--text-soft)" }}>
                  <RoleLabel role={role} /> · {t("roleCount", { count: byRole[role] })}
                </span>
                <Select
                  className="min-h-11 w-full rounded-xl px-3 text-sm"
                  style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
                  value={replacements[role] ?? ""}
                  onValueChange={(value) => setReplacements((current) => ({ ...current, [role]: value }))}
                >
                  <option value="">{t("pickReplacement")}</option>
                  {candidates.map((candidate) => (
                    <option key={String(candidate.id)} value={String(candidate.id)}>
                      {String(candidate.name ?? candidate.code ?? "")}
                    </option>
                  ))}
                </Select>
              </label>
            ))}
            {candidates.length === 0 ? <ErrorNotice>{t("noReplacement")}</ErrorNotice> : null}
          </div>
        ) : null}
        {retire.error ? <ErrorNotice>{localizeError(retire.error, ui)}</ErrorNotice> : null}
      </div>
    </Dialog>
  );
}
