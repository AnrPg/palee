"use client";

import Link from "next/link";
import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { boxSearchKey, searchBoxes, type BoxSearchResult } from "@/api/social";
import { useSession } from "@/components/session-provider";
import { FollowButton } from "@/components/social/FollowButton";
import { BoxRelationChip, JoinBoxButton } from "@/components/social/JoinBoxButton";
import { PersonAvatar } from "@/components/social/PersonAvatar";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { itemRow, itemRowActions, itemRowMain } from "@/components/ui/rows";

import { isPeopleSearch } from "./social-model";

/**
 * Boxes and independent coaches by name (ADR-221): only businesses that are
 * live and published their page answer, from two characters on, accents and
 * case ignored. Γύρω μου finds them by place; this finds them by name.
 */
export function useBoxSearch(term: string) {
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const q = term.trim();
  return useQuery({
    queryKey: boxSearchKey(q),
    enabled: Boolean(token) && isPeopleSearch(q),
    queryFn: () => searchBoxes(token!, q),
    placeholderData: keepPreviousData,
  });
}

/**
 * One result: logo, name, kind and area, then «Γίνε μέλος» (ADR-638) and Follow; the row opens the public page.
 * Members and staff see «Μέλος box» / «Staff» under the name instead of «Γίνε μέλος», and Follow
 * stays outlined, so it never reads as the step that makes you part of the box.
 */
export function BoxResultRow({ box }: { box: BoxSearchResult }) {
  const tProviders = useTranslations("Providers");
  const tCount = useTranslations("MemberCount");
  const place = box.neighbourhood || box.city;
  return (
    <li className={`${itemRow} rounded-3xl p-3`} style={{ background: "var(--panel)", border: "1px solid var(--border)" }}>
      <Link href={`/b/${encodeURIComponent(box.slug)}`} className={itemRowMain}>
        <PersonAvatar name={box.name} url={box.logo_url} />
        <span className="min-w-0">
          <span className="block truncate font-bold" style={{ color: "var(--text)" }}>{box.name}</span>
          <span className="flex min-w-0 items-center gap-1.5 text-xs" style={{ color: "var(--dim)" }}>
            <span className="truncate">
              {[
                tProviders(`kind.${box.provider_kind}`),
                place,
                // ADR-890: only when the business chose to show it.
                typeof box.member_count === "number" ? tCount(box.provider_kind, { count: box.member_count }) : null,
              ]
                .filter(Boolean)
                .join(" · ")}
            </span>
            <BoxRelationChip status={box.my_join} kind={box.provider_kind} />
          </span>
        </span>
      </Link>
      <div className={itemRowActions}>
        <JoinBoxButton slug={box.slug} status={box.my_join} kind={box.provider_kind} />
        <FollowButton targetType="organization" targetId={box.organization_id} initialStatus={box.my_status} quiet />
      </div>
    </li>
  );
}

/** The results list, or why it is empty. `null` while the term is too short. */
export function BoxResults({ term }: { term: string }) {
  const t = useTranslations("Social");
  const found = useBoxSearch(term);
  if (!isPeopleSearch(term)) return null;
  const boxes = found.data?.boxes ?? [];
  if (found.isPending) return <p style={{ color: "var(--dim)" }}>{t("loading")}</p>;
  if (found.isError) return <ErrorNotice>{t("boxSearchFailed")}</ErrorNotice>;
  if (boxes.length === 0)
    return (
      <p className="rounded-3xl p-5 text-sm" style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text-soft)" }}>
        {t("boxNoMatch")}
      </p>
    );
  return (
    <ul className="flex flex-col gap-2" aria-live="polite">
      {boxes.map((box) => (
        <BoxResultRow key={box.organization_id} box={box} />
      ))}
    </ul>
  );
}
