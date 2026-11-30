"use client";

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useTranslations } from "next-intl";
import { useState, type ReactNode } from "react";

import type { BoxRelation } from "@/api/box-relations";
import type { PublicPackage } from "@/api/my-payments";
import { RelationCards } from "@/components/box-relation/RelationCards";
import type { PublicBoxPage } from "@/api/social";
import { useSession } from "@/components/session-provider";
import { boxChatHref } from "@/components/trials/box-chat-links";
import { Dialog } from "@/components/ui/Dialog";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { useOrganizationMemberships } from "@/lib/organization-slug";
import { SPARK_GO_STYLE } from "@/lib/spark";

import { useBoxSales } from "./BoxSales";
import { DeskRequestDialog, WantButton, type DeskPlace } from "./DeskPayment";
import { JoinToBuy } from "./JoinToBuy";
import { perLabel } from "./BuyPackageSheet";
import { offersBothRelations, packagesForRelation, providerLabel, salesPageSections } from "./checkout-flow";
import { BeforePaying, money, usePackageCheckout } from "./PackageCheckout";
import { isFreePackage, PackagePrice } from "./PackagePrice";

/**
 * The box's public sales page (mockup s5 option C), `/b/[slug]/packages`:
 * the trial first, then three packages with their prices, the rest one
 * «Όλα» away. Buying leads through sign-in or sign-up into the same
 * «Πριν πληρώσεις» as the app, with the same legal rules (ADR-248). In the
 * store apps digital-only packages are not offered (ADR-256). ADR-291: a box
 * without online payments shows its packages with «Το θέλω» instead, paid at
 * the front desk; nothing offers a payment the box cannot take. ADR-681: a
 * free package the box shows reads «Δωρεάν» and is asked for the same way.
 */
export function SalesPage({ page, line }: { page: PublicBoxPage; line: string }) {
  const t = useTranslations("Pay");
  const tDesk = useTranslations("DeskPay");
  const locale = useUiLocale();
  const router = useRouter();
  const searchParams = useSearchParams();
  const slug = page.box.slug;
  const sales = useBoxSales(slug);
  const { status } = useSession();
  const desk = sales.desk;
  // ADR-681: what is bought online and what is asked for («Το θέλω»: at the
  // desk, or free and activated by the box) side by side, each with its button.
  const shown = sales.listed;
  // ADR-871 (Q1 A): «Πώς θα προπονείσαι;» narrows the packages to the chosen relation.
  const [relation, setRelation] = useState<BoxRelation | null>(null);
  const choosing = offersBothRelations(shown);
  const { trial, top, more } = salesPageSections(choosing ? packagesForRelation(shown, relation) : shown);
  const [all, setAll] = useState(false);
  const requested = searchParams.get("buy");
  const buying = shown.find((pkg) => pkg.id === requested) ?? null;
  const places: DeskPlace[] = (page.locations ?? []).map((location) => ({
    name: location.name,
    address: [location.address, location.city].filter(Boolean).join(", ") || null,
  }));

  function open(pkg: PublicPackage | null) {
    const params = new URLSearchParams(searchParams.toString());
    if (pkg) params.set("buy", pkg.id);
    else params.delete("buy");
    const query = params.toString();
    router.replace(`/b/${encodeURIComponent(slug)}/packages${query ? `?${query}` : ""}`, { scroll: false });
  }

  const provider = providerLabel(sales.provider);
  // ADR-553: the box shows this person only their own package(s): one quiet
  // line under the button, no button of its own (ANR 2026-11-08).
  const ownLine = sales.ownOnly && sales.heldNames.length > 0 ? (
    <p className="text-center text-xs" style={{ color: "var(--dim)" }} data-testid="sales-own-only">
      {t("ownOnly", { count: sales.heldNames.length, packages: listNames(locale, sales.heldNames) })}
    </p>
  ) : null;
  const ownInCard = ownLine !== null && top.length === 1 && more.length === 0;

  return (
    <main className="mx-auto flex w-full max-w-3xl flex-col gap-4 px-4 pb-10 pt-6" data-testid="sales-page">
      <header className="flex min-w-0 items-center gap-3">
        {page.box.logo_url ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={page.box.logo_url} alt="" className="h-11 w-11 shrink-0 rounded-2xl object-cover" />
        ) : (
          <span
            aria-hidden="true"
            className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl text-sm font-extrabold"
            style={{ background: "var(--deep)", color: "var(--deep-contrast)" }}
          >
            {initials(page.box.name)}
          </span>
        )}
        <div className="min-w-0">
          <h1 className="truncate text-lg font-extrabold" style={{ color: "var(--text)" }}>
            <Link href={`/b/${encodeURIComponent(slug)}`}>{page.box.name}</Link>
          </h1>
          {line ? <p className="truncate text-xs" style={{ color: "var(--dim)" }}>{line}</p> : null}
        </div>
      </header>

      {sales.isLoading ? <p className="text-sm" style={{ color: "var(--dim)" }}>{t("loading")}</p> : null}

      {choosing ? <RelationChoice value={relation} onChange={setRelation} kind={sales.providerKind} /> : null}

      {trial ? (
        <section className="flex flex-col gap-2 rounded-3xl p-5" style={{ background: "var(--deep)", color: "var(--deep-contrast)" }} data-testid="sales-trial">
          <p className="text-xs font-bold uppercase tracking-[0.14em]" style={{ opacity: 0.7 }}>{t("firstTime")}</p>
          <h2 className="text-xl font-extrabold">
            {isFreePackage(trial) ? t("trialFree") : t("trialFor", { price: money(locale, trial.base_price_cents, trial.currency) })}
          </h2>
          <p className="text-sm" style={{ opacity: 0.85 }}>{trial.description || t("trialPitch")}</p>
          <button
            type="button"
            onClick={() => open(trial)}
            className="mt-1 flex min-h-11 w-fit items-center justify-center rounded-2xl px-4 text-sm font-bold"
            style={SPARK_GO_STYLE}
            data-testid="sales-trial-buy"
          >
            {sales.asks(trial) ? tDesk("want") : t("bookTrial")}
          </button>
        </section>
      ) : null}

      {top.length > 0 ? (
        <div className="grid gap-3 sm:grid-cols-3">
          {top.map((pkg, index) => (
            <article
              key={pkg.id}
              className="flex min-w-0 flex-col gap-2 rounded-3xl p-4"
              style={{
                background: index === 0 ? "color-mix(in srgb, var(--primary) 8%, var(--panel))" : "var(--panel)",
                border: `1px solid ${index === 0 ? "var(--primary)" : "var(--border)"}`,
              }}
              data-testid={`sales-package-${pkg.id}`}
            >
              <h2 className="break-words text-base font-bold" style={{ color: "var(--text)" }}>{pkg.name}</h2>
              <p>
                <PackagePrice pkg={pkg} large />
              </p>
              {pkg.description ? <p className="text-xs" style={{ color: "var(--text-soft)" }}>{pkg.description}</p> : null}
              {sales.asks(pkg) ? (
                <WantButton primary={index === 0} onClick={() => open(pkg)} testId={`sales-want-${pkg.id}`} />
              ) : (
                <BuyButton primary={index === 0} renew={pkg.held && sales.ownOnly} onClick={() => open(pkg)} />
              )}
              {ownInCard ? ownLine : null}
            </article>
          ))}
        </div>
      ) : null}

      {ownInCard ? null : ownLine}

      {more.length > 0 ? (
        <section className="rounded-3xl p-4" style={{ background: "var(--panel)", border: "1px solid var(--border)" }}>
          <button
            type="button"
            aria-expanded={all}
            onClick={() => setAll(!all)}
            className="flex min-h-11 w-full items-center justify-between gap-3 text-start text-sm font-bold"
            style={{ color: "var(--text)" }}
            data-testid="sales-all"
          >
            <span>{t("allPackages", { count: top.length + more.length })}</span>
            <span aria-hidden="true" style={{ color: "var(--dim)" }}>{all ? "▴" : "▾"}</span>
          </button>
          {all ? (
            <ul className="mt-2 flex flex-col divide-y" style={{ borderColor: "var(--border)" }}>
              {more.map((pkg) => (
                <li key={pkg.id} className="flex min-w-0 items-center justify-between gap-3 py-3" style={{ borderColor: "var(--border)" }}>
                  <div className="min-w-0">
                    <p className="break-words text-sm font-semibold" style={{ color: "var(--text)" }}>{pkg.name}</p>
                    {pkg.description ? <p className="text-xs" style={{ color: "var(--dim)" }}>{pkg.description}</p> : null}
                  </div>
                  <div className="flex shrink-0 items-center gap-2">
                    <span className="text-sm font-bold tabular-nums">
                      <PackagePrice pkg={pkg} />
                    </span>
                    {sales.asks(pkg) ? (
                      <WantButton small onClick={() => open(pkg)} testId={`sales-want-${pkg.id}`} />
                    ) : (
                      <BuyButton small onClick={() => open(pkg)} />
                    )}
                  </div>
                </li>
              ))}
            </ul>
          ) : null}
        </section>
      ) : null}

      {desk && shown.length > 0 ? (
        <p className="text-center text-xs" style={{ color: "var(--dim)" }} data-testid="sales-desk-note">{tDesk("pageNote")}</p>
      ) : null}

      {!sales.isLoading && shown.length === 0 && status === "authenticated" ? (
        // ADR-553: the box shows this person no package (or the list could
        // not be read); asking the box is the way, never a dead end.
        <section className="flex flex-col gap-3 rounded-3xl p-4" style={{ background: "var(--panel)", border: "1px solid var(--border)" }} data-testid="sales-ask-box">
          <p className="text-sm" style={{ color: "var(--text-soft)" }}>{t("askBoxForPackages")}</p>
          <Link
            href={boxChatHref(slug)}
            className="flex min-h-11 w-fit items-center justify-center rounded-2xl px-4 text-sm font-bold"
            style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
            data-testid="sales-contact-box"
          >
            {t("contactBox")}
          </Link>
        </section>
      ) : !sales.isLoading && shown.length === 0 ? (
        <p className="text-sm" style={{ color: "var(--text-soft)" }}>{desk ? tDesk("nothing") : t("nothingOnline")}</p>
      ) : null}

      {provider ? (
        <p className="text-center text-xs" style={{ color: "var(--dim)" }}>{t("paymentsVia", { provider })}</p>
      ) : null}

      {buying && sales.asks(buying) ? (
        <DeskRequestDialog
          slug={slug}
          boxName={page.box.name}
          pkg={buying}
          places={places}
          next={`/b/${encodeURIComponent(slug)}/packages?buy=${encodeURIComponent(buying.id)}`}
          onClose={() => open(null)}
        />
      ) : buying ? (
        <BuyDialog slug={slug} boxName={page.box.name} pkg={buying} onClose={() => open(null)} />
      ) : null}
    </main>
  );
}

/** ADR-871: «Πώς θα προπονείσαι;» with the three relations and «Όλα τα πακέτα». */
function RelationChoice({
  value,
  onChange,
  kind,
}: {
  value: BoxRelation | null;
  onChange: (relation: BoxRelation | null) => void;
  kind: string | null;
}) {
  const t = useTranslations("TrainingRelation");
  return (
    <section className="flex flex-col gap-2" data-testid="sales-relation">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-base font-extrabold" style={{ color: "var(--text)" }}>{t("chooseTitle")}</h2>
        {value ? (
          <button type="button" onClick={() => onChange(null)} className="text-xs font-semibold underline" style={{ color: "var(--dim)" }}>
            {t("allPackages")}
          </button>
        ) : null}
      </div>
      <RelationCards value={value} onChange={onChange} kind={kind} offersOnline legend={t("chooseTitle")} />
    </section>
  );
}

function BuyButton({ onClick, primary, small, renew }: { onClick: () => void; primary?: boolean; small?: boolean; renew?: boolean }) {
  const t = useTranslations("Pay");
  return (
    <button
      type="button"
      onClick={onClick}
      className={`flex items-center justify-center rounded-2xl px-4 text-sm font-bold ${small ? "min-h-11" : "mt-auto min-h-11 w-full"}`}
      style={
        primary
          ? { background: "var(--primary)", color: "var(--primary-contrast)" }
          : { background: "var(--panel-raised)", color: "var(--text)", border: "1px solid var(--border)" }
      }
    >
      {renew ? t("renew") : t("buy")}
    </button>
  );
}

/** «12 επισκέψεις και Unlimited», in the reader's language. */
function listNames(locale: string, names: string[]) {
  try {
    return new Intl.ListFormat(locale, { style: "long", type: "conjunction" }).format(names);
  } catch {
    return names.join(", ");
  }
}

/** «Αγορά»: sign in or sign up first, then the app's «Πριν πληρώσεις». */
function BuyDialog({ slug, boxName, pkg, onClose }: { slug: string; boxName: string; pkg: PublicPackage; onClose: () => void }) {
  const t = useTranslations("Pay");
  const locale = useUiLocale();
  const { status } = useSession();
  const memberships = useOrganizationMemberships();
  // Back here after signing in, with the same package open.
  const here = `/b/${encodeURIComponent(slug)}/packages?buy=${encodeURIComponent(pkg.id)}`;
  const [joined, setJoined] = useState(false);
  const member = joined || (memberships.data ?? []).some((membership) => membership.organization.slug === slug);

  return (
    <Dialog onClose={onClose} title={t("buy")} size="sm" variant="sheet" testId="sales-buy">
      <div className="flex min-w-0 flex-col gap-3">
        <div className="flex min-w-0 items-baseline justify-between gap-3 border-b pb-3" style={{ borderColor: "var(--border)" }}>
          <p className="min-w-0 break-words text-sm font-bold" style={{ color: "var(--text)" }}>{pkg.name}</p>
          <p className="shrink-0 text-sm font-bold tabular-nums" style={{ color: "var(--text)" }}>
            {money(locale, pkg.base_price_cents, pkg.currency)}
            {perLabel(t, pkg.billing_period)}
          </p>
        </div>
        {status === "guest" ? (
          <>
            <p className="text-sm" style={{ color: "var(--text-soft)" }}>{t("signInToBuy")}</p>
            <div className="flex gap-2">
              <AuthLink href={`/register?next=${encodeURIComponent(here)}`} primary testId="sales-register">{t("signUp")}</AuthLink>
              <AuthLink href={`/login?next=${encodeURIComponent(here)}`} testId="sales-login">{t("signIn")}</AuthLink>
            </div>
          </>
        ) : status !== "authenticated" || memberships.isPending ? (
          <p className="text-sm" style={{ color: "var(--dim)" }}>{t("loading")}</p>
        ) : !member ? (
          <JoinToBuy slug={slug} boxName={boxName} packageId={pkg.id} onJoined={() => setJoined(true)} />
        ) : (
          <MemberCheckout slug={slug} pkg={pkg} />
        )}
      </div>
    </Dialog>
  );
}

function MemberCheckout({ slug, pkg }: { slug: string; pkg: PublicPackage }) {
  const checkout = usePackageCheckout({ slug, pkg, origin: "public" });
  return <BeforePaying checkout={checkout} pkg={pkg} />;
}

function AuthLink({ href, children, primary, testId }: { href: string; children: ReactNode; primary?: boolean; testId?: string }) {
  return (
    <Link
      href={href}
      data-testid={testId}
      className="flex min-h-11 flex-1 items-center justify-center rounded-2xl px-4 text-sm font-bold"
      style={
        primary
          ? { background: "var(--primary)", color: "var(--primary-contrast)" }
          : { background: "var(--panel-raised)", color: "var(--text)", border: "1px solid var(--border)" }
      }
    >
      {children}
    </Link>
  );
}

function initials(name: string) {
  return name
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((word) => word.charAt(0).toUpperCase())
    .join("");
}
