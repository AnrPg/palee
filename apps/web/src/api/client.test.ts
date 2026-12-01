import { afterEach, describe, expect, it, vi } from "vitest";

import {
  apiRequest,
  REFRESH_LOCK_WAIT_MS,
  REQUEST_TIMEOUT_MS,
  RequestTimeoutError,
  SELECTED_ORGANIZATION_SLUG_KEY,
  UNDO_OFFERED_EVENT,
} from "@/api/client";

describe("ADR-860 undo offers", () => {
  afterEach(() => {
    vi.restoreAllMocks();
    window.localStorage.clear();
  });

  it("announces an x-palee-undo header as palee:undo-offered and ignores a malformed one", async () => {
    window.localStorage.setItem(SELECTED_ORGANIZATION_SLUG_KEY, "box");
    const item = { id: "u1", action: "attendance.record", kind: "reversible", label: "Μαρία Κ.", person_user_id: "p1", at: "2026-11-30T10:00:00Z" };
    const offers: unknown[] = [];
    const listener = (event: Event) => offers.push((event as CustomEvent).detail);
    window.addEventListener(UNDO_OFFERED_EVENT, listener);
    vi.spyOn(window, "fetch")
      .mockResolvedValueOnce(
        new Response(JSON.stringify({ ok: true }), { status: 200, headers: { "x-palee-undo": encodeURIComponent(JSON.stringify(item)) } }),
      )
      .mockResolvedValueOnce(new Response(JSON.stringify({ ok: true }), { status: 200, headers: { "x-palee-undo": "%E0%A4%A" } }))
      .mockResolvedValueOnce(new Response(null, { status: 204 }));

    await apiRequest("/admin/schedule/slots/s1/attendance/p1", { token: "token", method: "POST", body: {} });
    await expect(apiRequest("/admin/users", { token: "token", method: "POST", body: {} })).resolves.toEqual({ ok: true });
    await apiRequest("/admin/users/p1", { token: "token", method: "DELETE" });
    window.removeEventListener(UNDO_OFFERED_EVENT, listener);

    expect(offers).toEqual([item]);
  });
});

describe("apiRequest tenant headers", () => {
  afterEach(() => {
    vi.restoreAllMocks();
    window.localStorage.clear();
    window.history.replaceState(null, "", "/");
  });

  it("sends a FormData body as multipart, without a JSON content type (ADR-254)", async () => {
    window.history.replaceState(null, "", "/org/atlas-gym/admin");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 201 }),
    );
    const form = new FormData();
    form.append("file", new Blob(["a,b\n1,2"], { type: "text/csv" }), "people.csv");

    await apiRequest<{ ok: boolean }>("/admin/imports", { token: "token", method: "POST", body: form });

    const init = fetchMock.mock.calls[0]![1] as RequestInit;
    expect(init.body).toBe(form);
    expect(init.headers).not.toHaveProperty("Content-Type");
    expect(init.headers).toHaveProperty("Authorization", "Bearer token");
  });

  it("uses the organization slug from /org paths", async () => {
    window.history.replaceState(null, "", "/org/atlas-gym/admin");
    window.localStorage.setItem(SELECTED_ORGANIZATION_SLUG_KEY, "stored-gym");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );

    await apiRequest<{ ok: boolean }>("/admin/users", { token: "token" });

    expect(fetchMock).toHaveBeenCalledWith(
      "/api/org/atlas-gym/admin/users",
      expect.objectContaining({
        headers: expect.objectContaining({ "X-Organization-Slug": "atlas-gym" }),
      }),
    );
  });

  it("replaces a remembered retired slug with the canonical slug the API names (ADR-122)", async () => {
    window.history.replaceState(null, "", "/admin/users");
    window.localStorage.setItem(SELECTED_ORGANIZATION_SLUG_KEY, "old-gym");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), {
        status: 200,
        headers: { "x-organization-canonical-slug": "new-gym" },
      }),
    );

    await apiRequest<{ ok: boolean }>("/admin/users", { token: "token" });
    expect(fetchMock).toHaveBeenLastCalledWith("/api/org/old-gym/admin/users", expect.anything());
    expect(window.localStorage.getItem(SELECTED_ORGANIZATION_SLUG_KEY)).toBe("new-gym");

    await apiRequest<{ ok: boolean }>("/admin/users", { token: "token" });
    expect(fetchMock).toHaveBeenLastCalledWith("/api/org/new-gym/admin/users", expect.anything());
  });

  it("falls back to the selected organization for global admin pages", async () => {
    window.history.replaceState(null, "", "/admin/users");
    window.localStorage.setItem(SELECTED_ORGANIZATION_SLUG_KEY, "selected-gym");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );

    await apiRequest<{ ok: boolean }>("/admin/users", { token: "token" });

    expect(fetchMock).toHaveBeenCalledWith(
      "/api/org/selected-gym/admin/users",
      expect.objectContaining({
        headers: expect.objectContaining({ "X-Organization-Slug": "selected-gym" }),
      }),
    );
  });

  it("falls back to the token membership when no selected organization is stored", async () => {
    window.history.replaceState(null, "", "/admin/users");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );
    const payload = window.btoa(JSON.stringify({
      memberships: [{ organization_slug: "token-gym" }],
    }));

    await apiRequest<{ ok: boolean }>("/admin/users", { token: `header.${payload}.signature` });

    expect(fetchMock).toHaveBeenCalledWith(
      "/api/org/token-gym/admin/users",
      expect.objectContaining({
        headers: expect.objectContaining({ "X-Organization-Slug": "token-gym" }),
      }),
    );
  });

  it("does not rewrite the path when no organization slug can be resolved", async () => {
    window.history.replaceState(null, "", "/admin/users");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );

    await apiRequest<{ ok: boolean }>("/admin/users", { token: null });

    expect(fetchMock).toHaveBeenCalledWith("/api/admin/users", expect.anything());
  });

  it("hydrates the selected organization before tenant admin requests without a path slug", async () => {
    window.history.replaceState(null, "", "/admin/workouts/new");
    const fetchMock = vi.spyOn(window, "fetch")
      .mockResolvedValueOnce(
        new Response(
          JSON.stringify([
            { role: "admin", organization: { slug: "palee-method" } },
          ]),
          { status: 200 },
        ),
      )
      .mockResolvedValueOnce(new Response(JSON.stringify({ draft: { id: "draft-1" } }), { status: 201 }));

    await apiRequest<{ draft: { id: string } }>("/admin/workouts", {
      method: "POST",
      token: "token",
    });

    expect(fetchMock).toHaveBeenNthCalledWith(
      1,
      "/api/memberships",
      expect.objectContaining({
        headers: expect.objectContaining({ Authorization: "Bearer token" }),
      }),
    );
    expect(fetchMock).toHaveBeenNthCalledWith(
      2,
      "/api/org/palee-method/admin/workouts",
      expect.objectContaining({
        method: "POST",
        headers: expect.objectContaining({ "X-Organization-Slug": "palee-method" }),
      }),
    );
    expect(window.localStorage.getItem(SELECTED_ORGANIZATION_SLUG_KEY)).toBe("palee-method");
  });

  it("hydrates the selected organization before tenant member finance requests", async () => {
    window.history.replaceState(null, "", "/admin/workouts/new");
    const fetchMock = vi.spyOn(window, "fetch")
      .mockResolvedValueOnce(
        new Response(
          JSON.stringify([
            { role: "member", organization: { slug: "palee-method" } },
          ]),
          { status: 200 },
        ),
      )
      .mockResolvedValueOnce(new Response(JSON.stringify({ credit_balance: 0 }), { status: 200 }));

    await apiRequest<{ credit_balance: number }>("/me/finance", { token: "token" });

    expect(fetchMock).toHaveBeenNthCalledWith(1, "/api/memberships", expect.anything());
    expect(fetchMock).toHaveBeenNthCalledWith(
      2,
      "/api/org/palee-method/me/finance",
      expect.anything(),
    );
  });

  it("scopes /me/search/users under the resolved organization", async () => {
    window.history.replaceState(null, "", "/org/atlas-gym/admin");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );

    await apiRequest<{ ok: boolean }>("/me/search/users?q=abc", { token: "token" });

    expect(fetchMock).toHaveBeenCalledWith(
      "/api/org/atlas-gym/me/search/users?q=abc",
      expect.anything(),
    );
  });

  it("does not double-prefix an explicitly tenant-scoped path", async () => {
    window.history.replaceState(null, "", "/org/atlas-gym/admin");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );

    await apiRequest<{ ok: boolean }>("/org/atlas-gym/me/threads/unread-count", { token: "token" });

    expect(fetchMock).toHaveBeenCalledWith(
      "/api/org/atlas-gym/me/threads/unread-count",
      expect.anything(),
    );
  });

  it("sends account-scoped paths as they are, without a gym (ADR-162)", async () => {
    window.history.replaceState(null, "", "/org/atlas-gym/journal");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );

    await apiRequest<{ ok: boolean }>("/me/progress?range=12w", { token: "token", scope: "account" });

    expect(fetchMock).toHaveBeenCalledWith(
      "/api/me/progress?range=12w",
      expect.objectContaining({
        headers: expect.not.objectContaining({ "X-Organization-Slug": expect.anything() }),
      }),
    );
  });

  it("scopes /me/reviews under the resolved organization", async () => {
    window.history.replaceState(null, "", "/org/atlas-gym/account");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );

    await apiRequest<{ ok: boolean }>("/me/reviews", { token: "token" });

    expect(fetchMock).toHaveBeenCalledWith("/api/org/atlas-gym/me/reviews", expect.anything());
  });

  it.each([
    ["/schedule?days=7", "/api/org/atlas-gym/schedule?days=7"],
    ["/bookings", "/api/org/atlas-gym/bookings"],
    [
      "/me/workouts/w-1/injury-warnings?surface=pre_start",
      "/api/org/atlas-gym/me/workouts/w-1/injury-warnings?surface=pre_start",
    ],
    ["/locations", "/api/org/atlas-gym/locations"],
    ["/check-ins", "/api/org/atlas-gym/check-ins"],
    ["/my-workouts?start_date=2026-08-08", "/api/org/atlas-gym/my-workouts?start_date=2026-08-08"],
    ["/workouts/workout-1", "/api/org/atlas-gym/workouts/workout-1"],
    ["/workouts/workout-1/scales", "/api/org/atlas-gym/workouts/workout-1/scales"],
    ["/me/finance", "/api/org/atlas-gym/me/finance"],
    ["/me/review-ask", "/api/org/atlas-gym/me/review-ask"],
    ["/me/review-asks/a-1/respond", "/api/org/atlas-gym/me/review-asks/a-1/respond"],
    ["/me/entitlement", "/api/org/atlas-gym/me/entitlement"],
    ["/me/documents/t-1/sign", "/api/org/atlas-gym/me/documents/t-1/sign"],
    ["/challenges/c-1/leaderboard", "/api/org/atlas-gym/challenges/c-1/leaderboard"],
    ["/challenges/c-1/opt_in", "/api/org/atlas-gym/challenges/c-1/opt_in"],
    ["/landing/leaderboard-opt-in", "/api/org/atlas-gym/landing/leaderboard-opt-in"],
  ])("scopes org-only member path %s", async (path, expectedPath) => {
    window.history.replaceState(null, "", "/org/atlas-gym/schedule");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );

    await apiRequest<{ ok: boolean }>(path, { token: "token" });

    expect(fetchMock).toHaveBeenCalledWith(expectedPath, expect.anything());
  });

  // ADR-193: people search, Buddies and privacy live in the personal session.
  it.each([
    "/people-search?q=ma",
    "/me/buddies-list?q=ma",
    "/me/social/privacy",
    "/me/followers",
    "/me/following?type=user",
  ])("keeps the account-scoped social path %s outside the gym", async (path) => {
    window.history.replaceState(null, "", "/org/atlas-gym/schedule");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );

    await apiRequest<{ ok: boolean }>(path, { token: "token" });

    expect(fetchMock).toHaveBeenCalledWith(`/api${path}`, expect.anything());
  });

  it("keeps the execution timer endpoint on its user-scoped route", async () => {
    window.history.replaceState(null, "", "/org/atlas-gym/workouts/workout-1");
    const fetchMock = vi.spyOn(window, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );

    await apiRequest<{ ok: boolean }>("/workouts/workout-1/timer-sequence?source=self_selected", {
      token: "token",
    });

    expect(fetchMock).toHaveBeenCalledWith(
      "/api/workouts/workout-1/timer-sequence?source=self_selected",
      expect.anything(),
    );
  });
});

describe("token refresh lock", () => {
  afterEach(() => {
    vi.useRealTimers();
    vi.restoreAllMocks();
    Reflect.deleteProperty(navigator, "locks");
  });

  it("refreshes without the lock when another tab holds it too long (a frozen iOS tab)", async () => {
    vi.useFakeTimers();
    // A lock another tab never releases: granted never, rejected only on abort.
    const request = vi.fn((_name: string, options: { signal: AbortSignal }) =>
      new Promise((_resolve, reject) => {
        options.signal.addEventListener("abort", () => reject(new DOMException("aborted", "AbortError")));
      }),
    );
    Object.defineProperty(navigator, "locks", { value: { request }, configurable: true });
    const expiredToken = `x.${btoa(JSON.stringify({ exp: 1 }))}.y`;
    const fetchMock = vi.spyOn(window, "fetch").mockImplementation(async (input) =>
      String(input).endsWith("/auth/refresh")
        ? new Response(JSON.stringify({ access_token: "fresh" }), { status: 200 })
        : new Response(JSON.stringify({ ok: true }), { status: 200 }),
    );

    const pending = apiRequest<{ ok: boolean }>("/me/profile", { token: expiredToken, scope: "account" });
    await vi.advanceTimersByTimeAsync(REFRESH_LOCK_WAIT_MS);

    await expect(pending).resolves.toEqual({ ok: true });
    const authorization = (fetchMock.mock.calls.at(-1)![1] as RequestInit).headers as Record<string, string>;
    expect(authorization.Authorization).toBe("Bearer fresh");
  });
});

describe("request time limit", () => {
  afterEach(() => {
    vi.useRealTimers();
    vi.restoreAllMocks();
  });

  /** A fetch that never answers (iOS after resume), rejected only on abort. */
  function hangingFetch() {
    return vi.spyOn(window, "fetch").mockImplementation(
      (_input, init) =>
        new Promise((_resolve, reject) => {
          init?.signal?.addEventListener("abort", () => reject(new DOMException("aborted", "AbortError")));
        }),
    );
  }

  it("gives up on a request the server never answers, as a network error", async () => {
    vi.useFakeTimers();
    hangingFetch();
    const pending = apiRequest("/me/profile", { scope: "account" });
    const outcome = expect(pending).rejects.toBeInstanceOf(RequestTimeoutError);
    await vi.advanceTimersByTimeAsync(REQUEST_TIMEOUT_MS);
    await outcome;
    await expect(pending).rejects.toBeInstanceOf(TypeError);
  });

  it("keeps the caller's own cancel an AbortError", async () => {
    hangingFetch();
    const controller = new AbortController();
    const pending = apiRequest("/me/profile", { scope: "account", signal: controller.signal });
    controller.abort();
    await expect(pending).rejects.toMatchObject({ name: "AbortError" });
  });

  it("puts no limit on uploads unless asked", async () => {
    vi.useFakeTimers();
    const fetchMock = hangingFetch();
    const body = new FormData();
    let settled = false;
    void apiRequest("/media", { method: "POST", body, scope: "account" }).catch(() => undefined).finally(() => {
      settled = true;
    });
    await vi.advanceTimersByTimeAsync(REQUEST_TIMEOUT_MS * 4);
    expect(fetchMock).toHaveBeenCalled();
    expect(settled).toBe(false);
  });

  it("fails a hanging token refresh instead of holding every request", async () => {
    // A fresh module: no access token shared by an earlier test's refresh.
    vi.resetModules();
    const client = await import("@/api/client");
    vi.useFakeTimers();
    const fetchMock = hangingFetch();
    const expiredToken = `x.${btoa(JSON.stringify({ exp: 1 }))}.y`;
    const pending = client.apiRequest("/me/profile", { token: expiredToken, scope: "account" });
    const outcome = expect(pending).rejects.toBeInstanceOf(client.RequestTimeoutError);
    await vi.advanceTimersByTimeAsync(client.REFRESH_TIMEOUT_MS);
    await outcome;
    expect(String(fetchMock.mock.calls[0]?.[0])).toMatch(/\/auth\/refresh$/);
  });
});
