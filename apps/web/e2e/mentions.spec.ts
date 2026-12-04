import { expect, test, type Page } from "./support/test";

// ADR-1040: @mentions. Typing `@` in a club post lists people, boxes and the
// group tags the field takes, and a pick is sent as its token; a tag reads
// as today's name with a link; a notification's `?post=` opens the post (a
// guest tagged from outside the club gets the club's card with «Join» and
// «Follow»); a profile's posts filter «All · Mine · Mentioning me». The API
// is stubbed; every route not listed answers an empty object.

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
    memberships: [{ organization_slug: "kypseli", role: "member", settings: {} }],
  };
  const payload = Buffer.from(
    JSON.stringify({ sub: user.id, role: "member", memberships: [{ organization_slug: "kypseli" }], exp: Math.floor(Date.now() / 1000) + 3600 }),
  ).toString("base64url");
  return { user, token: `stub.${payload}.signature` };
}

const ELENI = "22222222-2222-4222-8222-222222222222";
const BOX = "33333333-3333-4333-8333-333333333333";
const tagEleni = `@[u:${ELENI}]`;

const channel = (id: string, kind: string, extra: Record<string, unknown> = {}) => ({
  id,
  kind,
  name: null,
  write_policy: "members",
  membership: "everyone",
  joined: true,
  can_post: true,
  can_leave: false,
  can_moderate: false,
  ...extra,
});

const gymClub = {
  id: "club-1",
  kind: "gym",
  name: "Box Kypseli",
  organization_id: "org-1",
  organization_slug: "kypseli",
  box_page: false,
  role: "member",
  notify_level: "all",
  guest_mentions: true,
  logo_url: null,
  primary_color: null,
  channels: [channel("ch-wod", "wod")],
};

const taggedPost = {
  id: "post-9",
  origin: "club",
  audience: "club_channel",
  author: { id: "member-3", nickname: "Petros", avatar_url: null },
  body: `Thanks ${tagEleni} for the push!`,
  mentions: [
    { token: tagEleni, kind: "user", id: ELENI, name: "Eleni", handle: "eleni", avatar_url: null, href: `/people/${ELENI}`, removed: false },
  ],
  attachment: null,
  attachment_id: null,
  attachment_type: null,
  can_delete: false,
  can_moderate: false,
  can_pin: false,
  can_report: false,
  channel: null,
  club: { id: "club-7", name: "Hyrox crew", organization_slug: "crossfit-gazi", kind: "open" },
  comment_count: 1,
  hidden: false,
  inserted_at: new Date().toISOString(),
  kudos_by_me: false,
  kudos_count: 0,
  pinned: false,
};

async function common(page: Page) {
  const me = persona();
  await page.context().addCookies([{ name: "palee_locale", value: "en", url: "http://127.0.0.1" }]);
  await page.route("**/api/**", (route) => route.fulfill(json({})));
  await page.route("**/api/auth/refresh", (route) => route.fulfill(json({ access_token: me.token, refresh_token: "refresh" })));
  await page.route("**/api/auth/me", (route) => route.fulfill(json(me.user)));
  await page.route("**/api/memberships", (route) => route.fulfill(json([])));
  await page.route("**/api/notifications?**", (route) => route.fulfill(json({ notifications: [] })));
}

test.describe("@mentions (ADR-1040)", () => {
  test("typing @ in a club post lists people and boxes; the pick is sent as its token", async ({ page }) => {
    await common(page);
    const created: Record<string, unknown>[] = [];
    await page.route("**/api/me/clubs", (route) => route.fulfill(json({ clubs: [gymClub] })));
    await page.route("**/api/me/feed**", (route) => route.fulfill(json({ posts: [], pinned: [], next_cursor: null })));
    await page.route("**/api/mentions/suggest**", (route) =>
      route.fulfill(
        json({
          people: [{ id: ELENI, nickname: "Eleni", handle: "eleni", avatar_url: null, buddy: true, relation: null, token: tagEleni }],
          organizations: [{ id: BOX, name: "CrossFit Gazi", handle: "crossfit-gazi", avatar_url: null, provider_kind: "gym", token: `@[o:${BOX}]` }],
          specials: [{ special: "coaches", token: "@[coaches]" }],
          classes: [],
        }),
      ),
    );
    await page.route("**/api/me/community/posts", (route) => {
      created.push(route.request().postDataJSON());
      return route.fulfill(json({ post: { ...taggedPost, id: "post-new", club: { id: "club-1", name: "Box Kypseli", organization_slug: "kypseli", kind: "gym" } } }, 201));
    });

    await page.goto("/clubs/club-1?channel=ch-wod");
    const compose = page.getByRole("button", { name: /new post|compose|post/i }).first();
    await expect(compose).toBeVisible();
    await compose.click();

    const field = page.locator("#compose-body");
    await expect(field).toBeVisible();
    await field.fill("Great session @El");
    const option = page.getByRole("option", { name: /Eleni/ });
    await expect(option).toBeVisible();
    await expect(page.getByRole("option", { name: /CrossFit Gazi/ })).toBeVisible();
    await expect(page.getByRole("option", { name: /@coaches/ })).toBeVisible();
    await option.click();
    await expect(field).toHaveValue("Great session @Eleni ");

    const publish = page.getByRole("button", { name: /^publish$/i });
    await expect(publish).toBeEnabled();
    await publish.click();
    await expect.poll(() => created.length).toBe(1);
    expect(created[0]?.body).toBe(`Great session ${tagEleni}`);
  });

  test("a guest tagged from outside the club reads the post with the club card, Join beside Follow", async ({ page }) => {
    await common(page);
    await page.route("**/api/me/community/posts/post-9", (route) =>
      route.fulfill(
        json({
          post: taggedPost,
          guest: true,
          club: {
            id: "club-7",
            kind: "open",
            name: "Hyrox crew",
            description: "Race prep with the Gazi box.",
            join_policy: "open",
            box: { organization_id: BOX, slug: "crossfit-gazi", name: "CrossFit Gazi", logo_url: null, provider_kind: "gym" },
          },
        }),
      ),
    );
    await page.route("**/api/me/community/posts/post-9/comments", (route) =>
      route.fulfill(
        json({
          comments: [
            {
              id: "c-1",
              post_id: "post-9",
              author: { id: "00000000-0000-0000-0000-000000000000", nickname: null, avatar_url: null, anonymous: true },
              body: "Welcome!",
              mentions: [],
              inserted_at: new Date().toISOString(),
              hidden: false,
              can_delete: false,
              can_moderate: false,
              can_report: false,
            },
          ],
        }),
      ),
    );
    await page.route("**/api/boxes/crossfit-gazi/events", (route) => route.fulfill(json({ events: [] })));

    await page.goto("/clubs/club-7?post=post-9");
    await expect(page.getByText("Thanks")).toBeVisible();
    await expect(page.getByTestId("mention-link").filter({ hasText: "@Eleni" })).toBeVisible();
    await expect(page.getByText("Club member")).toBeVisible();
    const card = page.getByTestId("guest-club-card");
    await expect(card).toBeVisible();
    await expect(card.getByTestId("join-box")).toBeVisible();
    await expect(card.getByRole("button", { name: /follow/i })).toBeVisible();
    // A guest gives no kudos.
    await expect(page.getByRole("button", { name: /kudos/i })).toHaveCount(0);
  });

  test("a profile's posts filter All · Mine · Mentioning me", async ({ page }) => {
    await common(page);
    const asked: string[] = [];
    await page.route(`**/api/people/${ELENI}`, (route) =>
      route.fulfill(
        json({
          id: ELENI,
          nickname: "Eleni",
          handle: "eleni",
          avatar_url: null,
          is_me: false,
          private: false,
          my_status: "active",
          follows_me: true,
          tabs: ["posts"],
          counts: { buddies: 0, followers: 0, following: 0 },
        }),
      ),
    );
    await page.route(`**/api/people/${ELENI}/posts**`, (route) => {
      const filter = new URL(route.request().url()).searchParams.get("filter") ?? "all";
      asked.push(filter);
      return route.fulfill(json({ posts: filter === "mine" ? [] : [taggedPost], next_cursor: null }));
    });

    await page.goto(`/people/${ELENI}?tab=posts`);
    await expect(page.getByText("Thanks")).toBeVisible();
    const funnel = page.getByTestId("profile-posts-filter");
    await expect(funnel).toBeVisible();
    await funnel.click();
    const mine = page.getByRole("radio", { name: "Mine" });
    await expect(mine).toBeVisible();
    await mine.click();
    await expect.poll(() => asked.includes("mine")).toBe(true);
    await expect(page.getByText("Thanks")).toHaveCount(0);
    await funnel.click();
    await page.getByRole("radio", { name: "Mentioning me" }).click();
    await expect.poll(() => asked.includes("mentions")).toBe(true);
    await expect(page.getByText("Thanks")).toBeVisible();
  });
});
