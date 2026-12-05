import { expect, test, type Page } from "./support/test";

// ADR-1050 (ANR 2026-12-05): the Feed has one bar, «Φίλοι · Box · Palee ·
// Γύρω μου»; the Journal card's answers fit its question; after a class
// without a check-in it first asks «Πήγες;». The API is stubbed; every route
// not listed answers an empty object.

const json = (body: unknown, status = 200) => ({ status, contentType: "application/json", body: JSON.stringify(body) });

function persona() {
  const user = {
    id: "member-1",
    nickname: "Maria",
    role: "member",
    email: "member@example.com",
    email_verified: true,
    completed_tours: ["admin", "member", "athlete", "first_run"],
    preferred_locale: "en",
    vendor: false,
    memberships: [],
  };
  const payload = Buffer.from(
    JSON.stringify({ sub: user.id, role: "member", memberships: [], exp: Math.floor(Date.now() / 1000) + 3600 }),
  ).toString("base64url");
  return { user, token: `stub.${payload}.signature` };
}

const CLASS_ID = "44444444-4444-4444-8444-444444444444";

async function common(page: Page, card: unknown) {
  const me = persona();
  await page.context().addCookies([{ name: "palee_locale", value: "en", url: "http://127.0.0.1" }]);
  await page.route("**/api/**", (route) => route.fulfill(json({})));
  await page.route("**/api/auth/refresh", (route) => route.fulfill(json({ access_token: me.token, refresh_token: "refresh" })));
  await page.route("**/api/auth/me", (route) => route.fulfill(json(me.user)));
  await page.route("**/api/memberships", (route) => route.fulfill(json([])));
  await page.route("**/api/notifications?**", (route) => route.fulfill(json({ notifications: [] })));
  await page.route("**/api/me/clubs", (route) => route.fulfill(json({ clubs: [] })));
  await page.route("**/api/me/feed**", (route) => route.fulfill(json({ posts: [], pinned: [], next_cursor: null })));
  await page.route("**/api/me/journal/prompt", (route) => route.fulfill(json({ card })));
}

test.describe("Feed bar and Journal card (ADR-1050)", () => {
  test("one bar: Friends · Box · Palee · Around me, and the tier picked is remembered", async ({ page }) => {
    await common(page, null);
    await page.goto("/");
    const bar = page.getByRole("navigation", { name: "What Feed shows" });
    await expect(bar).toBeVisible();
    await expect(bar.getByRole("link")).toHaveText(["Friends", "Box", "Palee", "Around me"]);
    // No second bar of tiers under it.
    await expect(page.getByRole("tablist", { name: "Feed" })).toHaveCount(0);
    const friends = bar.getByRole("link", { name: "Friends" });
    await expect(friends).toBeVisible();
    await friends.click();
    await expect(friends).toHaveAttribute("aria-current", "page");
    await page.reload();
    await expect(page.getByRole("navigation", { name: "What Feed shows" }).getByRole("link", { name: "Friends" })).toHaveAttribute(
      "aria-current",
      "page",
    );
  });

  test("the sleep question answers in its own words and faces", async ({ page }) => {
    await common(page, { kind: "day", template: "day_sleep" });
    await page.goto("/");
    const card = page.getByTestId("journal-prompt");
    await expect(card.getByText("How did you sleep?")).toBeVisible();
    await expect(card.getByRole("radio", { name: /Rested/ })).toContainText("🔋");
    await expect(card.getByRole("radio", { name: /Badly/ })).toBeVisible();
    await expect(card.getByRole("button", { name: "I slept about" })).toBeVisible();
    await expect(card.getByRole("radio", { name: /Great/ })).toHaveCount(0);
  });

  test("after a class without a check-in it asks «Did you make it?» first; «Not today» takes it away", async ({ page }) => {
    const asked: string[] = [];
    await common(page, {
      kind: "class",
      template: null,
      checked_in: false,
      class_name: "CrossFit 19:00",
      scheduled_class_id: CLASS_ID,
      organization_slug: "kypseli",
    });
    await page.route(`**/api/org/kypseli/me/classes/${CLASS_ID}/not-today`, (route) => {
      asked.push(route.request().method());
      return route.fulfill({ status: 204, body: "" });
    });
    await page.goto("/");
    const card = page.getByTestId("journal-prompt");
    await expect(card.getByText("Did you make it to CrossFit 19:00?")).toBeVisible();
    await expect(card.getByTestId("class-feel")).toHaveCount(0);
    const notToday = card.getByTestId("class-not-today");
    await expect(notToday).toBeEnabled();
    await notToday.click();
    await expect.poll(() => asked).toEqual(["POST"]);
    await expect(card.getByTestId("class-not-today-done")).toBeVisible();
  });

  test("«Yes, I went» shows how it went", async ({ page }) => {
    await common(page, {
      kind: "class",
      template: null,
      checked_in: false,
      class_name: "CrossFit 19:00",
      scheduled_class_id: CLASS_ID,
      organization_slug: "kypseli",
    });
    await page.goto("/");
    const card = page.getByTestId("journal-prompt");
    const went = card.getByTestId("class-went");
    await expect(went).toBeVisible();
    await went.click();
    await expect(card.getByText("How was CrossFit 19:00?")).toBeVisible();
    await expect(card.getByTestId("class-feel")).toBeVisible();
  });
});
