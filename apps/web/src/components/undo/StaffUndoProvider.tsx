"use client";

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";
import { useCallback, useEffect, useMemo, useRef, useState, useSyncExternalStore, type ReactNode } from "react";

import { UNDO_OFFERED_EVENT } from "@/api/client";
import {
  EMPTY_UNDO_STATE,
  STAFF_UNDO_KEY,
  fetchUndoState,
  financeLockedEntry,
  isNothingLeft,
  notOnTopState,
  noticeConfirmEntry,
  redoLast,
  undoConflictOf,
  undoLast,
  undoRefusalOf,
  type RedoOptions,
  type UndoItem,
  type UndoOptions,
  type UndoResult,
  type UndoState,
} from "@/api/undo";
import { FinanceUndoDialog } from "@/components/undo/FinanceUndoDialog";
import { NoticeUndoDialog } from "@/components/undo/NoticeUndoDialog";
import { StaffUndoContext, useUndoItemText, type StaffUndoContextValue } from "@/components/undo/staff-undo-context";
import { UndoSnackbar, type UndoSnack } from "@/components/undo/UndoSnackbar";
import { useStaffConsoleToken } from "@/components/undo/use-staff-console";
import { useOrganizationSlug } from "@/lib/organization-slug";
import { NOTICE_MS, SNACKBAR_MS, undoShortcutOf } from "@/lib/staff-undo";
import { isMacPlatform } from "@/lib/structured-wod/keymap";

export { useStaffUndo, useUndoItemText } from "@/components/undo/staff-undo-context";

// ADR-860: staff undo and redo. The server keeps each person's history; this
// provider shows it: a snackbar for 5″ after each action, the ↶ ↷ in the top
// bar and the account menu (TopNav), Ctrl/⌘+Z, the 🔒 of money actions and
// the notice when someone else changed the same thing in the meantime.

const noSubscription = () => () => undefined;

/** ⌘ on Apple devices; false while rendering on the server. */
function useMac() {
  return useSyncExternalStore(noSubscription, isMacPlatform, () => false);
}

/** Another modal is open (a form, a sheet): Ctrl/⌘+Z there is not ours. */
function modalOpenOrInside(target: EventTarget | null) {
  if (typeof document === "undefined") return false;
  if (document.querySelector('[role="dialog"][aria-modal="true"]')) return true;
  const element = target as Element | null;
  return Boolean(element && typeof element.closest === "function" && element.closest('[role="dialog"]'));
}

type Direction = "undo" | "redo";

/**
 * Mounted once around the signed-in shell (app/layout.tsx). The tree under it
 * keeps the same shape whether or not the person is staff, so signing in or
 * switching to the social app never remounts the page.
 */
export function StaffUndoProvider({ children }: { children: ReactNode }) {
  const token = useStaffConsoleToken();
  const slug = useOrganizationSlug();
  const t = useTranslations("StaffUndo");
  const describe = useUndoItemText();
  const queryClient = useQueryClient();
  const mac = useMac();
  const [snack, setSnack] = useState<UndoSnack | null>(null);
  // The words screen readers hear; the region stays mounted so the first
  // announcement is not lost.
  const [announcement, setAnnouncement] = useState("");
  const [financeItem, setFinanceItem] = useState<UndoItem | null>(null);
  // Members were told already: the undo waits for «Αναίρεση και διόρθωση».
  const [noticeAsk, setNoticeAsk] = useState<{ item: UndoItem; options: UndoOptions } | null>(null);
  const snackId = useRef(0);
  // Set before the request leaves, so a double tap or a held key sends one.
  const inFlight = useRef(false);
  const enabled = Boolean(token);
  // One history per person and box: the box is part of the key.
  const stateKey = useMemo(() => [...STAFF_UNDO_KEY, slug] as const, [slug]);

  const stateQuery = useQuery({
    queryKey: stateKey,
    queryFn: () => fetchUndoState(token!),
    enabled,
    staleTime: 30_000,
    refetchOnWindowFocus: true,
  });
  const state = (enabled ? stateQuery.data : null) ?? EMPTY_UNDO_STATE;
  const locked = Boolean(state.finance);

  const show = useCallback(
    (kind: UndoSnack["kind"], item: UndoItem | null, notice?: string) => {
      const words = item ? describe(item) : "";
      const text = kind === "notice" ? notice ?? "" : t(kind === "undone" ? "undone" : "done", { item: words });
      snackId.current += 1;
      setSnack({ id: snackId.current, kind, item, text, duration: kind === "notice" ? NOTICE_MS : SNACKBAR_MS });
      // The same words twice in a row still count as a change.
      setAnnouncement((previous) => (previous === text ? `${text} ` : text));
    },
    [describe, t],
  );

  const refreshState = useCallback(() => {
    void queryClient.invalidateQueries({ queryKey: STAFF_UNDO_KEY });
  }, [queryClient]);

  const putState = useCallback(
    (next: UndoState | null | undefined) => {
      if (next) queryClient.setQueryData<UndoState>(stateKey, next);
    },
    [queryClient, stateKey],
  );

  // An action the server offers to undo (api/client.ts reads the header).
  useEffect(() => {
    if (!enabled) return;
    const onOffer = (event: Event) => {
      const item = (event as CustomEvent<UndoItem>).detail;
      if (!item || typeof item.action !== "string" || item.action.startsWith("undo.")) return;
      queryClient.setQueryData<UndoState>(stateKey, (previous) =>
        item.kind === "finance"
          ? { ...(previous ?? EMPTY_UNDO_STATE), redo: null, finance: item }
          : { undo: item, redo: null, finance: null },
      );
      show("done", item);
      refreshState();
    };
    window.addEventListener(UNDO_OFFERED_EVENT, onOffer);
    return () => window.removeEventListener(UNDO_OFFERED_EVENT, onOffer);
  }, [enabled, queryClient, refreshState, show, stateKey]);

  const settle = useCallback(
    (result: UndoResult, direction: Direction) => {
      putState(result.state);
      if (result.done) show(direction === "undo" ? "undone" : "done", result.done);
      // Every screen shows the restored state; the undo state refetches too.
      void queryClient.invalidateQueries();
    },
    [putState, queryClient, show],
  );

  const fail = useCallback(
    (error: unknown, direction: Direction, options: UndoOptions = {}) => {
      const told = direction === "undo" ? noticeConfirmEntry(error) : undefined;
      if (told !== undefined) {
        const item = told ?? state.undo;
        setSnack(null);
        if (item) setNoticeAsk({ item, options: { ...options, expect_id: item.id, confirm_notice: true } });
        return;
      }
      setNoticeAsk(null);
      const notOnTop = notOnTopState(error);
      if (notOnTop !== undefined) {
        putState(notOnTop);
        show("notice", null, t("notOnTop"));
        refreshState();
        return;
      }
      const refusal = undoRefusalOf(error);
      if (refusal) {
        putState(refusal.state);
        show("notice", null, t(direction === "undo" ? "refusedUndo" : "refusedRedo", { reason: refusal.reason }));
        refreshState();
        return;
      }
      const conflict = undoConflictOf(error);
      if (conflict) {
        putState(conflict.state);
        const thing = conflict.entry.label?.trim() || describe(conflict.entry);
        const name = conflict.by_name?.trim();
        const key = direction === "undo" ? "conflictUndo" : "conflictRedo";
        show("notice", null, name ? t(key, { name, thing }) : t(`${key}Anonymous`, { thing }));
        refreshState();
        return;
      }
      const moneyEntry = financeLockedEntry(error);
      if (moneyEntry !== undefined) {
        setSnack(null);
        setFinanceItem(moneyEntry ?? state.finance);
        refreshState();
        return;
      }
      if (isNothingLeft(error)) {
        show("notice", null, t(direction === "undo" ? "goneUndo" : "goneRedo"));
        refreshState();
        return;
      }
      show("notice", null, t("failed"));
    },
    [describe, putState, refreshState, show, state.finance, state.undo, t],
  );

  const undoMutation = useMutation({
    mutationFn: (options: UndoOptions) => undoLast(token ?? "", options),
    onSuccess: (result) => {
      setNoticeAsk(null);
      settle(result, "undo");
    },
    onError: (error, options) => fail(error, "undo", options),
    onSettled: () => {
      inFlight.current = false;
    },
  });
  const redoMutation = useMutation({
    mutationFn: (options: RedoOptions) => redoLast(token ?? "", options),
    onSuccess: (result) => settle(result, "redo"),
    onError: (error) => fail(error, "redo"),
    onSettled: () => {
      inFlight.current = false;
    },
  });
  const busy = undoMutation.isPending || redoMutation.isPending;
  const { mutate: runUndo } = undoMutation;
  const { mutate: runRedo } = redoMutation;

  /** Sends one request at a time, whatever taps or keys arrive meanwhile. */
  const startUndo = useCallback(
    (options: UndoOptions) => {
      if (inFlight.current) return;
      inFlight.current = true;
      runUndo(options);
    },
    [runUndo],
  );

  const requestUndo = useCallback(
    (expectId?: string) => {
      if (inFlight.current) return;
      if (state.finance) {
        setSnack(null);
        setFinanceItem(state.finance);
        return;
      }
      const id = expectId ?? state.undo?.id;
      if (id) startUndo({ expect_id: id });
    },
    [startUndo, state.finance, state.undo],
  );

  const requestRedo = useCallback(
    (expectId?: string) => {
      const id = expectId ?? state.redo?.id;
      if (inFlight.current || !id) return;
      inFlight.current = true;
      runRedo({ expect_id: id });
    },
    [runRedo, state.redo],
  );

  const undoPrevious = useCallback(() => {
    setFinanceItem(null);
    startUndo({ skip_finance: true, ...(state.undo ? { expect_id: state.undo.id } : {}) });
  }, [startUndo, state.undo]);

  // Ctrl/⌘+Z and Ctrl/⌘+Shift+Z (Ctrl+Y); text fields and dialogs keep theirs.
  useEffect(() => {
    if (!enabled) return;
    const onKey = (event: KeyboardEvent) => {
      const kind = undoShortcutOf(event);
      if (!kind || event.repeat || modalOpenOrInside(event.target)) return;
      if (kind === "undo" && (state.undo || state.finance)) {
        event.preventDefault();
        requestUndo(state.undo?.id);
      } else if (kind === "redo" && state.redo) {
        event.preventDefault();
        requestRedo(state.redo.id);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [enabled, requestRedo, requestUndo, state.finance, state.redo, state.undo]);

  const value = useMemo<StaffUndoContextValue>(
    () => ({ enabled, state, locked, busy, mac, requestUndo, requestRedo, describe }),
    [busy, describe, enabled, locked, mac, requestRedo, requestUndo, state],
  );

  return (
    <StaffUndoContext.Provider value={value}>
      {children}
      {/* Staff only: a public page keeps its own status as the only one. */}
      {enabled ? (
        <div role="status" aria-live="polite" aria-atomic="true" className="sr-only" data-testid="undo-live">
          {announcement}
        </div>
      ) : null}
      {enabled && snack ? <UndoSnackbar snack={snack} onExpire={() => setSnack(null)} /> : null}
      {enabled && financeItem ? (
        <FinanceUndoDialog
          item={financeItem}
          previous={state.undo}
          onUndoPrevious={undoPrevious}
          onClose={() => setFinanceItem(null)}
        />
      ) : null}
      {enabled && noticeAsk ? (
        <NoticeUndoDialog
          item={noticeAsk.item}
          busy={undoMutation.isPending}
          onConfirm={() => startUndo(noticeAsk.options)}
          onClose={() => setNoticeAsk(null)}
        />
      ) : null}
    </StaffUndoContext.Provider>
  );
}
