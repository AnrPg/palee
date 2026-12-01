import { expect, test, type Page } from "./support/test";

// ADR-881: when the page's scripts cannot run, the start-up guard covers the
// page with the real cause instead of leaving a splash that never ends. The
// API is stubbed; the guard's report is captured.

const failure = (page: Page) => page.locator("#palee-startup-failure");

async function captureReports(page: Page) {
  const reports: Array<Record<string, unknown>> = [];
  await page.context().addCookies([{ name: "palee_locale", value: "en", url: "http://127.0.0.1" }]);
  await page.route("**/api/**", (route) => route.fulfill({ status: 200, contentType: "application/json", body: "{}" }));
  await page.route("**/api/startup-reports", (route) => {
    reports.push(JSON.parse(route.request().postData() ?? "{}"));
    return route.fulfill({ status: 204, body: "" });
  });
  return reports;
}

test.describe("when the app cannot start", () => {
  test("a page that starts shows no message", async ({ page }) => {
    const reports = await captureReports(page);
    await page.goto("/login");
    await expect(page.locator("html")).toHaveAttribute("data-hydrated", "true", { timeout: 30_000 });
    await expect(failure(page)).toHaveCount(0);
    expect(reports).toHaveLength(0);
  });

  test("scripts that do not arrive: a connection message with retry, and a report", async ({ page }) => {
    const reports = await captureReports(page);
    await page.route("**/_next/static/chunks/**", (route) => route.abort("connectionfailed"));
    await page.goto("/login");

    await expect(failure(page)).toHaveAttribute("data-cause", "network", { timeout: 20_000 });
    await expect(failure(page)).toContainText("Palee did not load completely");
    await expect(failure(page)).toContainText("asks you to sign in");
    await expect(failure(page).getByRole("link", { name: "Try again" })).toBeVisible();
    await expect.poll(() => reports.map((report) => report.cause)).toEqual(["network"]);
  });

  test("scripts a release replaced: reloads once, then owns the fault", async ({ page }) => {
    const reports = await captureReports(page);
    await page.route("**/_next/static/chunks/**", (route) => route.fulfill({ status: 404, body: "" }));
    await page.goto("/login");

    await expect(failure(page)).toHaveAttribute("data-cause", "bug", { timeout: 30_000 });
    await expect(failure(page)).toContainText("The fault is ours");
    await expect(failure(page)).toContainText(/Error code: [A-Z2-9]{6}/);
    await expect.poll(() => reports.map((report) => report.cause)).toEqual(["updated", "bug"]);
  });
});
