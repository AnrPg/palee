"use client";

import { useTranslations } from "next-intl";
import { createContext, useCallback, useContext } from "react";

import { EMPTY_UNDO_STATE, type UndoItem, type UndoState } from "@/api/undo";
import { actionMessageKey, composeItemText } from "@/lib/staff-undo";

export type StaffUndoContextValue = {
  /** False for anyone outside the staff console: nothing is shown. */
  enabled: boolean;
  state: UndoState;
  /** The newest action is a money one: «🔒 Αναίρεση» explains instead. */
  locked: boolean;
  busy: boolean;
  /** ⌘ instead of Ctrl in the hints. */
  mac: boolean;
  /** Undo `expectId` (the entry the person sees); the server refuses another one. */
  requestUndo: (expectId?: string) => void;
  requestRedo: (expectId?: string) => void;
  /** «Κατέγραψε παρουσία · Μαρία Κ.» */
  describe: (item: UndoItem) => string;
};

const DISABLED: StaffUndoContextValue = {
  enabled: false,
  state: EMPTY_UNDO_STATE,
  locked: false,
  busy: false,
  mac: false,
  requestUndo: () => undefined,
  requestRedo: () => undefined,
  describe: () => "",
};

export const StaffUndoContext = createContext<StaffUndoContextValue>(DISABLED);

/** ADR-860: the staff undo state and actions; disabled outside the staff console. */
export function useStaffUndo() {
  return useContext(StaffUndoContext);
}

/** The words of an item, from the activity-log catalog (ADR-760). */
export function useUndoItemText() {
  const log = useTranslations("ActivityLog");
  const t = useTranslations("StaffUndo");
  return useCallback(
    (item: UndoItem) => {
      const key = actionMessageKey(item.action);
      const action = key && log.has(key) ? log(key) : t("unknownAction");
      return composeItemText(action, item.label);
    },
    [log, t],
  );
}
