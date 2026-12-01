"use client";

/**
 * ADR-930 (ANR picks 2A + β, 2026-12-01): «Διαγραφή πακέτου…» from the ✎
 * menu. A package nobody holds or ever held is deleted after one
 * confirmation whose red button names it (no typing). Otherwise the dialog
 * says who and how much keeps it, and offers to retire it instead: with a
 * move to another package when someone holds it now, plain otherwise.
 */
import { useMutation, useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";
import { useState } from "react";

import { deleteFinancePackage, fetchFinancePackageUsage, type FinanceRecord, type PackageUsage } from "@/api/finance";
import { PersonAvatar } from "@/components/social/PersonAvatar";
import { Dialog } from "@/components/ui/Dialog";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { localizeError } from "@/i18n/presentation";
import { useUiTranslations } from "@/i18n/ui";

import { RetireDialog } from "./PackageAvailability";
import { isAvailable } from "./package-availability";

/** The rows that keep a package, in the order staff read them; zero rows are left out. */
export function usageRows(usage: PackageUsage): Array<{ key: string; count: number }> {
  return (
    [
      ["usageCurrent", usage.current_count],
      ["usagePast", usage.past_count],
      ["usageInvoices", usage.invoice_count],
      ["usageRequests", usage.request_count],
      ["usageCorporate", usage.corporate_count],
      ["usageSeasons", usage.season_count],
    ] as const
  )
    .filter(([, count]) => count > 0)
    .map(([key, count]) => ({ key, count }));
}

export function PackageDeleteDialog({
  token,
  pkg,
  packages,
  onClose,
  onDeleted,
  onRetired,
}: {
  token: string;
  pkg: FinanceRecord;
  packages: FinanceRecord[];
  onClose: () => void;
  onDeleted: () => Promise<unknown>;
  onRetired: () => Promise<unknown>;
}) {
  const t = useTranslations("PackageActions");
  const ui = useUiTranslations();
  const packageId = String(pkg.id ?? "");
  const name = String(pkg.name ?? pkg.code ?? "");
  const [retiring, setRetiring] = useState(false);

  const usageQuery = useQuery({
    queryKey: ["admin", "finance", "package-usage", packageId],
    enabled: Boolean(token),
    queryFn: () => fetchFinancePackageUsage(token, packageId),
  });
  const usage = usageQuery.data?.usage ?? null;

  const remove = useMutation({
    mutationFn: () => deleteFinancePackage(token, packageId),
    onSuccess: async () => {
      await onDeleted();
      onClose();
    },
    // Someone took the package meanwhile: show what keeps it now.
    onError: () => void usageQuery.refetch(),
  });

  if (retiring) {
    return <RetireDialog token={token} pkg={pkg} packages={packages} onClose={onClose} onRetired={onRetired} />;
  }

  const blocked = usage !== null && !usage.deletable;
  const canRetire = blocked && isAvailable(pkg);
  const secondary = { background: "var(--border)", color: "var(--text-soft)" };

  return (
    <Dialog
      onClose={onClose}
      title={blocked ? t("blockedTitle", { name }) : t("deleteTitle", { name })}
      titleId="package-delete-title"
      size="sm"
      variant="center"
      testId="package-delete-dialog"
      footer={
        <div className="flex w-full flex-wrap gap-3">
          {blocked ? (
            canRetire ? (
              <button
                type="button"
                className="min-h-11 rounded-full px-5 text-sm font-semibold"
                style={{ background: "var(--text)", color: "var(--bg)" }}
                onClick={() => setRetiring(true)}
                data-testid="package-delete-retire"
              >
                {usage.current_count > 0 ? t("retireAndMove") : t("retire")}
              </button>
            ) : null
          ) : (
            <button
              type="button"
              className="min-h-11 rounded-full px-5 text-sm font-semibold disabled:opacity-40"
              style={{ background: "var(--danger)", color: "var(--bg)" }}
              disabled={!usage || remove.isPending}
              onClick={() => remove.mutate()}
              data-testid="package-delete-confirm"
            >
              {remove.isPending ? t("deleting") : t("deleteConfirm", { name })}
            </button>
          )}
          <button type="button" className="min-h-11 rounded-full px-5 text-sm font-semibold" style={secondary} onClick={onClose}>
            {blocked ? t("close") : t("cancel")}
          </button>
        </div>
      }
    >
      <div className="flex flex-col gap-4">
        {usageQuery.isLoading ? <p className="text-sm" style={{ color: "var(--dim)" }}>{t("checking")}</p> : null}
        {usageQuery.isError ? <ErrorNotice>{localizeError(usageQuery.error, ui)}</ErrorNotice> : null}
        {usage && !blocked ? (
          <p className="text-sm leading-6" style={{ color: "var(--text-soft)" }}>{t("deleteBody")}</p>
        ) : null}
        {usage && blocked ? (
          <>
            <p className="text-sm leading-6" style={{ color: "var(--text-soft)" }}>{t("blockedBody")}</p>
            <ul className="flex flex-col" data-testid="package-delete-usage">
              {usageRows(usage).map((row) => (
                <li key={row.key} className="flex flex-col gap-2 py-2 text-sm" style={{ borderBottom: "1px solid var(--border)", color: "var(--text)" }}>
                  <span className="font-semibold">{t(row.key, { count: row.count })}</span>
                  {row.key === "usageCurrent" && usage.current_people.length > 0 ? (
                    <span className="flex flex-wrap gap-x-3 gap-y-2">
                      {usage.current_people.map((person) => (
                        <span key={person.id} className="inline-flex items-center gap-2 text-xs" style={{ color: "var(--text-soft)" }}>
                          <PersonAvatar name={person.nickname} url={person.avatar_url} personId={person.id} size={24} />
                          {person.nickname ?? "—"}
                        </span>
                      ))}
                      {usage.current_count > usage.current_people.length ? (
                        <span className="text-xs" style={{ color: "var(--dim)" }}>
                          {t("andMore", { count: usage.current_count - usage.current_people.length })}
                        </span>
                      ) : null}
                    </span>
                  ) : null}
                </li>
              ))}
            </ul>
            <p className="text-xs leading-5" style={{ color: "var(--dim)" }}>
              {canRetire ? t("retireHint") : t("alreadyRetired")}
            </p>
          </>
        ) : null}
        {remove.error ? <ErrorNotice>{localizeError(remove.error, ui)}</ErrorNotice> : null}
      </div>
    </Dialog>
  );
}
