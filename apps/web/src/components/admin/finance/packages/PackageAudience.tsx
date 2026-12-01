"use client";

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";
import { useEffect, useState } from "react";

import { listAthletes, type AthleteOption } from "@/api/assigned-workouts";
import { searchPeople, type PeopleSearchPerson } from "@/api/conversations";
import type { FinanceRecord } from "@/api/finance";
import {
  PACKAGE_AUDIENCE_KEY,
  deleteAudienceException,
  fetchPackageAudience,
  putAudienceException,
  setBoxAudience,
  setFeaturedPackage,
  setPackageAudience,
  type AudienceEffect,
  type BoxAudience,
  type PackageAudience,
  type PackageAudienceSettings,
} from "@/api/package-audience";
import Link from "next/link";

import { HoverHint } from "@/components/HelpTooltip";
import { adminHref, useOrganizationSlug } from "@/lib/organization-slug";
import { useSession } from "@/components/session-provider";
import { Combobox } from "@/components/ui/Combobox";
import { Dialog } from "@/components/ui/Dialog";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { localizeError } from "@/i18n/presentation";
import { useUiTranslations } from "@/i18n/ui";

import { BOX_AUDIENCES, PACKAGE_AUDIENCES, exceptionsFor, normalizeSettings, packageAudience, personName, personOptions, type PersonOption } from "./package-audience";

/**
 * ADR-553 (mockup Q1 option A, ANR 2026-11-08): «Ποιος βλέπει τα πακέτα
 * συνδρομής» is one row above the package list, one choice for the box's
 * Palee page and its website alike; each package has «Ποιος το βλέπει» in
 * its advanced settings («Όπως το box» until changed). People the box always
 * or never shows its packages to stay folded away until asked for.
 */

/** Where the box default lives (ANR 2026-11-28): Ρυθμίσεις › Οικονομικά. */
export const BOX_AUDIENCE_SETTINGS_HREF = "/admin/settings#finance";

function useAudienceSettings(token: string) {
  return useQuery({ queryKey: PACKAGE_AUDIENCE_KEY, queryFn: () => fetchPackageAudience(token), enabled: Boolean(token), select: normalizeSettings });
}

/**
 * ANR 2026-11-28: the box-wide choice is the default every package follows
 * («Όπως το box»), so it lives in Ρυθμίσεις › Οικονομικά, styled like the
 * other settings there; the packages tab is per package only.
 */
// A retired package shows the «nobody» eye.
const RETIRED_AUDIENCE: Parameters<typeof AudienceIcon>[0]["audience"] = "none";

export function BoxAudienceSetting({ token }: { token: string }) {
  const t = useTranslations("PackageAudience");
  const settings = useAudienceSettings(token);
  return (
    <fieldset className="space-y-3" id="package-audience" data-testid="package-audience-setting">
      <legend className="text-xs font-semibold uppercase tracking-[0.18em]" style={{ color: "var(--muted)" }}>
        {t("title")}
      </legend>
      <p
        className="rounded-xl px-3 py-2 text-xs leading-5"
        style={{ background: "color-mix(in srgb, var(--warning) 12%, transparent)", color: "var(--text-soft)" }}
        data-testid="package-audience-default-note"
      >
        {t("settingsNote")}
      </p>
      <BoxAudienceChoice token={token} settings={settings.data} />
    </fieldset>
  );
}

function BoxAudienceChoice({ token, settings }: { token: string; settings: PackageAudienceSettings | undefined }) {
  const t = useTranslations("PackageAudience");
  const ui = useUiTranslations();
  const queryClient = useQueryClient();
  const mutation = useMutation({
    mutationFn: (audience: BoxAudience) => setBoxAudience(token, audience),
    onSuccess: async (data) => {
      queryClient.setQueryData(PACKAGE_AUDIENCE_KEY, data);
      await queryClient.invalidateQueries({ queryKey: ["admin", "finance", "packages"] });
    },
  });
  const value = mutation.isPending && mutation.variables ? mutation.variables : (settings?.audience ?? "all");

  return (
    <div className="flex flex-col gap-4">
      <p className="text-xs leading-5" style={{ color: "var(--dim)" }}>{t("intro")}</p>
      <ChoiceList
        label={t("title")}
        value={value}
        disabled={!settings || mutation.isPending}
        onChange={(next) => mutation.mutate(next)}
        options={BOX_AUDIENCES.map((audience) => ({ value: audience, label: t(`box_${audience}`), hint: t(`boxHint_${audience}`) }))}
        testId="package-audience-box"
      />
      {mutation.isSuccess ? <p role="status" className="text-xs font-semibold" style={{ color: "var(--success)" }}>{t("saved")}</p> : null}
      {mutation.error ? <ErrorNotice>{localizeError(mutation.error, ui)}</ErrorNotice> : null}
      <PeopleExceptions token={token} settings={settings} packageId={null} />
    </div>
  );
}

/** The package's own «Ποιος το βλέπει» summary: «Όπως το box · Όλοι», «Κανείς», … */
function usePackageAudienceSummary(token: string, pkg: FinanceRecord) {
  const t = useTranslations("PackageAudience");
  const settings = useAudienceSettings(token);
  const own = packageAudience(pkg);
  const boxAudience = settings.data?.audience ?? "all";
  const people = exceptionsFor(settings.data, typeof pkg.id === "string" ? pkg.id : null).length;
  const audience: BoxAudience = own ?? boxAudience;
  const summary = [own === null ? `${t("package_inherit")} · ${t(`summary_${boxAudience}`)}` : t(`package_${own}`), people > 0 ? t("peopleCount", { count: people }) : null]
    .filter(Boolean)
    .join(" · ");
  return { audience, summary, inherits: own === null, people, loading: settings.isLoading };
}

/**
 * Mockup 1A (ANR 2026-11-28): «Ποιος το βλέπει» of one package, in the same
 * sheet as the box-wide row. Opened from the package's eye in the list and
 * from the row at the top of the package.
 */
export function PackageAudienceSheet({ token, pkg, onClose }: { token: string; pkg: FinanceRecord; onClose: () => void }) {
  const t = useTranslations("PackageAudience");
  const name = String(pkg.name ?? pkg.code ?? "");
  return (
    <Dialog onClose={onClose} title={t("packageSheetTitle", { name })} size="sm" variant="sheet" testId="package-audience-package-sheet">
      <PackageAudienceChoice token={token} pkg={pkg} />
    </Dialog>
  );
}

function PackageAudienceChoice({ token, pkg }: { token: string; pkg: FinanceRecord }) {
  const t = useTranslations("PackageAudience");
  const ui = useUiTranslations();
  const queryClient = useQueryClient();
  const settings = useAudienceSettings(token);
  const slug = useOrganizationSlug();
  const packageId = String(pkg.id ?? "");
  const mutation = useMutation({
    mutationFn: (audience: PackageAudience) => setPackageAudience(token, packageId, audience),
    onSuccess: async () => {
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ["admin", "finance", "packages"] }),
        queryClient.invalidateQueries({ queryKey: ["admin", "finance", "package", packageId] }),
      ]);
    },
  });
  const stored = packageAudience(pkg);
  const value = mutation.isPending ? (mutation.variables ?? null) : mutation.isSuccess ? (mutation.data?.audience ?? null) : stored;
  const boxAudience = settings.data?.audience ?? "all";

  return (
    <div className="flex flex-col gap-4" data-testid="package-audience-card">
      <ChoiceList
        label={t("packageTitle")}
        value={value ?? "inherit"}
        disabled={mutation.isPending}
        onChange={(next) => mutation.mutate(next === "inherit" ? null : next)}
        options={PACKAGE_AUDIENCES.map((audience) =>
          audience === null
            ? { value: "inherit" as const, label: t("package_inherit"), hint: t("inheritNow", { current: t(`box_${boxAudience}`) }) }
            : { value: audience, label: t(`package_${audience}`) },
        )}
        testId="package-audience-package"
      />
      <p className="text-xs" style={{ color: "var(--dim)" }}>{t("bothPlaces")}</p>
      <Link href={adminHref(BOX_AUDIENCE_SETTINGS_HREF, slug)} className="self-start text-xs font-semibold" style={{ color: "var(--primary)" }} data-testid="package-audience-box-default-link">
        {t("boxDefaultLink")} ›
      </Link>
      {mutation.error ? <ErrorNotice>{localizeError(mutation.error, ui)}</ErrorNotice> : null}
      <PeopleExceptions token={token} settings={settings.data} packageId={packageId} />
    </div>
  );
}

/**
 * «Ποιος το βλέπει» at the top of the package, under «Διαθέσιμο». A retired
 * package is seen by no one: the row turns grey and keeps the choice for
 * when it comes back. Staff without «Πακέτα» read it only.
 */
export function PackageAudienceRow({ token, pkg, canManage }: { token: string; pkg: FinanceRecord; canManage: boolean }) {
  const t = useTranslations("PackageAudience");
  const [open, setOpen] = useState(false);
  const { audience, summary, loading } = usePackageAudienceSummary(token, pkg);
  const retired = pkg.active === false;
  const interactive = canManage && !retired;
  // ADR-920 (ANR 2026-12-01): a compact chip in the package's top row; the
  // full summary is its name and hint.
  const full = retired ? t("retiredNoOne") : loading ? "…" : summary;
  const short = retired ? t("chip_retired") : t(`chip_${audience}`);
  const body = (
    <>
      <AudienceIcon audience={retired ? RETIRED_AUDIENCE : audience} muted={retired} />
      <span>{short}</span>
      <span className="sr-only" data-testid="package-audience-row-summary">{full}</span>
    </>
  );
  const className = "inline-flex min-h-10 items-center gap-2 whitespace-nowrap rounded-full px-3.5 text-sm font-semibold";
  const style = { background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)", opacity: retired ? 0.6 : 1 };
  return (
    <>
      {interactive ? (
        <button type="button" onClick={() => setOpen(true)} className={className} style={style} title={full} aria-label={`${t("packageTitle")}: ${full}`} data-testid="package-audience-row-package">
          {body}
        </button>
      ) : (
        <span className={className} style={style} title={full} data-testid="package-audience-row-package" aria-disabled="true">
          {body}
        </span>
      )}
      {open ? <PackageAudienceSheet token={token} pkg={pkg} onClose={() => setOpen(false)} /> : null}
    </>
  );
}

/**
 * ADR-596 (ANR 2026-11-09): «Προτεινόμενο στη σελίδα του box». One package
 * per box; turning it on here moves the mark from any other package.
 */
export function FeaturedPackageCard({ token, pkg }: { token: string; pkg: FinanceRecord }) {
  const t = useTranslations("PackageAudience");
  const ui = useUiTranslations();
  const queryClient = useQueryClient();
  const settings = useAudienceSettings(token);
  const packageId = String(pkg.id ?? "");
  const mutation = useMutation({
    mutationFn: (featured: boolean) => setFeaturedPackage(token, featured ? packageId : null),
    onSuccess: (data) => queryClient.setQueryData(PACKAGE_AUDIENCE_KEY, data),
  });
  const featured = mutation.isPending ? mutation.variables === true : settings.data?.featured_package_id === packageId;
  const other = !featured && Boolean(settings.data?.featured_package_id);

  return (
    <section className="space-y-2 rounded-2xl px-4 py-3" style={{ background: "var(--panel)", border: "1px solid var(--border)" }} data-testid="featured-package-card">
      <div className="flex items-center gap-3">
        <span className="min-w-0 flex-1">
          <span id={`featured-${packageId}`} className="block text-sm font-semibold" style={{ color: "var(--text)" }}>{t("featuredTitle")}</span>
          <span className="block text-xs" style={{ color: "var(--dim)" }}>{other ? t("featuredReplaces") : t("featuredHint")}</span>
        </span>
        <button
          type="button"
          role="switch"
          aria-checked={featured}
          aria-labelledby={`featured-${packageId}`}
          disabled={!settings.data || mutation.isPending}
          onClick={() => mutation.mutate(!featured)}
          className="relative h-7 w-12 shrink-0 rounded-full transition-colors disabled:opacity-60"
          style={{ background: featured ? "var(--primary)" : "var(--control-bg)", border: `1px solid ${featured ? "var(--primary)" : "var(--control-border)"}` }}
          data-testid="featured-package-switch"
        >
          <span
            aria-hidden="true"
            className="absolute top-0.5 size-5.5 rounded-full shadow transition-[inset-inline-start]"
            style={{ background: "var(--control-knob)", insetInlineStart: featured ? "1.375rem" : "0.125rem" }}
          />
        </button>
      </div>
      {mutation.error ? <ErrorNotice>{localizeError(mutation.error, ui)}</ErrorNotice> : null}
    </section>
  );
}

type Choice<T extends string> = { value: T; label: string; hint?: string };

function ChoiceList<T extends string>({
  label,
  value,
  options,
  onChange,
  disabled,
  testId,
}: {
  label: string;
  value: T;
  options: Choice<T>[];
  onChange: (value: T) => void;
  disabled?: boolean;
  testId: string;
}) {
  return (
    <div role="radiogroup" aria-label={label} className="flex flex-col gap-2" data-testid={testId}>
      {options.map((option) => {
        const checked = option.value === value;
        return (
          <button
            key={option.value}
            type="button"
            role="radio"
            aria-checked={checked}
            disabled={disabled}
            onClick={() => (checked ? undefined : onChange(option.value))}
            className="flex min-h-11 w-full items-center justify-between gap-3 rounded-2xl px-4 py-2 text-start disabled:opacity-70"
            style={{
              background: "var(--panel-muted)",
              border: `1px solid ${checked ? "var(--primary)" : "var(--border)"}`,
              boxShadow: checked ? "0 0 0 1px var(--primary)" : undefined,
            }}
            data-testid={`${testId}-${option.value}`}
          >
            <span className="min-w-0">
              <span className="block text-sm font-semibold" style={{ color: "var(--text)" }}>{option.label}</span>
              {option.hint ? <span className="block text-xs" style={{ color: "var(--dim)" }}>{option.hint}</span> : null}
            </span>
            {checked ? <span aria-hidden="true" style={{ color: "var(--primary)" }}>✓</span> : null}
          </button>
        );
      })}
    </div>
  );
}

/** «Εξαιρέσεις για συγκεκριμένα άτομα»: folded until asked for. */
function PeopleExceptions({ token, settings, packageId }: { token: string; settings: PackageAudienceSettings | undefined; packageId: string | null }) {
  const t = useTranslations("PackageAudience");
  const ui = useUiTranslations();
  const queryClient = useQueryClient();
  const rows = exceptionsFor(settings, packageId);
  const [open, setOpen] = useState(false);
  const [adding, setAdding] = useState<AudienceEffect | null>(null);
  const scope = packageId === null ? "box" : "package";

  const save = (data: PackageAudienceSettings) => queryClient.setQueryData(PACKAGE_AUDIENCE_KEY, data);
  const add = useMutation({
    mutationFn: (input: { person: PersonOption; effect: AudienceEffect }) =>
      putAudienceException(token, { user_id: input.person.id, effect: input.effect, package_id: packageId }),
    onSuccess: (data) => {
      save(data);
      setAdding(null);
    },
  });
  const remove = useMutation({ mutationFn: (id: string) => deleteAudienceException(token, id), onSuccess: save });

  if (!open && rows.length === 0) {
    return (
      <button type="button" onClick={() => setOpen(true)} className="self-start text-sm font-semibold" style={{ color: "var(--primary)" }} data-testid={`package-audience-people-${scope}`}>
        {t("peopleToggle")} ›
      </button>
    );
  }

  return (
    <div className="flex flex-col gap-3 rounded-2xl p-3" style={{ border: "1px solid var(--border)" }} data-testid={`package-audience-people-list-${scope}`}>
      <p className="text-sm font-semibold" style={{ color: "var(--text)" }}>{t("peopleTitle")}</p>
      {(["show", "hide"] as const).map((effect) => (
        <div key={effect} className="flex flex-col gap-2">
          <p className="text-xs font-semibold uppercase tracking-[0.14em]" style={{ color: "var(--dim)" }}>{t(`${scope}_${effect}`)}</p>
          <ul className="flex flex-col gap-1">
            {rows
              .filter((row) => row.effect === effect)
              .map((row) => {
                const name = personName(row.person) ?? t("unknownPerson");
                return (
                  <li key={row.id} className="flex min-h-11 items-center gap-2 text-sm" style={{ color: "var(--text)" }}>
                    <span className="min-w-0 flex-1 truncate">
                      {name}
                      {row.person.handle && row.person.nickname ? <span style={{ color: "var(--dim)" }}> @{row.person.handle}</span> : null}
                    </span>
                    <button
                      type="button"
                      onClick={() => remove.mutate(row.id)}
                      disabled={remove.isPending}
                      aria-label={t("remove", { name })}
                      className="flex h-11 w-11 items-center justify-center rounded-xl"
                      style={{ color: "var(--dim)" }}
                    >
                      ✕
                    </button>
                  </li>
                );
              })}
          </ul>
          {adding === effect ? (
            <PersonSearch
              token={token}
              taken={rows.map((row) => row.person.id)}
              onPick={(person) => add.mutate({ person, effect })}
              onCancel={() => setAdding(null)}
            />
          ) : (
            <button type="button" onClick={() => setAdding(effect)} className="self-start text-sm font-semibold" style={{ color: "var(--primary)" }} data-testid={`package-audience-add-${scope}-${effect}`}>
              + {t("addPerson")}
            </button>
          )}
        </div>
      ))}
      {add.error || remove.error ? <ErrorNotice>{localizeError((add.error ?? remove.error) as Error, ui)}</ErrorNotice> : null}
    </div>
  );
}

/** The box's people first, then anyone on Palee, by name or @handle. */
function PersonSearch({ token, taken, onPick, onCancel }: { token: string; taken: string[]; onPick: (person: PersonOption) => void; onCancel: () => void }) {
  const t = useTranslations("PackageAudience");
  const [text, setText] = useState("");
  const [found, setFound] = useState<{ members: AthleteOption[]; people: PeopleSearchPerson[] }>({ members: [], people: [] });
  const query = text.trim().replace(/^@/, "");

  useEffect(() => {
    if (query.length === 0) return;
    const controller = new AbortController();
    const timer = window.setTimeout(() => {
      Promise.all([
        listAthletes(token, query, { includeMembers: true }).catch(() => [] as AthleteOption[]),
        searchPeople(token, query, controller.signal).catch(() => [] as PeopleSearchPerson[]),
      ]).then(([members, people]) => {
        if (!controller.signal.aborted) setFound({ members: Array.isArray(members) ? members : [], people });
      });
    }, 250);
    return () => {
      controller.abort();
      window.clearTimeout(timer);
    };
  }, [query, token]);

  const options = query.length === 0 ? [] : personOptions(found.members, found.people, taken);

  return (
    <div className="flex items-center gap-2">
      <div className="min-w-0 flex-1">
        <Combobox
          value={text}
          onValueChange={setText}
          options={options.map((option) => ({
            id: option.id,
            label: option.label,
            hint: option.member ? t("boxMember") : option.handle ? `@${option.handle}` : undefined,
          }))}
          onPick={(picked) => {
            const person = options.find((option) => option.id === picked.id);
            if (person) onPick(person);
          }}
          emptyText={query.length > 0 ? t("noMatches") : undefined}
          listLabel={t("addPerson")}
          placeholder={t("searchPlaceholder")}
          aria-label={t("addPerson")}
          className="min-h-11 w-full rounded-xl px-3 text-sm"
          inputStyle={{ background: "var(--panel-muted)", border: "1px solid var(--border)", color: "var(--text)" }}
          data-testid="package-audience-search"
        />
      </div>
      <button type="button" onClick={onCancel} className="min-h-11 px-2 text-sm font-semibold" style={{ color: "var(--dim)" }}>
        {t("cancel")}
      </button>
    </div>
  );
}

const AUDIENCE_COLOR: Record<BoxAudience, string> = { all: "var(--success)", own: "var(--warning)", none: "var(--danger)" };

/** A line eye, coloured by who sees: everyone, only who holds it, no one. */
function AudienceIcon({ audience, inverse = false, muted = false }: { audience: BoxAudience; inverse?: boolean; muted?: boolean }) {
  return (
    <svg
      aria-hidden="true"
      viewBox="0 0 24 24"
      width="18"
      height="18"
      fill="none"
      stroke={inverse ? "var(--bg)" : muted ? "var(--dim)" : AUDIENCE_COLOR[audience]}
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
      className="shrink-0"
    >
      <path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12Z" />
      {audience === "own" ? <path d="M9 13.5a3 3 0 0 1 6 0" /> : <circle cx="12" cy="12" r="3" />}
      {audience === "own" ? <circle cx="12" cy="9.8" r="1.4" /> : null}
      {audience === "none" ? <path d="M4 4l16 16" /> : null}
    </svg>
  );
}

/**
 * «Ποιος το βλέπει» on every package row (ANR 2026-11-08: a colour-coded
 * line icon, not a chip; hovering names it). With `onOpen` (staff with
 * «Πακέτα», mockup 1A 2026-11-28) the eye is a button that opens the
 * package's sheet. A retired package shows a grey crossed eye.
 */
export function PackageAudienceBadge({ pkg, onOpen }: { pkg: FinanceRecord; onOpen?: () => void }) {
  const t = useTranslations("PackageAudience");
  const { tokens } = useSession();
  const { audience, inherits, people } = usePackageAudienceSummary(tokens?.access_token ?? "", pkg);
  const retired = pkg.active === false;
  const label = retired
    ? t("retiredNoOne")
    : [t(`badge_${audience}`), inherits ? t("package_inherit") : null, people > 0 ? t("peopleCount", { count: people }) : null].filter(Boolean).join(" · ");
  const shown = retired ? "none" : audience;
  return (
    <HoverHint hint={label}>
      {onOpen && !retired ? (
        <button
          type="button"
          onClick={(event) => {
            event.stopPropagation();
            onOpen();
          }}
          aria-label={t("openPackageAudience", { label })}
          className="inline-flex size-11 items-center justify-center rounded-xl"
          style={{ background: "var(--panel-muted)" }}
          data-testid="package-audience-badge"
          data-audience={shown}
        >
          <AudienceIcon audience={shown} />
        </button>
      ) : (
        <span role="img" aria-label={label} className="inline-flex" data-testid="package-audience-badge" data-audience={shown}>
          <AudienceIcon audience={shown} muted={retired} />
        </span>
      )}
    </HoverHint>
  );
}
