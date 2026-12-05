import { isNative } from "@/lib/platform";
import { nativeFetch } from "@/lib/platform/native-http";

const API_BASE_URL = process.env.NEXT_PUBLIC_API_BASE_URL ?? "/api";
export const SELECTED_ORGANIZATION_SLUG_KEY = "palee:selected-organization-slug";
export const SESSION_UPDATED_EVENT = "palee:session-updated";
export const SESSION_EXPIRED_EVENT = "palee:session-expired";
/**
 * ADR-184: a business in demo mode tried to go live (403
 * `business_not_activated`). The demo-mode host shows one friendly notice.
 */
export const BUSINESS_NOT_ACTIVATED_EVENT = "palee:business-not-activated";
export const BUSINESS_NOT_ACTIVATED_CODE = "business_not_activated";
/**
 * ADR-860: a mutating staff answer that the server offers to undo carries
 * `x-palee-undo` (URI-encoded JSON of an `UndoItem`, see api/undo.ts); the
 * staff undo provider listens for this event to show its snackbar.
 */
export const UNDO_OFFERED_EVENT = "palee:undo-offered";

type SessionTokens = {
  access_token: string;
};

type SessionSnapshot = {
  tokens: SessionTokens | null;
  currentUser: unknown | null;
};

type SessionExpiredDetail = {
  reason: "missing_refresh_token" | "refresh_failed";
};

export type ApiErrorPayload = {
  code?: string;
  params?: Record<string, unknown>;
  error?: string;
  errors?: Record<string, unknown>;
  /** Extra structured detail for some codes (e.g. ADR-180 `invalid_text_sections`). */
  details?: Record<string, unknown>;
  diagnostics?: Array<{
    code: string;
    severity: "error" | "warning";
    line: number;
    column: number;
    params: Record<string, unknown>;
  }>;
  future_class_count?: number;
};

export class ApiError extends Error {
  status: number;
  payload: ApiErrorPayload;

  constructor(status: number, message: string, payload: ApiErrorPayload) {
    super(message);
    this.name = "ApiError";
    this.status = status;
    this.payload = payload;
  }
}

/**
 * A successful answer without a field the API contract promises (an older or
 * newer server mid-deploy, or a stub that left it out). Raised by
 * `requiredField` so a read fails as an error the screen can show, instead of
 * handing `undefined` to a query or a component.
 */
export class ApiContractError extends Error {
  field: string;

  constructor(field: string) {
    super(`The server's answer has no "${field}".`);
    this.name = "ApiContractError";
    this.field = field;
  }
}

/** The value of a field the contract requires; see `ApiContractError`. */
export function requiredField<T>(value: T | undefined, field: string): T {
  if (value === undefined) throw new ApiContractError(field);
  return value;
}

type ApiRequestOptions = {
  method?: "GET" | "POST" | "PATCH" | "PUT" | "DELETE";
  token?: string | null;
  body?: unknown;
  /**
   * "text" returns the raw body of a successful response (e.g. a printable HTML document);
   * "blob" returns it as a Blob (a PDF, a ZIP or an export file to save).
   */
  responseType?: "json" | "text" | "blob";
  /** Cancels the request (react-query passes one so stale searches stop). */
  signal?: AbortSignal;
  /** Lets the request outlive the page (a last analytics batch sent while the tab closes). */
  keepalive?: boolean;
  /**
   * ADR-1090: inside the store apps, send through the native HTTP stack, which
   * Android does not throttle in the background (live location). Ignored on
   * the web and for uploads.
   */
  native?: boolean;
  /**
   * `"account"` sends the path as is, never under `/org/:slug`: the account
   * read model (ADR-162) shares paths such as `/me/history` and
   * `/me/progress` with their older per-gym versions.
   */
  scope?: "tenant" | "account";
  /** Extra request headers (ADR-208: the sign-in device id). */
  headers?: Record<string, string>;
  /**
   * How long to wait for the server to start answering before giving up with
   * a RequestTimeoutError. Defaults to REQUEST_TIMEOUT_MS; uploads (FormData)
   * and keepalive sends default to no limit. 0 turns the limit off.
   */
  timeoutMs?: number;
};

/**
 * How long a request may wait for the server to start answering. iOS WebKit
 * can leave a fetch pending forever (a connection the phone dropped while the
 * app was in the background, or a stalled HTTP/2 stream after resume); without
 * a limit, anything waiting on it, such as the start-up splash, waits forever.
 */
export const REQUEST_TIMEOUT_MS = 30_000;
/** The same limit for the refresh of the access token, which every request may wait on. */
export const REFRESH_TIMEOUT_MS = 10_000;

/**
 * A request the server never started answering in time. A TypeError, like the
 * browser's own network failures, so the offline handling treats it as one.
 */
export class RequestTimeoutError extends TypeError {
  constructor(readonly path: string, readonly timeoutMs: number) {
    super(`Request to ${path} timed out after ${timeoutMs} ms`);
    this.name = "RequestTimeoutError";
  }
}

/**
 * fetch() that gives up when the response headers have not arrived within
 * `timeoutMs` (0: never). The caller's own signal still cancels it as before
 * (an AbortError); only the time limit turns into a RequestTimeoutError.
 * Built by hand, not with AbortSignal.any/timeout: iOS before 17.4 has neither.
 */
async function fetchWithTimeout(
  url: string,
  init: RequestInit,
  timeoutMs: number,
  label: string,
): Promise<Response> {
  if (!timeoutMs || timeoutMs <= 0 || typeof AbortController === "undefined") return fetch(url, init);

  const controller = new AbortController();
  const callerSignal = init.signal ?? undefined;
  let timedOut = false;
  const abortFromCaller = () => controller.abort(callerSignal?.reason);
  if (callerSignal?.aborted) controller.abort(callerSignal.reason);
  else callerSignal?.addEventListener("abort", abortFromCaller, { once: true });
  const timer = setTimeout(() => {
    timedOut = true;
    controller.abort();
  }, timeoutMs);

  try {
    return await fetch(url, { ...init, signal: controller.signal });
  } catch (error) {
    if (timedOut) throw new RequestTimeoutError(label, timeoutMs);
    throw error;
  } finally {
    clearTimeout(timer);
    callerSignal?.removeEventListener("abort", abortFromCaller);
  }
}

function organizationSlugFromPath() {
  if (typeof window === "undefined") return null;
  return window.location.pathname.match(/^\/org\/([^/]+)/)?.[1] ?? null;
}

function selectedOrganizationSlug() {
  if (typeof window === "undefined") return null;
  try {
    return window.localStorage.getItem(SELECTED_ORGANIZATION_SLUG_KEY);
  } catch {
    return null;
  }
}

function organizationSlugFromToken(token?: string | null) {
  if (!token || typeof window === "undefined") return null;

  try {
    const payload = token.split(".")[1];
    if (!payload) return null;
    const normalized = payload.replace(/-/g, "+").replace(/_/g, "/");
    const padded = normalized.padEnd(normalized.length + ((4 - (normalized.length % 4)) % 4), "=");
    const claims = JSON.parse(window.atob(padded)) as {
      memberships?: Array<{ organization_slug?: unknown }>;
    };
    const slug = claims.memberships?.[0]?.organization_slug;
    return typeof slug === "string" && slug.length > 0 ? slug : null;
  } catch {
    return null;
  }
}

function organizationSlugForRequest(token?: string | null) {
  return organizationSlugFromPath() ?? selectedOrganizationSlug() ?? organizationSlugFromToken(token);
}

/** The organization a tenant-scoped request would target right now. */
export function currentOrganizationSlug(token?: string | null) {
  return organizationSlugForRequest(token);
}

const TENANT_SCOPED_PREFIXES = [
  "/admin",
  "/anatomy/nodes",
  "/bookings",
  "/challenges",
  "/class-timers",
  "/check-ins",
  "/landing",
  "/locations",
  "/me/appointments",
  // ADR-346: the member's «Αυτόματα μηνύματα» of their box.
  "/me/automatic-messages",
  "/me/corporate-enrollment",
  "/me/documents",
  "/me/entitlement",
  "/me/finance",
  "/me/form-reviews",
  "/me/goal-feedback",
  "/me/history",
  "/me/home-location",
  "/me/roles",
  "/me/invoices",
  "/me/refund-receipts",
  "/me/nutrition-plan",
  "/me/progress",
  "/me/reviews",
  // ADR-355: Google review asks of the member's box.
  "/me/review-ask",
  "/me/review-asks",
  // ADR-386: the box's in-app reviews.
  "/me/box-review",
  "/me/box-reviews",
  "/me/search/users",
  "/me/seasons",
  "/me/threads",
  "/me/training-log",
  // ADR-850: «Πώς πήγε;» of a class.
  "/me/classes",
  "/me/workouts",
  "/my-workouts",
  "/schedule",
  "/staff",
  "/me/videos",
];

function pathMatchesPrefix(path: string, prefix: string) {
  return path === prefix || path.startsWith(`${prefix}/`) || path.startsWith(`${prefix}?`);
}

function isMemberWorkoutPath(path: string) {
  if (!pathMatchesPrefix(path, "/workouts")) return false;
  return !/^\/workouts\/[^/?]+\/timer-sequence(?:\?|$)/.test(path);
}

function isTenantScopedRequest(path: string) {
  return (
    TENANT_SCOPED_PREFIXES.some((prefix) => pathMatchesPrefix(path, prefix)) ||
    isMemberWorkoutPath(path)
  );
}

function tenantScopedPath(path: string, organizationSlug: string | null) {
  if (!organizationSlug) return path;
  if (path === "/org" || path.startsWith("/org/")) return path;

  if (!isTenantScopedRequest(path)) return path;

  return `/org/${organizationSlug}${path}`;
}

function rememberOrganizationSlug(slug: string) {
  if (typeof window === "undefined") return;

  try {
    window.localStorage.setItem(SELECTED_ORGANIZATION_SLUG_KEY, slug);
  } catch {}
}

// ADR-122: the API resolves a retired organization slug transparently and
// names the current one in this header. A remembered selection that still
// holds the retired slug is updated so later requests use the new one.
export const CANONICAL_ORGANIZATION_SLUG_HEADER = "x-organization-canonical-slug";

function rememberCanonicalOrganizationSlug(response: Response, requestedSlug: string | null) {
  const canonicalSlug = response.headers?.get?.(CANONICAL_ORGANIZATION_SLUG_HEADER);
  if (!canonicalSlug || !requestedSlug || canonicalSlug === requestedSlug) return;
  if (selectedOrganizationSlug() === requestedSlug) rememberOrganizationSlug(canonicalSlug);
}

let refreshPromise: Promise<string | null> | null = null;
/** How long a refresh waits for another tab's refresh lock before going ahead without it. */
export const REFRESH_LOCK_WAIT_MS = 5_000;
let sessionUser: unknown | null = null;
let latestSharedAccessToken: string | null = null;
let sessionChannel: BroadcastChannel | null = null;
let membershipSlugPromise: Promise<string | null> | null = null;

async function fetchMembershipOrganizationSlug(token: string) {
  // Best effort: a request with no known gym goes without one rather than wait.
  const response = await fetchWithTimeout(
    `${API_BASE_URL}/memberships`,
    {
      method: "GET",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`,
      },
      credentials: "same-origin",
    },
    REFRESH_TIMEOUT_MS,
    "/memberships",
  ).catch(() => null);
  if (!response) return null;

  if (!response.ok) return null;

  const memberships = (await response.json().catch(() => [])) as Array<{
    organization?: { slug?: unknown };
    role?: unknown;
  }>;
  const adminMembership =
    memberships.find((membership) =>
      ["owner", "admin", "coach"].includes(String(membership.role)),
    ) ?? memberships[0];
  const slug = adminMembership?.organization?.slug;

  if (typeof slug !== "string" || slug.length === 0) return null;

  rememberOrganizationSlug(slug);
  return slug;
}

async function resolveOrganizationSlugForRequest(path: string, token?: string | null) {
  const knownSlug = organizationSlugForRequest(token);

  if (knownSlug || !token || !isTenantScopedRequest(path)) {
    return knownSlug;
  }

  membershipSlugPromise ??= fetchMembershipOrganizationSlug(token);

  try {
    return await membershipSlugPromise;
  } finally {
    membershipSlugPromise = null;
  }
}

function getSessionChannel() {
  if (typeof window === "undefined" || !("BroadcastChannel" in window)) return null;
  if (sessionChannel) return sessionChannel;

  sessionChannel = new BroadcastChannel("palee-session-v1");
  sessionChannel.addEventListener("message", (event: MessageEvent<{ access_token?: string; signed_out?: boolean }>) => {
    if (event.data?.signed_out) {
      latestSharedAccessToken = null;
      broadcastSessionUpdate({ tokens: null, currentUser: null });
      return;
    }
    const accessToken = event.data?.access_token;
    if (!accessToken) return;
    latestSharedAccessToken = accessToken;
    broadcastSessionUpdate({ tokens: { access_token: accessToken }, currentUser: sessionUser });
  });
  return sessionChannel;
}

export function broadcastSessionSignOut() {
  latestSharedAccessToken = null;
  getSessionChannel()?.postMessage({ signed_out: true });
}

export function setApiSessionUser(user: unknown | null) {
  sessionUser = user;
}

function tokenExpiresSoon(token: string, leewaySeconds = 30): boolean {
  const [, payload] = token.split(".");
  if (!payload || typeof window === "undefined") return false;

  try {
    const normalized = payload.replace(/-/g, "+").replace(/_/g, "/");
    const padded = normalized.padEnd(normalized.length + ((4 - (normalized.length % 4)) % 4), "=");
    const claims = JSON.parse(window.atob(padded)) as { exp?: unknown };

    return typeof claims.exp === "number" && claims.exp <= Math.floor(Date.now() / 1000) + leewaySeconds;
  } catch {
    return false;
  }
}

function broadcastSessionUpdate(snapshot: SessionSnapshot) {
  if (typeof window === "undefined") return;

  window.dispatchEvent(
    new CustomEvent<SessionSnapshot>(SESSION_UPDATED_EVENT, {
      detail: snapshot,
    }),
  );
}

function broadcastSessionExpired(detail: SessionExpiredDetail) {
  if (typeof window === "undefined") return;

  window.dispatchEvent(
    new CustomEvent<SessionExpiredDetail>(SESSION_EXPIRED_EVENT, {
      detail,
    }),
  );
}

async function refreshAccessToken(): Promise<string | null> {
  if (refreshPromise) return refreshPromise;

  const performRefresh = async () => {
    if (latestSharedAccessToken && !tokenExpiresSoon(latestSharedAccessToken, 60)) {
      return latestSharedAccessToken;
    }

    // A refresh that hangs would hold every request of the tab (they all
    // share refreshPromise): it fails as a network error instead, which does
    // not sign the person out.
    const response = await fetchWithTimeout(
      `${API_BASE_URL}/auth/refresh`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        credentials: "same-origin",
      },
      REFRESH_TIMEOUT_MS,
      "/auth/refresh",
    );

    if (!response.ok) {
      broadcastSessionExpired({ reason: "refresh_failed" });
      broadcastSessionUpdate({ tokens: null, currentUser: null });
      return null;
    }

    const refreshedTokens = (await response.json()) as SessionTokens;
    latestSharedAccessToken = refreshedTokens.access_token;
    getSessionChannel()?.postMessage(refreshedTokens);

    broadcastSessionUpdate({
      tokens: refreshedTokens,
      currentUser: sessionUser,
    });

    return refreshedTokens.access_token;
  };

  refreshPromise = (async () => {
    if (typeof navigator !== "undefined" && navigator.locks) {
      // The lock only keeps two tabs from rotating the cookie at once. A tab
      // the phone froze while holding it (iOS suspends background tabs) must
      // not hold this one forever: after a short wait, refresh without it.
      const lockWait = new AbortController();
      const timer = setTimeout(() => lockWait.abort(), REFRESH_LOCK_WAIT_MS);
      try {
        return await navigator.locks.request(
          "palee-refresh-cookie",
          { signal: lockWait.signal },
          async () => {
            clearTimeout(timer);
            return await performRefresh();
          },
        );
      } catch (error) {
        if (!lockWait.signal.aborted) throw error;
        return await performRefresh();
      } finally {
        clearTimeout(timer);
      }
    }

    return await performRefresh();
  })();

  try {
    return await refreshPromise;
  } finally {
    refreshPromise = null;
  }
}

export async function apiRequest<T>(
  path: string,
  options: ApiRequestOptions = {},
  allowRefresh = true,
): Promise<T> {
  getSessionChannel();
  const token =
    allowRefresh && options.token && tokenExpiresSoon(options.token)
      ? (await refreshAccessToken()) ?? options.token
      : options.token;
  const organizationSlug =
    options.scope === "account" ? null : await resolveOrganizationSlugForRequest(path, token);
  const requestPath = tenantScopedPath(path, organizationSlug);

  // A FormData body (a file upload, ADR-254) goes as multipart: the browser sets its boundary.
  const multipart = typeof FormData !== "undefined" && options.body instanceof FormData;
  const timeoutMs = options.timeoutMs ?? (multipart || options.keepalive ? 0 : REQUEST_TIMEOUT_MS);
  const headers = {
    ...(multipart ? {} : { "Content-Type": "application/json" }),
    ...(token ? { Authorization: `Bearer ${token}` } : {}),
    ...(organizationSlug ? { "X-Organization-Slug": organizationSlug } : {}),
    ...options.headers,
  };
  const response =
    options.native && !multipart && isNative()
      ? await nativeFetch(`${API_BASE_URL}${requestPath}`, { method: options.method ?? "GET", headers, body: options.body, timeoutMs })
      : await fetchWithTimeout(`${API_BASE_URL}${requestPath}`, {
          method: options.method ?? "GET",
          headers,
          body: multipart ? (options.body as FormData) : options.body ? JSON.stringify(options.body) : undefined,
          credentials: "same-origin",
          signal: options.signal,
          ...(options.keepalive ? { keepalive: true } : {}),
        }, timeoutMs, requestPath);

  rememberCanonicalOrganizationSlug(response, organizationSlug);

  if (response.status === 401 && allowRefresh && token) {
    const refreshedToken = await refreshAccessToken();

    if (refreshedToken) {
      return apiRequest<T>(
        path,
        {
          ...options,
          token: refreshedToken,
        },
        false,
      );
    }
  }

  if (options.responseType === "text" && response.ok) {
    return (await response.text()) as T;
  }

  if (options.responseType === "blob" && response.ok) {
    return (await response.blob()) as T;
  }

  const payload = (await response.json().catch(() => ({}))) as T | ApiErrorPayload;

  if (!response.ok) {
    const message =
      typeof payload === "object" && payload !== null && "error" in payload && typeof payload.error === "string"
        ? payload.error
        : typeof payload === "object" &&
            payload !== null &&
            "errors" in payload &&
            payload.errors &&
            Object.keys(payload.errors).length > 0
          ? formatFieldErrors(payload.errors)
        : `Request failed with status ${response.status}`;

    const errorPayload = (payload as ApiErrorPayload) ?? {};
    if (errorPayload.code === BUSINESS_NOT_ACTIVATED_CODE && typeof window !== "undefined") {
      window.dispatchEvent(new CustomEvent(BUSINESS_NOT_ACTIVATED_EVENT));
    }
    throw new ApiError(response.status, message, errorPayload);
  }

  announceUndoOffer(response);

  if (response.status === 204) {
    return undefined as T;
  }

  return payload as T;
}

/** ADR-860: passes the server's undo offer on to the page; never throws. */
function announceUndoOffer(response: Response) {
  if (typeof window === "undefined") return;
  try {
    const value = response.headers?.get?.("x-palee-undo");
    if (!value) return;
    const item = JSON.parse(decodeURIComponent(value)) as unknown;
    if (!item || typeof item !== "object") return;
    window.dispatchEvent(new CustomEvent(UNDO_OFFERED_EVENT, { detail: item }));
  } catch {
    // A malformed offer only means no snackbar.
  }
}

function formatFieldErrors(errors: Record<string, unknown>) {
  const messages = flattenFieldErrors(errors);

  if (messages.length === 0) {
    return "Validation failed";
  }

  return messages.join(" | ");
}

function flattenFieldErrors(errors: unknown, path = ""): string[] {
  if (Array.isArray(errors)) {
    return errors.map((message) => formatErrorMessage(path, message));
  }

  if (typeof errors === "string") {
    return [formatErrorMessage(path, errors)];
  }

  if (errors && typeof errors === "object") {
    return Object.entries(errors as Record<string, unknown>).flatMap(([field, value]) => {
      const nextPath = path ? `${path}.${field}` : field;
      return flattenFieldErrors(value, nextPath);
    });
  }

  if (errors == null) {
    return [];
  }

  return [formatErrorMessage(path, String(errors))];
}

function formatErrorMessage(path: string, message: unknown) {
  const text = typeof message === "string" ? message : JSON.stringify(message);
  return path ? `${path}: ${text}` : text;
}
