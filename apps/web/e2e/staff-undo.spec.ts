import { expect, test, type Locator, type Page, type Route } from "./support/test";

// ADR-860: staff undo and redo. A staff action the server offers to undo
// answers with `x-palee-undo`; the dark snackbar shows it for 5″ with
// «↶ Undo», then «Undone: …» with «↷ Redo». On phones the account menu keeps
// both buttons with the newest action; from `sm` up the top bar has faint
// ↶ ↷. A money action shows «🔒» and explains instead of undoing; someone
// else's change in the meantime is named. The API is stubbed; every route not
// listed answers an empty object.

const json = (route: Route, body: unknown, status = 200, headers: Record<string, string> = {}) =>
  route.fulfill({ status, contentType: "application/json", headers, body: JSON.stringify(body) });

const now = () => new Date().toISOString();
const came = () => ({
  id: "u-1",
  action: "attendance.record",
  kind: "reversible",
  label: "Maria D.",
  person_user_id: "u-maria",
  at: now(),
  notice: false,
});
const paid = () => ({ ...came(), id: "u-2", action: "payment.record", kind: "finance", label: "€40 · Maria D." });
const EMPTY = { undo: null, redo: null, finance: null };

function classSoon() {
  const startsAt = new Date(Date.now() + 10 * 60_000);
  return {
    id: "slot-1",
    class_series_id: null,
    master_workout_id: null,
    published: true,
    workout_status: "none",
    name: "Bodybuilding",
    duration_minutes: 60,
    scheduled_at: startsAt.toISOString(),
    class_type_id: "ct",
    class_type: { id: "ct", name: "Bodybuilding", slug: "strength" },
    capacity: 6,
    auto_approve: false,
    booking_timeout_minutes: 120,
    approved_booking_count: 1,
    spots_remaining: 5,
    waitlist_count: 0,
    workout: null,
    coach_user_id: "owner-1",
    location_id: null,
    bookings: [{ id: "b-1", user_id: "u-maria", user_nickname: "Maria D.", status: "approved", inserted_at: "2026-11-01T10:00:00Z" }],
  };
}

type Undo = { state: Record<string, unknown>; posts: { path: string; body: unknown }[] };

async function asOwner(page: Page, undo: Undo, answer?: (path: string, body: unknown, route: Route) => Promise<void> | undefined) {
  const user = {
    id: "owner-1",
    nickname: "Olga",
    role: "member",
    email: "owner@example.com",
    email_verified: true,
    completed_tours: ["admin", "member", "athlete", "first_run"],
    preferred_locale: "en",
    vendor: false,
    memberships: [{ organization_slug: "box1", role: "owner", settings: {} }],
  };
  const payload = Buffer.from(
    JSON.stringify({ sub: user.id, role: "member", memberships: [{ organization_slug: "box1" }], exp: Math.floor(Date.now() / 1000) + 3600 }),
  ).toString("base64url");
  const token = `stub.${payload}.signature`;
  const membership = {
    role: "owner",
    roles: ["owner", "coach"],
    capabilities: { manage_schedule: "all", run_classes: "all" },
    organization: { id: "org-1", slug: "box1", name: "Box One", provider_kind: "gym", timezone: "UTC" },
    settings: { brand_name: "Box One", brand_logo_url: null, brand_primary_color: null },
  };

  await page.context().addCookies([{ name: "palee_locale", value: "en", url: "http://127.0.0.1" }]);
  await page.addInitScript(() => {
    window.localStorage.setItem("palee:selected-organization-slug", "box1");
    window.localStorage.setItem("palee.view", "staff");
  });
  await page.route("**/api/**", (route) => json(route, {}));
  await page.route("**/api/auth/refresh", (route) => json(route, { access_token: token, refresh_token: "refresh" }));
  await page.route("**/api/auth/me", (route) => json(route, user));
  await page.route("**/api/memberships", (route) => json(route, [membership]));
  await page.route("**/api/notifications?**", (route) => json(route, { notifications: [] }));
  await page.route("**/api/org/box1/schedule?**", (route) =>
    json(route, {
      class_types: [{ id: "ct", name: "Bodybuilding", archived_at: null }],
      locations: [],
      coaches: [{ id: "owner-1", nickname: "Olga", avatar_url: null }],
      slots: [classSoon()],
    }),
  );
  await page.route("**/api/org/box1/staff/members", (route) =>
    json(route, { staff: [{ user_id: "owner-1", nickname: "Olga", role: "owner", roles: ["owner", "coach"] }] }),
  );
  await page.route("**/api/org/box1/admin/check-in/settings", (route) =>
    json(route, { settings: { window_before_minutes: 15, window_after_minutes: 15 } }),
  );
  // «Here?» on Maria: the server offers to undo it.
  await page.route("**/api/org/box1/admin/schedule/slots/slot-1/attendance/u-maria", (route) => {
    if (route.request().method() === "DELETE") return route.fulfill({ status: 204, body: "" });
    undo.state = { undo: came(), redo: null, finance: null };
    return json(route, { attendance: { status: "attended" } }, 200, {
      "x-palee-undo": encodeURIComponent(JSON.stringify(came())),
    });
  });
  await page.route(/\/api\/org\/box1\/staff\/(undo|redo)$/, async (route) => {
    const request = route.request();
    const path = new URL(request.url()).pathname.replace(/^\/api\/org\/box1/, "");
    if (request.method() === "GET") return json(route, { state: undo.state });
    const body = JSON.parse(request.postData() ?? "{}");
    undo.posts.push({ path, body });
    const custom = answer?.(path, body, route);
    if (custom) return custom;
    if (path === "/staff/undo") {
      undo.state = { undo: null, redo: came(), finance: null };
      return json(route, { state: undo.state, done: came() });
    }
    undo.state = { undo: came(), redo: null, finance: null };
    return json(route, { state: undo.state, done: came() });
  });
}

/** A button that is on screen and not under anything (a sticky bar, a sheet) before it is tapped. */
async function tap(button: Locator) {
  await expect(button).toBeVisible();
  await expect(button).toBeEnabled();
  await button.scrollIntoViewIfNeeded();
  await expect
    .poll(() =>
      button.evaluate((element) => {
        const box = element.getBoundingClientRect();
        const top = document.elementFromPoint(box.left + box.width / 2, box.top + box.height / 2);
        return top !== null && (top === element || element.contains(top));
      }),
    )
    .toBe(true);
  await button.click();
}

async function openClass(page: Page) {
  await page.goto("/admin/schedule");
  const card = page.getByRole("button", { name: /Bodybuilding/ }).first();
  await tap(card);
  await expect(page.getByRole("dialog", { name: "Bodybuilding" })).toBeVisible();
}

test.describe("Staff undo and redo", () => {
  test("phone: «Here?» shows the snackbar, «Undo» takes it back, «Redo» does it again, and the account menu keeps both", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    const undo: Undo = { state: EMPTY, posts: [] };
    await asOwner(page, undo);
    await openClass(page);

    await tap(page.getByRole("dialog", { name: "Bodybuilding" }).getByRole("button", { name: "Mark Maria D. as here" }));
    const snackbar = page.getByTestId("undo-snackbar");
    await expect(snackbar).toContainText("✓ Recorded attendance · Maria D.");

    // Hovering keeps it; the 5″ would otherwise be gone by the time we look.
    await snackbar.hover();
    await tap(snackbar.getByRole("button", { name: "Undo: Recorded attendance · Maria D." }));
    await expect.poll(() => undo.posts).toEqual([{ path: "/staff/undo", body: { expect_id: "u-1" } }]);
    await expect(snackbar).toContainText("Undone: Recorded attendance · Maria D.");
    await expect(page.getByTestId("undo-live")).toHaveText("Undone: Recorded attendance · Maria D.");

    await tap(snackbar.getByRole("button", { name: "Redo: Recorded attendance · Maria D." }));
    await expect.poll(() => undo.posts.map((post) => post.path)).toEqual(["/staff/undo", "/staff/redo"]);
    await expect(snackbar).toContainText("✓ Recorded attendance · Maria D.");

    // The permanent place on phones: the bottom of the account menu.
    await page.keyboard.press("Escape");
    await page.mouse.move(0, 0);
    await expect(snackbar).toBeHidden({ timeout: 10_000 });
    await tap(page.locator("header button[aria-haspopup='menu'][aria-expanded]").last());
    const menu = page.getByTestId("undo-menu");
    await expect(menu).toContainText("Last: Recorded attendance · Maria D. · just now");
    await expect(menu.getByTestId("undo-menu-redo")).toBeDisabled();
    await tap(menu.getByTestId("undo-menu-undo"));
    await expect.poll(() => undo.posts.map((post) => post.path)).toEqual(["/staff/undo", "/staff/redo", "/staff/undo"]);
  });

  test("large screen: 🔒 after a money action explains, opens Finance or undoes the one before", async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 800 });
    const undo: Undo = { state: { undo: came(), redo: null, finance: paid() }, posts: [] };
    await asOwner(page, undo);
    await page.goto("/admin/schedule");

    const bar = page.getByTestId("undo-bar");
    const undoIcon = bar.getByTestId("undo-bar-undo");
    await expect(undoIcon).toHaveText("🔒");
    await expect(bar.getByTestId("undo-bar-redo")).toBeDisabled();
    await tap(undoIcon);

    const dialog = page.getByTestId("finance-undo-dialog");
    await expect(dialog).toContainText("Payments aren't undone from here");
    await expect(dialog.getByTestId("finance-undo-open")).toHaveAttribute("href", "/org/box1/admin/users/u-maria?tab=finance");
    await expect(dialog.getByTestId("finance-undo-previous")).toContainText("Recorded attendance · Maria D.");
    expect(undo.posts).toEqual([]);

    await tap(dialog.getByTestId("finance-undo-previous"));
    await expect.poll(() => undo.posts).toEqual([{ path: "/staff/undo", body: { expect_id: "u-1", skip_finance: true } }]);
    await expect(page.getByTestId("undo-snackbar")).toContainText("Undone: Recorded attendance · Maria D.");
  });

  test("large screen: Ctrl+Z outside a field undoes, and someone else's change in the meantime is named", async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 800 });
    const undo: Undo = { state: { undo: came(), redo: null, finance: null }, posts: [] };
    await asOwner(page, undo, (path, _body, route) => {
      if (path !== "/staff/undo") return undefined;
      return json(
        route,
        {
          error: "Changed since by someone else",
          code: "undo_conflict",
          details: { entry: came(), by_name: "Giorgos P.", state: EMPTY },
        },
        409,
      );
    });
    await page.goto("/admin/schedule");
    await expect(page.getByTestId("undo-bar-undo")).toBeEnabled();

    // Nothing is focused: the press belongs to the page, not to a text field.
    await page.evaluate(() => (document.activeElement as HTMLElement | null)?.blur());
    await page.keyboard.press("Control+z");
    await expect.poll(() => undo.posts.map((post) => post.path)).toEqual(["/staff/undo"]);
    await expect(page.getByTestId("undo-snackbar")).toContainText("Not undone: Giorgos P. changed “Maria D.” in the meantime.");
  });
});
