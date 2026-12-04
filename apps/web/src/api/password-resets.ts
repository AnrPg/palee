import { apiRequest } from "@/api/client";
import type { operations } from "@/api/generated/schema";

/**
 * ADR-187: the handler side of password recovery. The vendor, the boxes'
 * owner/admin/front desk and the person's coach see the requests they can
 * handle, claim one, check it is really the person off-app and mail them a
 * one-time reset link from their own mailbox.
 */
type Json<Op extends keyof operations> = operations[Op] extends {
  responses: { 200: { content: { "application/json": infer Body } } };
}
  ? Body
  : never;

export type PasswordResetInbox = Json<"PaleeWeb.PasswordRecoveryController.inbox">;
export type PasswordResetRequest = PasswordResetInbox["requests"][number];
export type PasswordResetState = PasswordResetRequest["state"];
export type PasswordResetLink = Json<"PaleeWeb.PasswordRecoveryController.issue_link">;
export type PasswordResetLogEntry = Json<"PaleeWeb.PasswordRecoveryController.log">["entries"][number];
/** ADR-1030: what the holder did so far, for the other handlers' notice. */
export type PasswordResetHandling = NonNullable<PasswordResetRequest["handling"]>;

export const PASSWORD_RESETS_KEY = ["password-resets"] as const;
/** ADR-1030: one request, open, archived or closed (the log opens any). */
export const passwordResetKey = (id: string) => [...PASSWORD_RESETS_KEY, "one", id] as const;
export const PASSWORD_RESET_LOG_KEY = ["platform", "password-reset-log"] as const;

const path = (id: string, action: string) => `/password-resets/${encodeURIComponent(id)}/${action}`;

export function fetchPasswordResets(token: string) {
  return apiRequest<PasswordResetInbox>("/password-resets", { token, scope: "account" });
}

export function fetchPasswordReset(token: string, id: string) {
  return apiRequest<{ request: PasswordResetRequest }>(`/password-resets/${encodeURIComponent(id)}`, {
    token,
    scope: "account",
  });
}

/**
 * ADR-1030: take over a request someone else holds, at once. `expectedHolderId`
 * is the holder the viewer saw; if it changed hands since, the API answers 409
 * `holder_changed` and nothing changes.
 */
export function takeOverPasswordReset(token: string, id: string, expectedHolderId?: string | null) {
  return apiRequest<{ request: PasswordResetRequest }>(path(id, "take-over"), {
    method: "POST",
    token,
    scope: "account",
    body: expectedHolderId ? { expected_holder_id: expectedHolderId } : {},
  });
}

export function claimPasswordReset(token: string, id: string) {
  return apiRequest<{ request: PasswordResetRequest }>(path(id, "claim"), { method: "POST", token, scope: "account" });
}

export function releasePasswordReset(token: string, id: string) {
  return apiRequest<{ request: PasswordResetRequest }>(path(id, "release"), { method: "POST", token, scope: "account" });
}

export function issuePasswordResetLink(token: string, id: string) {
  return apiRequest<PasswordResetLink>(path(id, "link"), { method: "POST", token, scope: "account" });
}

export function rejectPasswordReset(token: string, id: string) {
  return apiRequest<void>(path(id, "reject"), { method: "POST", token, scope: "account" });
}

export function dismissPasswordReset(token: string, id: string) {
  return apiRequest<void>(path(id, "dismiss"), { method: "POST", token, scope: "account" });
}

/** ADR-1030: out of the viewer's own list; stays in the log and can be reopened. */
export function archivePasswordReset(token: string, id: string) {
  return apiRequest<void>(path(id, "archive"), { method: "POST", token, scope: "account" });
}

/** ADR-1030: back to the viewer's list, or a rejected/dismissed request opened again. */
export function reopenPasswordReset(token: string, id: string) {
  return apiRequest<{ request: PasswordResetRequest }>(path(id, "reopen"), { method: "POST", token, scope: "account" });
}

export function fetchPasswordResetLog(token: string) {
  return apiRequest<{ entries: PasswordResetLogEntry[] }>("/platform/password-reset-log", { token, scope: "account" });
}
