import { connect } from "node:net";

import { errors, test as base, type Page, type Request } from "@playwright/test";

import { stubApiPort, webOrigin } from "../../playwright.config";

export * from "@playwright/test";

const HYDRATION_TIMEOUT_MS = 15_000;
// A navigation has no timeout of its own (Playwright's `navigationTimeout` is 0), so a
// teardown `goto` to a renderer that cannot unload in time would wait out the whole test.
const TEARDOWN_NAVIGATION_TIMEOUT_MS = 10_000;
// The dev server compiles a route on its first request, prefetches included, which can take
// several seconds on a loaded runner; a stream still open after this is left to be cut.
const SERVER_RENDER_SETTLE_TIMEOUT_MS = 20_000;
// The production build answers a page in about a second, so a `goto` or `reload` still short
// of "load" after this has stalled (Gitea CI, 2026-12-02, three workers each with a server and
// a software-rendered Chrome on one runner: `goto("/register")` waited out the whole 60 s test
// while the same page loaded at once in the next test). It is retried once, which still fits
// in the test timeout; a page that really never loads fails the retry too. The dev server is
// left unbounded: it compiles a route on its first request, which can take this long.
const STALLED_NAVIGATION_TIMEOUT_MS = process.env.PLAYWRIGHT_SERVER === "production" ? 25_000 : null;

/**
 * The page's server renders still streaming: documents and React Server Component
 * payloads (Next sends `RSC: 1` on those). Leaving the page mid-stream closes the socket
 * under the dev server's renderer, which logs "⨯ Error: The destination stream closed
 * early." (seen on Gitea CI, 2026-11-16: a `<Link>` prefetch of /box still compiling when
 * the test reloaded or ended). Before the shared `goto`, `reload` and teardown leave a
 * page, they let these finish (bounded, so a stream that never ends cannot hold a test).
 *
 * Except `<Link>` prefetches against the production build (PLAYWRIGHT_SERVER=production,
 * as on CI): it compiles nothing on request, so cutting one logs nothing, and no test reads
 * them. Some never finish as far as the browser reports: a prefetch of a route that does not
 * exist (the 404 of /admin/settings/locations, linked from the box set-up card) stayed "in
 * flight" until the 20 s bound, in every test of staff-home-layout.spec.ts and a few others,
 * about 200 s per Playwright project (Gitea CI and locally, 2026-12-04).
 */
const waitForPrefetches = process.env.PLAYWRIGHT_SERVER !== "production";

function trackServerRenders(page: Page) {
  const inFlight = new Set<Request>();
  const isServerRender = (request: Request) => {
    const headers = request.headers();
    if (!waitForPrefetches && headers["next-router-prefetch"] === "1") return false;
    return request.resourceType() === "document" || headers["rsc"] === "1";
  };
  page.on("request", (request) => {
    if (isServerRender(request)) inFlight.add(request);
  });
  const done = (request: Request) => inFlight.delete(request);
  page.on("requestfinished", done);
  page.on("requestfailed", done);
  return async function settle() {
    const deadline = Date.now() + SERVER_RENDER_SETTLE_TIMEOUT_MS;
    while (inFlight.size > 0 && Date.now() < deadline && !page.isClosed()) {
      await new Promise((resolve) => setTimeout(resolve, 25));
    }
  };
}

/** Every request of the page still waiting for its answer, to say what a stalled navigation waits on. */
function trackPendingRequests(page: Page) {
  const pending = new Set<Request>();
  page.on("request", (request) => pending.add(request));
  page.on("requestfinished", (request) => pending.delete(request));
  page.on("requestfailed", (request) => pending.delete(request));
  return () =>
    [...pending].map((request) => {
      const url = new URL(request.url());
      return `${request.resourceType()} ${url.pathname}${url.search}`;
    });
}

type NavigationOptions = { timeout?: number };

/**
 * Runs a navigation; on a production server one that stalls past
 * STALLED_NAVIGATION_TIMEOUT_MS is reported (with what it still waited on)
 * and run once more. A navigation given its own timeout is left as asked.
 */
async function navigateOrRetryStall<Options extends NavigationOptions, Result>(
  page: Page,
  label: string,
  options: Options | undefined,
  navigate: (options: Options) => Promise<Result>,
  pendingRequests: () => string[],
): Promise<Result> {
  if (STALLED_NAVIGATION_TIMEOUT_MS === null || options?.timeout !== undefined) return navigate(options as Options);
  const bounded = { ...options, timeout: STALLED_NAVIGATION_TIMEOUT_MS } as Options;
  try {
    return await navigate(bounded);
  } catch (error) {
    if (!(error instanceof errors.TimeoutError) || page.isClosed()) throw error;
    const waitingOn = pendingRequests();
    console.warn(
      `[e2e] ${label} stalled for ${STALLED_NAVIGATION_TIMEOUT_MS / 1000} s, retrying once; still loading: ${
        waitingOn.length > 0 ? waitingOn.join(", ") : "nothing (the load event never fired)"
      }`,
    );
    return navigate(bounded);
  }
}

type InstrumentedPage = { goto: Page["goto"]; settleServerRenders: () => Promise<void> };
const instrumented = new WeakMap<Page, InstrumentedPage>();

/**
 * Makes `goto`, `reload` and `close` of a page wait for its server renders (bounded)
 * and `goto`/`reload` for hydration. Once per page: the context applies it to every
 * page it opens, the shared `page` fixture included. A spec that closes a page itself
 * (offline-message-delivery: "survives page close") used to cut a render mid-stream,
 * seen as "⨯ Error: The destination stream closed early." in the dev server log.
 * Returns the unwrapped `goto` (for the teardown's about:blank) and the settle step.
 */
function instrumentPage(page: Page): InstrumentedPage {
  const existing = instrumented.get(page);
  if (existing) return existing;
  const goto = page.goto.bind(page);
  const reload = page.reload.bind(page);
  const close = page.close.bind(page);
  const settleServerRenders = trackServerRenders(page);
  const pendingRequests = trackPendingRequests(page);
  page.goto = async (...[url, options]: Parameters<Page["goto"]>) => {
    await settleServerRenders();
    const response = await navigateOrRetryStall(
      page,
      `goto(${url})`,
      options,
      (bounded) => goto(url, bounded),
      pendingRequests,
    );
    await waitForHydration(page);
    return response;
  };
  page.reload = async (...[options]: Parameters<Page["reload"]>) => {
    await settleServerRenders();
    const response = await navigateOrRetryStall(page, "reload()", options, (bounded) => reload(bounded), pendingRequests);
    await waitForHydration(page);
    return response;
  };
  page.close = async (...args: Parameters<Page["close"]>) => {
    await settleServerRenders();
    return close(...args);
  };
  const result = { goto, settleServerRenders };
  instrumented.set(page, result);
  return result;
}

/** Whether a spec has its stub API server (playwright.config's `stubApiPort`) up right now. */
function stubApiListening(): Promise<boolean> {
  return new Promise((resolve) => {
    const socket = connect({ host: "127.0.0.1", port: stubApiPort });
    socket.once("connect", () => {
      socket.destroy();
      resolve(true);
    });
    socket.once("error", () => resolve(false));
  });
}

/** Waits for the root layout's HydrationMarker; pages without the app shell just move on. */
async function waitForHydration(page: Page) {
  await page
    .waitForFunction(() => document.documentElement.dataset.hydrated === "true", undefined, { timeout: HYDRATION_TIMEOUT_MS })
    .catch(() => undefined);
}

/**
 * The shared `test`: a quiet browser context (below), and `page.goto` and `page.reload` resolve only once React has
 * hydrated the page, so a first tap is never lost on server-rendered HTML
 * (the cause of the intermittent "New entry" / "+ New PR" failures in CI).
 */
export const test = base.extend({
  // This worker's own web server (playwright.config.ts): with several workers
  // each has one, paired with its own stub API port.
  baseURL: async ({}, provide) => {
    await provide(webOrigin);
  },
  context: async ({ context }, provide) => {
    // `serviceWorkers: "block"` replaces `register` with one that resolves to
    // nothing and logs a warning each time; keep the same answer, without the warning.
    await context.addInitScript(() => {
      const container = navigator.serviceWorker;
      if (!container) return;
      container.register = async () => undefined as unknown as ServiceWorkerRegistration;
    });
    // Lowest-priority fallback (page routes and later routes win): an API call
    // a spec does not stub goes to the spec's stub API server when one is up,
    // and otherwise answers 404 here instead of being proxied to a closed port
    // (an ECONNREFUSED stack trace in the dev server log).
    await context.route("**/api/**", async (route) => {
      if (await stubApiListening()) return route.continue();
      return route.fulfill({ status: 404, contentType: "application/json", body: JSON.stringify({ error: "not_stubbed" }) });
    });
    // Pages a spec opens itself (`context.newPage()`) leave the same way as the shared one.
    context.on("page", (opened) => {
      instrumentPage(opened);
    });
    await provide(context);
    await Promise.all(context.pages().map((open) => instrumentPage(open).settleServerRenders()));
  },
  page: async ({ page }, provide) => {
    const { goto, settleServerRenders } = instrumentPage(page);
    await provide(page);
    // Teardown removes the routes before it closes the page, so a fetch the page fires
    // in that gap (a poll, a refetch on blur) skips the fallback above and is proxied to
    // the closed stub port: the "Failed to proxy … ECONNREFUSED 127.0.0.1:18302" noise
    // in the dev server log. Leaving for about:blank first stops the page's scripts
    // while the routes still answer. It is bounded: a renderer that does not unload in time
    // (the software-rendered 3D figure on a loaded CI runner, 2026-11-16) is left to the
    // context's own close, which ends the page without waiting for it, instead of holding
    // the test until "Tearing down "page" exceeded the test timeout".
    await settleServerRenders();
    await goto("about:blank", { timeout: TEARDOWN_NAVIGATION_TIMEOUT_MS }).catch(() => undefined);
  },
});
