"use client";

import { useState, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { fetchMyBoxRelations, MY_BOX_RELATIONS_KEY, type MyBoxRelation } from "@/api/box-relations";
import { CLUBS_KEY } from "@/api/community";
import { useRelationLabel } from "@/components/box-relation/RelationCards";
import { RelationSheet } from "@/components/box-relation/RelationSheet";
import { joinPath, redeemInvitation } from "@/api/organizations";
import { clientErrorMessage } from "@/components/client/errors";
import { clubInitials } from "@/components/community/community";
import { HubCard } from "@/components/member-app/HubParts";
import { OrganizationSelector } from "@/components/organization-selector";
import { useSession } from "@/components/session-provider";
import { useUiTranslations } from "@/i18n/ui";
import { parseJoinInput } from "@/lib/join-input";
import { useSelectedMembershipRole } from "@/lib/membership-role";
import { ErrorNotice } from "@/components/ui/ErrorNotice";

const STAFF_ROLES = new Set(["owner", "admin", "coach"]);

/**
 * Εγώ › Τα box και τα clubs μου › Box (mockup «myClubs»): the gyms you belong
 * to (the main one marked, switchable), and joining another by invitation
 * code or the gym's join link. ADR-871: under each box a client sees how
 * they train with it («Μέλος box», «Online αθλητής», both) and «Αλλαγή».
 */
export function MyGymsCard() {
  const t = useTranslations("Community");
  const tRelation = useTranslations("TrainingRelation");
  const relationLabel = useRelationLabel();
  const { membership, memberships, isLoading } = useSelectedMembershipRole();
  const { tokens } = useSession();
  const token = tokens?.access_token ?? "";
  const relations = useQuery({
    queryKey: MY_BOX_RELATIONS_KEY,
    queryFn: () => fetchMyBoxRelations(token),
    enabled: Boolean(token),
  });
  const [changing, setChanging] = useState<string | null>(null);
  const relationOf = (slug: string): MyBoxRelation | undefined =>
    (relations.data ?? []).find((entry) => entry.organization.slug === slug);
  const open = changing ? relationOf(changing) : undefined;

  return (
    <HubCard eyebrow={t("myGymsTitle")}>
      <div className="flex flex-col gap-4">
        {isLoading ? (
          <p className="text-sm" style={{ color: "var(--dim)" }}>{t("loading")}</p>
        ) : memberships.length === 0 ? (
          <p className="text-sm" style={{ color: "var(--text-soft)" }}>{t("myGymsEmpty")}</p>
        ) : (
          <ul className="flex flex-col gap-3">
            {memberships.map((entry) => {
              const name = entry.settings?.brand_name?.trim() || entry.organization.name;
              const main = entry.id === membership?.id;
              const relation = relationOf(entry.organization.slug);
              return (
                <li key={entry.id} className="flex items-center gap-3">
                  <span
                    aria-hidden="true"
                    className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full text-sm font-extrabold"
                    style={{ background: "var(--panel-raised)", color: "var(--text)" }}
                  >
                    {clubInitials(name)}
                  </span>
                  <div className="min-w-0 grow">
                    <p className="truncate font-bold" style={{ color: "var(--text)" }}>{name}</p>
                    <p className="text-xs" style={{ color: "var(--dim)" }} data-testid={`my-gym-relation-${entry.organization.slug}`}>
                      {relation && !relation.staff
                        ? relationLabel(relation.relation, relation.organization.provider_kind)
                        : STAFF_ROLES.has(entry.role)
                          ? t("roleStaff")
                          : t("roleMember")}
                      {relation?.request?.status === "requested" ? ` · ${tRelation("waitingShort")}` : null}
                    </p>
                  </div>
                  {relation ? (
                    <button
                      type="button"
                      onClick={() => setChanging(entry.organization.slug)}
                      className="min-h-9 shrink-0 rounded-xl px-3 text-xs font-semibold"
                      style={{ border: "1px solid var(--border)", color: "var(--text)" }}
                      aria-label={tRelation("changeNamed", { box: name })}
                      data-testid={`my-gym-relation-change-${entry.organization.slug}`}
                    >
                      {tRelation("change")}
                    </button>
                  ) : null}
                  {main ? (
                    <span className="rounded-full px-3 py-1 text-xs font-semibold" style={{ color: "var(--primary)", border: "1px solid var(--primary)" }}>
                      {t("myGymsMain")}
                    </span>
                  ) : null}
                </li>
              );
            })}
          </ul>
        )}
        {memberships.length > 1 ? <OrganizationSelector variant="menu" /> : null}
        <JoinForm />
      </div>
      {open ? <RelationSheet box={open} onClose={() => setChanging(null)} /> : null}
    </HubCard>
  );
}

function JoinForm() {
  const t = useTranslations("Community");
  const tUi = useUiTranslations();
  const router = useRouter();
  const queryClient = useQueryClient();
  const { tokens } = useSession();
  const [value, setValue] = useState("");
  const [pending, setPending] = useState(false);
  const [message, setMessage] = useState<{ error: boolean; text: string } | null>(null);

  async function submit(event: FormEvent) {
    event.preventDefault();
    const input = parseJoinInput(value);
    if (!input) {
      setMessage({ error: true, text: t("joinInvalid") });
      return;
    }
    if (input.kind === "join") {
      router.push(joinPath(input));
      return;
    }
    if (!tokens?.access_token) return;
    setPending(true);
    setMessage(null);
    try {
      const joined = await redeemInvitation(tokens.access_token, input.token);
      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ["organization-memberships"] }),
        queryClient.invalidateQueries({ queryKey: CLUBS_KEY }),
      ]);
      setValue("");
      setMessage({ error: false, text: t("joinDone", { name: joined.organization.name }) });
    } catch (caught) {
      setMessage({ error: true, text: clientErrorMessage(caught, tUi) });
    } finally {
      setPending(false);
    }
  }

  return (
    <form id="join" onSubmit={(event) => void submit(event)} className="flex scroll-mt-20 flex-col gap-2">
      <label htmlFor="join-input" className="text-sm font-semibold" style={{ color: "var(--text)" }}>
        {t("joinLabel")}
      </label>
      <div className="flex gap-2">
        <input
          id="join-input"
          value={value}
          onChange={(event) => setValue(event.target.value)}
          placeholder={t("joinPlaceholder")}
          autoComplete="off"
          className="min-h-11 min-w-0 grow rounded-2xl px-3 text-sm"
          style={{ background: "var(--panel-raised)", border: "1px solid var(--border)", color: "var(--text)" }}
        />
        <button
          type="submit"
          disabled={pending || !value.trim()}
          className="min-h-11 rounded-2xl px-4 text-sm font-semibold disabled:opacity-50"
          style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
        >
          {pending ? t("joinPending") : t("joinSubmit")}
        </button>
      </div>
      {message?.error ? <ErrorNotice variant="field">{message.text}</ErrorNotice> : null}
      {message && !message.error ? (
        <p role="status" className="text-xs" style={{ color: "var(--success)" }}>
          {message.text}
        </p>
      ) : null}
    </form>
  );
}
