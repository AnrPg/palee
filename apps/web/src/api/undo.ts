import { ApiError, apiRequest } from "@/api/client";

// ADR-860: staff undo and redo. The server keeps one linear history per
// person and box; the web only shows what it says. Hand-written types until
// the OpenAPI schema carries these routes.

/** One action in the person's history, as the server names it. */
export type UndoItem = {
  id: string;
  /** The activity-log key, e.g. "attendance.record" (ActivityLog.actions.*). */
  action: string;
  kind: "reversible" | "finance";
  /** What it was done to, e.g. «Μαρία Κ.»; null when there is nothing to name. */
  label: string | null;
  /** The member it was about, for «Άνοιγμα στα Οικονομικά». */
  person_user_id: string | null;
  at: string;
  /** True when the action told members (an undo after 5″ sends a correction). */
  notice?: boolean;
};

export type UndoOptions = {
  /** Undo the newest non-money action under a money one. */
  skip_finance?: boolean;
  /** The person confirmed that members get a short correction. */
  confirm_notice?: boolean;
};

export type UndoState = {
  /** The newest action that can be undone (never a money one). */
  undo: UndoItem | null;
  /** The newest undone action that can be done again. */
  redo: UndoItem | null;
  /** Set when the newest action of all is a money action (the 🔒). */
  finance: UndoItem | null;
};

export type UndoResult = { state: UndoState; done: UndoItem };

export type UndoConflictDetails = {
  entry: UndoItem;
  by_name?: string;
  by_action?: string;
  at?: string;
  state?: UndoState;
};

export const EMPTY_UNDO_STATE: UndoState = { undo: null, redo: null, finance: null };
export const STAFF_UNDO_KEY = ["staff", "undo"] as const;

function normalizeState(state: Partial<UndoState> | null | undefined): UndoState {
  return { undo: state?.undo ?? null, redo: state?.redo ?? null, finance: state?.finance ?? null };
}

export async function fetchUndoState(token: string): Promise<UndoState> {
  const response = await apiRequest<{ state?: Partial<UndoState> }>("/staff/undo", { token });
  return normalizeState(response?.state);
}

export async function undoLast(token: string, options: UndoOptions = {}): Promise<UndoResult> {
  const response = await apiRequest<UndoResult>("/staff/undo", {
    method: "POST",
    token,
    body: {
      ...(options.skip_finance ? { skip_finance: true } : {}),
      ...(options.confirm_notice ? { confirm_notice: true } : {}),
    },
  });
  return { state: normalizeState(response?.state), done: response.done };
}

export async function redoLast(token: string): Promise<UndoResult> {
  const response = await apiRequest<UndoResult>("/staff/redo", { method: "POST", token, body: {} });
  return { state: normalizeState(response?.state), done: response.done };
}

/** The 409 `undo_conflict` details, or null for any other error. */
export function undoConflictOf(error: unknown): UndoConflictDetails | null {
  if (!(error instanceof ApiError) || error.payload.code !== "undo_conflict") return null;
  const details = error.payload.details as UndoConflictDetails | undefined;
  return details?.entry ? details : null;
}

/**
 * For the 409 `finance_locked` answer (the newest action is a money one): the
 * money action, or null when the answer does not name it. undefined for any
 * other error.
 */
export function financeLockedEntry(error: unknown): UndoItem | null | undefined {
  return entryOf(error, "finance_locked");
}

/**
 * For the 409 `notice_confirm_required` answer (members were told and the
 * 5″ have passed): the action, or null when the answer does not name it.
 * undefined for any other error.
 */
export function noticeConfirmEntry(error: unknown): UndoItem | null | undefined {
  return entryOf(error, "notice_confirm_required");
}

function entryOf(error: unknown, code: string): UndoItem | null | undefined {
  if (!(error instanceof ApiError) || error.payload.code !== code) return undefined;
  return (error.payload.details as { entry?: UndoItem } | undefined)?.entry ?? null;
}

/** True when there was nothing left to undo or redo (someone else's tab got there first). */
export function isNothingLeft(error: unknown) {
  return error instanceof ApiError && (error.payload.code === "nothing_to_undo" || error.payload.code === "nothing_to_redo");
}
