"use client";

import { useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";
import { useState } from "react";

import { fetchMyPackages, fetchPublicPackages, myPackagesKey, publicPackagesKey, type PublicPackage } from "@/api/my-payments";
import { useSession } from "@/components/session-provider";
import { nativePlatform } from "@/lib/platform";
import { FRESHNESS } from "@/lib/query-policy";

import { BuyPackageSheet } from "./BuyPackageSheet";
import { buyableHere, renewalPackages } from "./checkout-flow";
import { asksFor, deskMode, deskPackages } from "./desk-payment";
import { DeskRenewDialog } from "./DeskPayment";

/**
 * What a box sells online that may be bought on this device (ADR-248,
 * ADR-256): nothing when the box takes no online payments, and never a
 * digital-only package inside the store apps. ADR-291: a box without online
 * payments lists `deskPackages` instead, asked for in the app and paid at the
 * front desk (no store rule applies: nothing is paid in the app).
 */
export function useBoxSales(slug: string | null | undefined) {
  // ADR-553: the box chooses who sees its packages; signed in, the API
  // answers for this person (their own, people always or never shown).
  // The signed-in read needs the person's token: without it the API answers
  // 401 and the page used to fall to «δεν πουλά ακόμη πακέτα» (2026-11-10).
  const { status, tokens } = useSession();
  const token = tokens?.access_token ?? "";
  const signedIn = status === "authenticated" && Boolean(token);
  const query = useQuery({
    queryKey: signedIn ? myPackagesKey(slug ?? "none") : publicPackagesKey(slug ?? "none"),
    enabled: Boolean(slug) && status !== "loading",
    queryFn: () => (signedIn ? fetchMyPackages(token, slug!) : fetchPublicPackages(slug!)),
    staleTime: FRESHNESS.reference,
    retry: false,
  });
  // Read the answer defensively: an answer without a list (an old API, a
  // stub) shows no packages instead of breaking the page.
  const data = query.data ? { ...query.data, packages: Array.isArray(query.data.packages) ? query.data.packages : [] } : undefined;
  const buyable = data?.online_payments ? buyableHere(data.packages.filter((pkg) => !asksFor(pkg, data)), nativePlatform()) : [];
  // ADR-681: the package page lists what is bought here and what is asked
  // for («Το θέλω»: at the desk, or free), in the box's order.
  const listed = (data?.packages ?? []).filter((pkg) => asksFor(pkg, data) || buyable.includes(pkg));
  return {
    packages: buyable,
    listed,
    /** Whether a listed package is asked for with «Το θέλω» (ADR-291, ADR-681). */
    asks: (pkg: PublicPackage) => asksFor(pkg, data),
    desk: deskMode(data),
    deskPackages: deskPackages(data),
    provider: data?.provider ?? null,
    /** ADR-871: a box (gym) or an independent coach. */
    providerKind: data?.provider_kind ?? null,
    /** How many packages the box shows this person (none: ask the box). */
    shownCount: Array.isArray(query.data?.packages) ? query.data.packages.length : null,
    /** The box shows this person only their own packages (ADR-553). */
    ownOnly: Boolean(data?.own_only),
    /** The names of the person's own packages among those shown. */
    heldNames: (data?.packages ?? []).filter((item) => item.held).map((item) => item.name),
    isLoading: query.isLoading || status === "loading",
  };
}

/** Box › «Συνδρομή» › «Ανανέωση» (mockup s4 option B, sheet 1). */
export function RenewButton({ slug }: { slug: string }) {
  const t = useTranslations("Pay");
  const sales = useBoxSales(slug);
  const packages = sales.desk ? sales.deskPackages : sales.packages;
  const [open, setOpen] = useState(false);
  if (renewalPackages(packages).length === 0) return null;

  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        className="flex min-h-11 flex-auto items-center justify-center gap-2 whitespace-nowrap rounded-2xl px-4 text-center text-sm font-bold"
        style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
        data-testid="pay-renew"
      >
        {t("renew")}
      </button>
      {open && sales.desk ? (
        <DeskRenewDialog slug={slug} packages={packages} onClose={() => setOpen(false)} />
      ) : open ? (
        <BuyPackageSheet slug={slug} packages={packages} mode={{ kind: "renew" }} origin="box" onClose={() => setOpen(false)} />
      ) : null}
    </>
  );
}
