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
  noticeConfirmEntry,
  redoLast,
  undoConflictOf,
  undoLast,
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
  const [financeItem, setFinanceItem] = useState<UndoItem | null>(null);
  // Members were told already: the undo waits for «Αναίρεση και διόρθωση».
  const [noticeAsk, setNoticeAsk] = useState<{ item: UndoItem; options: UndoOptions } | null>(null);
  const snackId = useRef(0);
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

  const show = useCallback((next: Omit<UndoSnack, "id" | "duration"> & { duration?: number }) => {
    snackId.current += 1;
    setSnack({ duration: next.kind === "notice" ? NOTICE_MS : SNACKBAR_MS, ...next, id: snackId.current });
  }, []);

  const refreshState = useCallback(() => {
    void queryClient.invalidateQueries({ queryKey: STAFF_UNDO_KEY });
  }, [queryClient]);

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
      show({ kind: "done", item });
      refreshState();
    };
    window.addEventListener(UNDO_OFFERED_EVENT, onOffer);
    return () => window.removeEventListener(UNDO_OFFERED_EVENT, onOffer);
  }, [enabled, queryClient, refreshState, show, stateKey]);

  const settle = useCallback(
    (result: UndoResult, direction: "undo" | "redo") => {
      queryClient.setQueryData<UndoState>(stateKey, result.state);
      if (result.done) show({ kind: direction === "undo" ? "undone" : "done", item: result.done });
      // Every screen shows the restored state; the undo state refetches too.
      void queryClient.invalidateQueries();
    },
    [queryClient, show, stateKey],
  );

  const fail = useCallback(
    (error: unknown, direction: "undo" | "redo", options: UndoOptions = {}) => {
      const told = direction === "undo" ? noticeConfirmEntry(error) : undefined;
      if (told !== undefined) {
        const item = told ?? state.undo;
        setSnack(null);
        if (item) setNoticeAsk({ item, options: { ...options, confirm_notice: true } });
        return;
      }
      setNoticeAsk(null);
      const conflict = undoConflictOf(error);
      if (conflict) {
        if (conflict.state) queryClient.setQueryData<UndoState>(stateKey, conflict.state);
        const thing = conflict.entry.label?.trim() || describe(conflict.entry);
        const name = conflict.by_name?.trim();
        const key = direction === "undo" ? "conflictUndo" : "conflictRedo";
        show({ kind: "notice", item: null, text: name ? t(key, { name, thing }) : t(`${key}Anonymous`, { thing }) });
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
        show({ kind: "notice", item: null, text: t(direction === "undo" ? "goneUndo" : "goneRedo") });
        refreshState();
        return;
      }
      show({ kind: "notice", item: null, text: t("failed") });
    },
    [describe, queryClient, refreshState, show, state.finance, state.undo, stateKey, t],
  );

  const undoMutation = useMutation({
    mutationFn: (options: UndoOptions) => undoLast(token ?? "", options),
    onSuccess: (result) => {
      setNoticeAsk(null);
      settle(result, "undo");
    },
    onError: (error, options) => fail(error, "undo", options),
  });
  const redoMutation = useMutation({
    mutationFn: () => redoLast(token ?? ""),
    onSuccess: (result) => settle(result, "redo"),
    onError: (error) => fail(error, "redo"),
  });
  const busy = undoMutation.isPending || redoMutation.isPending;

  const requestUndo = useCallback(() => {
    if (busy) return;
    if (state.finance) {
      setSnack(null);
      setFinanceItem(state.finance);
      return;
    }
    if (state.undo) undoMutation.mutate({});
  }, [busy, state.finance, state.undo, undoMutation]);

  const requestRedo = useCallback(() => {
    if (busy || !state.redo) return;
    redoMutation.mutate();
  }, [busy, redoMutation, state.redo]);

  const undoPrevious = useCallback(() => {
    setFinanceItem(null);
    if (!busy) undoMutation.mutate({ skip_finance: true });
  }, [busy, undoMutation]);

  // Ctrl/⌘+Z and Ctrl/⌘+Shift+Z (Ctrl+Y); text fields keep their own undo.
  useEffect(() => {
    if (!enabled) return;
    const onKey = (event: KeyboardEvent) => {
      if (financeItem || noticeAsk) return;
      const kind = undoShortcutOf(event);
      if (kind === "undo" && (state.undo || state.finance)) {
        event.preventDefault();
        requestUndo();
      } else if (kind === "redo" && state.redo) {
        event.preventDefault();
        requestRedo();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [enabled, financeItem, noticeAsk, requestRedo, requestUndo, state.finance, state.redo, state.undo]);

  const value = useMemo<StaffUndoContextValue>(
    () => ({ enabled, state, locked, busy, mac, requestUndo, requestRedo, describe }),
    [busy, describe, enabled, locked, mac, requestRedo, requestUndo, state],
  );

  return (
    <StaffUndoContext.Provider value={value}>
      {children}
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
          onConfirm={() => undoMutation.mutate(noticeAsk.options)}
          onClose={() => setNoticeAsk(null)}
        />
      ) : null}
    </StaffUndoContext.Provider>
  );
}
