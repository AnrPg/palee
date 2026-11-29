import { expect, test, type Page } from "./support/test";

// ANR 2026-11-29 (mockup C): a notification shows the photo of who it is
// about; resting the pointer on it 0.4 s opens the person card (outside the
// console: @handle, followers, the box in common, «Follow»). A notification
// about nobody shows no photo. The API is stubbed.

const user = {
  id: "member-1",
  nickname: "Maria L",
  role: "member",
  email: "member-1@example.com",
  email_verified: true,
  completed_tours: ["admin", "member", "athlete", "first_run"],
  preferred_locale: "en",
  vendor: false,
  memberships: [{ organization_slug: "kypseli", role: "member", settings: {} }],
};

function token() {
  const payload = Buffer.from(
    JSON.stringify({ sub: user.id, role: user.role, memberships: [{ organization_slug: "kypseli" }], exp: Math.floor(Date.now() / 1000) + 3600 }),
  ).toString("base64url");
  return `stub.${payload}.signature`;
}

const json = (body: unknown) => ({ status: 200, contentType: "application/json", body: JSON.stringify(body) });

const CATEGORIES = ["bookings", "messages", "community", "coach", "partners", "journal", "staff", "account"] as const;

type Row = { category: string; locked: boolean; audience: string; channels: { in_app: boolean; push: boolean } };

async function stubBase(page: Page, { staff = false, notifications = [] as unknown[] } = {}) {
  const rows: Row[] = CATEGORIES.map((category) => ({
    category,
    locked: category === "account",
    audience: category === "staff" ? "staff" : "everyone",
    channels: { in_app: true, push: true },
  }));
  const updates: { category: string; body: Record<string, boolean> }[] = [];
  const role = staff ? "coach" : "member";

  await page.context().addCookies([{ name: "palee_locale", value: "en", url: "http://127.0.0.1" }]);
  await page.route("**/api/**", (route) => route.fulfill(json({})));
  await page.route("**/api/auth/refresh", (route) => route.fulfill(json({ access_token: token(), refresh_token: "refresh" })));
  await page.route("**/api/auth/me", (route) => route.fulfill(json(user)));
  await page.route("**/api/memberships", (route) =>
    route.fulfill(json([{ role, roles: [role], status: "active", organization: { id: "org-1", slug: "kypseli", name: "Box Kypseli" }, settings: {} }])),
  );
  await page.route("**/api/notifications?**", (route) =>
    route.fulfill(json({ notifications, next_cursor: null, unread_count: notifications.length })),
  );
  // The bell's badge reads the count alone; the list loads when the panel opens.
  await page.route("**/api/notifications/unread-count", (route) => route.fulfill(json({ unread_count: notifications.length })));
  await page.route("**/api/notifications/preferences", (route) => route.fulfill(json({ preferences: rows })));
  await page.route("**/api/notifications/preferences/*", (route) => {
    const category = route.request().url().split("/").pop()!;
    const body = route.request().postDataJSON() as Record<string, boolean>;
    updates.push({ category, body });
    const row = rows.find((r) => r.category === category)!;
    row.channels = { ...row.channels, ...body };
    if (!row.channels.in_app) row.channels.push = false;
    return route.fulfill(json({ preferences: rows }));
  });
  return updates;
}



const maria = { id: "p-1", nickname: "Maria K", avatar_url: null };

const notification = (id: string, people: unknown[]) => ({
  id,
  user_id: user.id,
  organization_id: "org-1",
  type: "social_followed",
  group_key: null,
  payload: { follower_id: "p-1", follower_nickname: "Maria K" },
  people,
  read_at: null,
  inserted_at: new Date().toISOString(),
});

async function openBell(page: Page) {
  await page.goto("/me/settings");
  const bell = page.getByTestId("member-top-bar").getByRole("button", { name: /unread notification/ });
  await expect(bell).toBeVisible();
  await bell.click();
  const drawer = page.getByRole("dialog", { name: "Notifications" });
  await expect(drawer).toBeVisible();
  return drawer;
}

test.describe("person card on notifications", () => {
  test("the photo of who it is about opens their card after resting on it", async ({ page }) => {
    await stubBase(page, { notifications: [notification("n-1", [maria]), notification("n-2", [])] });
    await page.route("**/api/people/p-1", (route) =>
      route.fulfill(
        json({
          ...maria,
          handle: "mariak",
          followers_count: 12,
          is_me: false,
          private: false,
          my_status: "none",
          follows_me: false,
          buddy: false,
          box: { name: "Box Kypseli", slug: "kypseli" },
        }),
      ),
    );
    const drawer = await openBell(page);

    const cards = drawer.getByTestId("notification-card");
    await expect(cards).toHaveCount(2);
    await expect(cards.nth(0).getByTestId("notification-people")).toBeVisible();
    await expect(cards.nth(1).getByTestId("notification-people")).toHaveCount(0);

    const photo = cards.nth(0).locator("[data-person-card-trigger='p-1']");
    await expect(photo).toBeVisible();
    await photo.hover();
    const card = page.getByTestId("person-card");
    await expect(card).toBeVisible();
    await expect(card).toContainText("@mariak");
    await expect(card.getByTestId("person-card-followers")).toHaveText("12 followers");
    await expect(card.getByTestId("person-card-box")).toHaveText("Box in common: Box Kypseli");
    await expect(card.getByRole("link", { name: "Profile" })).toHaveAttribute("href", "/people/p-1");

    await page.mouse.move(0, 0);
    await expect(card).toHaveCount(0);
  });
});
