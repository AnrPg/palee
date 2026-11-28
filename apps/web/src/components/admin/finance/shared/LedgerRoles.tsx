"use client";

import { useEffect, useRef, useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { ApiError } from "@/api/client";
import type { FinanceRecord } from "@/api/finance";
import {
  changeClientRoles,
  previewClientRoles,
  type ClientRolesChange,
  type ClientRolesResult,
  type RoleName,
} from "@/api/roles";
import { useSession } from "@/components/session-provider";
import { RoleLabel } from "@/components/semantic-label";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { Popover } from "@/components/ui/Popover";
import { useUiTranslations } from "@/i18n/ui";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { formatDateKey } from "@/lib/local-date";
import { localizeError, roleLabel } from "@/i18n/presentation";
import { useSelectedMembershipRole } from "@/lib/membership-role";
import { can, membershipRoles } from "@/lib/role-navigation";
import { editableRoles, grantableRoles } from "@/lib/role-hierarchy";
import {
  BUYER_ROLES,
  LEDGER_ROLE_ORDER,
  STAFF_ROLES,
  memberRoles,
  orderedRoles as ordered,
} from "@/components/admin/finance/shared/ledger-roles";

// ADR-812: the finance ledger shows every role a client holds in the box and
// lets whoever may change roles (owner, admin) change them, one person at a
// time from the «Ρόλοι» column. The server keeps the finance profile in step.

/** How long «Αναίρεση» stays after a change (ADR-812 3A). */
export const ROLES_UNDO_MS = 10_000;

/** Whether the signed-in person may change roles from the ledger (else view only). */
export function useLedgerRoleRights() {
  const { membership: actor } = useSelectedMembershipRole();
  const { currentUser } = useSession();
  const actorRoles = membershipRoles(actor);
  const canChange = can(actor, "grant_staff_roles") && grantableRoles(actorRoles).length > 0;
  return { actorRoles, canChange, selfId: currentUser?.id ?? null };
}

/** γ: a client role by its short name («Αθλητής»); staff roles by their own name. */
function ShortRole({ role }: { role: string }) {
  const t = useTranslations("LedgerRoles");
  if ((BUYER_ROLES as string[]).includes(role)) return <bdi>{t(`name_${role}`)}</bdi>;
  return <RoleLabel role={role} />;
}

function useShortRoleName() {
  const t = useTranslations("LedgerRoles");
  const i18n = useUiTranslations();
  return (role: string) =>
    (BUYER_ROLES as string[]).includes(role) ? t(`name_${role}`) : roleLabel(role, i18n);
}

function chipStyle(role: string) {
  if (role === "athlete") return { background: "color-mix(in srgb, var(--primary) 12%, transparent)", color: "var(--primary)", border: "1px solid transparent" };
  if (role === "member") return { background: "color-mix(in srgb, var(--muted) 14%, transparent)", color: "var(--text-soft)", border: "1px solid transparent" };
  if (role === "guest") return { background: "transparent", color: "var(--muted)", border: "1px solid var(--border)" };
  return { background: "transparent", color: "var(--muted)", border: "1px dashed var(--border-strong)" };
}

export function RoleChips({ roles }: { roles: readonly string[] }) {
  return (
    <span className="inline-flex flex-wrap gap-1" data-testid="ledger-role-chips">
      {roles.map((role) => (
        <span
          key={role}
          data-role={role}
          className="rounded-full px-2 py-0.5 text-[11px] font-semibold whitespace-nowrap"
          style={chipStyle(role)}
        >
          <ShortRole role={role} />
        </span>
      ))}
    </span>
  );
}

function diff(current: readonly RoleName[], next: readonly RoleName[]) {
  return {
    add: next.filter((role) => !current.includes(role)),
    remove: current.filter((role) => !next.includes(role)),
  };
}

function refusedReason(code: string | undefined, i18n: ReturnType<typeof useUiTranslations>) {
  return localizeError(new ApiError(422, code ?? "validation_failed", { code: code ?? "validation_failed" }), i18n);
}

/** 2A: what changes («− Μέλος box · + Επισκέπτης») and what it does (bookings, package). */
function ChangeSummary({ add, remove, result }: { add: RoleName[]; remove: RoleName[]; result?: ClientRolesResult }) {
  const t = useTranslations("LedgerRoles");
  const uiLocale = useUiLocale();
  const bookings = result?.impact?.future_bookings ?? 0;
  const kept = result?.impact?.kept_package ?? null;
  return (
    <div className="space-y-2 rounded-xl px-3 py-2 text-xs" data-testid="ledger-roles-summary" style={{ background: "var(--panel-muted)" }}>
      <p className="font-semibold" style={{ color: "var(--text)" }}>{t("whatChanges")}</p>
      <p className="flex flex-wrap gap-x-2 gap-y-1">
        {remove.map((role) => (
          <span key={role} style={{ color: "var(--danger)" }} data-change="remove">− <ShortRole role={role} /></span>
        ))}
        {add.map((role) => (
          <span key={role} style={{ color: "var(--success)" }} data-change="add">+ <ShortRole role={role} /></span>
        ))}
      </p>
      {bookings > 0 || kept ? (
        <div
          role="note"
          data-testid="ledger-roles-impact"
          className="space-y-1 rounded-lg px-2 py-1.5"
          style={{ background: "color-mix(in srgb, var(--warning) 12%, var(--panel))", border: "1px solid var(--warning)", color: "var(--text)" }}
        >
          {bookings > 0 ? <p>{t("bookingsCancelled", { count: bookings })}</p> : null}
          {kept ? (
            <p>
              {kept.ends_on
                ? t("packageKept", { name: kept.name ?? "", date: formatDateKey(uiLocale, kept.ends_on) ?? kept.ends_on })
                : t("packageKeptOpen", { name: kept.name ?? "" })}
            </p>
          ) : null}
        </div>
      ) : null}
    </div>
  );
}

function useInvalidateRoles() {
  const queryClient = useQueryClient();
  return () =>
    Promise.all([
      queryClient.invalidateQueries({ queryKey: ["admin", "finance"] }),
      queryClient.invalidateQueries({ queryKey: ["admin", "users"] }),
    ]);
}

type Saved = { add: RoleName[]; remove: RoleName[]; undoable: boolean };

/** The «Ρόλοι» cell: every role as a chip; a button opening the editor for those who may change roles. */
export function RolesCell({ member }: { member: FinanceRecord }) {
  const t = useTranslations("LedgerRoles");
  const { actorRoles, canChange, selfId } = useLedgerRoleRights();
  const roles = memberRoles(member);
  const userId = String(member.id ?? "");
  const name = String(member.nickname ?? "");
  const anchorRef = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const [saved, setSaved] = useState<Saved | null>(null);
  const editable = canChange ? editableRoles(actorRoles, roles, userId === selfId) : [];

  if (roles.length === 0) return <span className="text-xs" style={{ color: "var(--dim)" }}>—</span>;
  if (editable.length === 0) return <RoleChips roles={roles} />;

  return (
    <>
      <button
        ref={anchorRef}
        type="button"
        onClick={() => setOpen((value) => !value)}
        aria-label={t("changeFor", { name })}
        aria-expanded={open}
        data-testid="ledger-roles-button"
        className="inline-flex items-center gap-1 rounded-full text-start hover:opacity-80"
      >
        <RoleChips roles={roles} />
        <span aria-hidden className="text-[10px]" style={{ color: "var(--muted)" }}>▾</span>
      </button>
      {open ? (
        <RolesEditor
          anchorRef={anchorRef}
          userId={userId}
          name={name}
          current={roles}
          editable={editable}
          onClose={() => setOpen(false)}
          onSaved={(change) => {
            setOpen(false);
            setSaved(change);
          }}
        />
      ) : null}
      {saved ? <RolesChangedToast userId={userId} name={name} saved={saved} onDone={() => setSaved(null)} /> : null}
    </>
  );
}

/** δ: the button says what happens. */
function saveLabel(t: ReturnType<typeof useTranslations<"LedgerRoles">>, add: RoleName[], remove: RoleName[], short: (role: string) => string) {
  if (add.length + remove.length === 0) return t("noChange");
  if (add.length === 1 && remove.length === 0) return t("saveAdd", { role: short(add[0]) });
  if (remove.length === 1 && add.length === 0) return t("saveRemove", { role: short(remove[0]) });
  return t("saveChanges", { count: add.length + remove.length });
}

function RolesEditor({
  anchorRef,
  userId,
  name,
  current,
  editable,
  onClose,
  onSaved,
}: {
  anchorRef: React.RefObject<HTMLButtonElement | null>;
  userId: string;
  name: string;
  current: RoleName[];
  editable: RoleName[];
  onClose: () => void;
  onSaved: (saved: Saved) => void;
}) {
  const t = useTranslations("LedgerRoles");
  const i18n = useUiTranslations();
  const short = useShortRoleName();
  const { tokens } = useSession();
  const token = tokens?.access_token ?? "";
  const invalidate = useInvalidateRoles();
  const [draft, setDraft] = useState<RoleName[]>(current);
  const visible = LEDGER_ROLE_ORDER.filter((role) => editable.includes(role) || current.includes(role));
  const clientRoles = visible.filter((role) => BUYER_ROLES.includes(role));
  const staffRoles = visible.filter((role) => STAFF_ROLES.includes(role));
  const { add, remove } = diff(current, draft);
  const changed = add.length + remove.length > 0;
  const keepsClient = draft.some((role) => BUYER_ROLES.includes(role));
  const change: ClientRolesChange = { user_ids: [userId], add, remove };

  const preview = useQuery({
    queryKey: ["admin", "roles-preview", userId, add.join(), remove.join()],
    enabled: Boolean(token) && changed && keepsClient,
    queryFn: () => previewClientRoles(token, change),
  });
  const impact = preview.data?.[0];

  const save = useMutation({
    mutationFn: () => changeClientRoles(token, change),
    onSuccess: async (results) => {
      if (results.every((result) => result.status !== "refused")) {
        await invalidate();
        // 3A: undo restores roles, never cancelled bookings, so it is offered only when none were.
        onSaved({ add, remove, undoable: (impact?.impact?.future_bookings ?? 0) === 0 });
      }
    },
  });
  const refused = save.data?.find((result) => result.status === "refused");

  const toggle = (role: RoleName) =>
    setDraft((roles) => ordered(roles.includes(role) ? roles.filter((item) => item !== role) : [...roles, role]));

  const option = (role: RoleName) => {
    const selected = draft.includes(role);
    const locked = !editable.includes(role);
    const isClient = BUYER_ROLES.includes(role);
    return (
      <button
        key={role}
        type="button"
        role="checkbox"
        aria-checked={selected}
        disabled={locked || save.isPending}
        onClick={() => toggle(role)}
        data-role={role}
        className="flex w-full items-center gap-2 rounded-lg px-2 py-1.5 text-start disabled:opacity-60"
        style={{
          border: `1px solid ${selected ? "var(--primary)" : "var(--border)"}`,
          background: selected ? "color-mix(in srgb, var(--primary) 8%, var(--panel))" : "transparent",
        }}
      >
        <span
          aria-hidden
          className="grid h-4 w-4 flex-none place-items-center rounded text-[11px] font-black"
          style={{ border: `2px solid ${selected ? "var(--primary)" : "var(--muted)"}`, background: selected ? "var(--primary)" : "transparent", color: "var(--primary-contrast)" }}
        >
          {selected ? "✓" : ""}
        </span>
        <span className="min-w-0">
          <span className="block font-semibold" style={{ color: "var(--text)" }}><ShortRole role={role} /></span>
          {isClient ? <span className="block text-[11px]" style={{ color: "var(--dim)" }}>{t(`hint_${role}`)}</span> : null}
        </span>
      </button>
    );
  };

  return (
    <Popover
      anchorRef={anchorRef}
      open
      onClose={onClose}
      width={300}
      role="dialog"
      ariaLabel={t("title", { name })}
      className="space-y-3 rounded-xl p-3 text-sm shadow-xl"
      style={{ background: "var(--panel-raised)", border: "1px solid var(--border-strong)", boxShadow: "var(--shadow-md)" }}
    >
      <p className="font-semibold" style={{ color: "var(--text)" }}>{t("title", { name })}</p>
      <div className="space-y-1.5" data-testid="ledger-roles-options">
        {clientRoles.map(option)}
        {staffRoles.length > 0 ? (
          <details className="rounded-lg px-2 py-1.5" style={{ border: "1px dashed var(--border)" }} open={staffRoles.some((role) => current.includes(role))}>
            <summary className="cursor-pointer text-xs font-semibold" style={{ color: "var(--text-soft)" }}>
              {t("staffRoles", { count: staffRoles.length })}
            </summary>
            <div className="mt-1.5 space-y-1.5">{staffRoles.map(option)}</div>
          </details>
        ) : null}
      </div>

      {!keepsClient ? <ErrorNotice variant="field">{t("clientRoleRequired")}</ErrorNotice> : null}
      {keepsClient && changed ? <ChangeSummary add={add} remove={remove} result={impact} /> : null}
      {keepsClient && add.some((role) => STAFF_ROLES.includes(role)) ? (
        <p className="text-xs" role="note" data-testid="role-grant-notice" style={{ color: "var(--warning)" }}>
          {i18n("roleGrantNotice")}
        </p>
      ) : null}
      {refused ? <ErrorNotice variant="field">{refusedReason(refused.code, i18n)}</ErrorNotice> : null}
      {save.error ? <ErrorNotice variant="field">{localizeError(save.error, i18n)}</ErrorNotice> : null}

      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          onClick={() => save.mutate()}
          disabled={!changed || !keepsClient || save.isPending || preview.isFetching}
          className="rounded-full px-4 py-2 text-xs font-semibold disabled:opacity-40"
          style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
          data-testid="ledger-roles-save"
        >
          {save.isPending ? t("saving") : saveLabel(t, add, remove, short)}
        </button>
        <button type="button" onClick={onClose} className="rounded-full px-4 py-2 text-xs font-semibold" style={{ background: "var(--border)", color: "var(--text)" }}>
          {t("cancel")}
        </button>
      </div>
    </Popover>
  );
}

/** 3A: «Οι ρόλοι του Νίκου άλλαξαν · Αναίρεση» for ten seconds. */
function RolesChangedToast({ userId, name, saved, onDone }: { userId: string; name: string; saved: Saved; onDone: () => void }) {
  const t = useTranslations("LedgerRoles");
  const i18n = useUiTranslations();
  const { tokens } = useSession();
  const invalidate = useInvalidateRoles();

  useEffect(() => {
    const timer = setTimeout(onDone, ROLES_UNDO_MS);
    return () => clearTimeout(timer);
  }, [onDone]);

  const undo = useMutation({
    mutationFn: () => changeClientRoles(tokens?.access_token ?? "", { user_ids: [userId], add: saved.remove, remove: saved.add }),
    onSuccess: async (results) => {
      if (results.every((result) => result.status !== "refused")) {
        await invalidate();
        onDone();
      }
    },
  });
  const refused = undo.data?.find((result) => result.status === "refused");

  return (
    <div
      role="status"
      className="fixed inset-x-0 z-(--z-toast) mx-auto flex w-max max-w-[calc(100vw-2rem)] flex-wrap items-center gap-x-4 gap-y-1 rounded-2xl px-4 py-3 text-sm shadow-lg"
      style={{ bottom: "max(1rem, env(safe-area-inset-bottom))", background: "var(--text)", color: "var(--bg)" }}
      data-testid="ledger-roles-toast"
    >
      <span>{t("changedToast", { name })}</span>
      {saved.undoable ? (
        <button
          type="button"
          onClick={() => undo.mutate()}
          disabled={undo.isPending}
          className="font-bold underline underline-offset-2 disabled:opacity-50"
          data-testid="ledger-roles-undo"
        >
          {t("undo")}
        </button>
      ) : null}
      {refused ? <ErrorNotice variant="field" className="basis-full">{refusedReason(refused.code, i18n)}</ErrorNotice> : null}
      {undo.isError ? <ErrorNotice variant="field" className="basis-full">{localizeError(undo.error, i18n)}</ErrorNotice> : null}
    </div>
  );
}
