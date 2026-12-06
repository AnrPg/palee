import { defineConfig, devices } from "@playwright/test";

// PLAYWRIGHT_SERVER=production serves a production build instead of the dev
// server. The dev server compiles each route on its first request, which on
// CI made the suite take an hour and time tests out while a route compiled;
// the build compiles everything once, up front. Local runs keep the dev
// server (and an already running one) unless they ask for the build.
const production = process.env.PLAYWRIGHT_SERVER === "production";
// Several workers (PLAYWRIGHT_WORKERS, production build only): a spec's stub
// API listens on a fixed port and answers whatever the web server proxies to
// it, so two workers on one pair of ports would answer each other's pages.
// Each worker gets its own pair instead: its own server of the one build, and
// its own stub API port. Worker 0 has the ports a single worker always had.
const workers = production ? Math.max(1, Number(process.env.PLAYWRIGHT_WORKERS ?? 1)) : 1;
const firstPort = Number(process.env.PLAYWRIGHT_PORT ?? 18301);
const firstStubApiPort = Number(process.env.PLAYWRIGHT_STUB_API_PORT ?? 18302);
const portOf = (worker: number) => firstPort + 2 * worker;
const stubApiPortOf = (worker: number) => firstStubApiPort + 2 * worker;
const originOf = (worker: number) => `http://127.0.0.1:${portOf(worker)}`;
const stubApiOf = (worker: number) => `http://127.0.0.1:${stubApiPortOf(worker)}`;
// Playwright sets TEST_PARALLEL_INDEX in a worker process before it loads
// this file; the runner itself, which starts the servers, has none.
const worker = Number(process.env.TEST_PARALLEL_INDEX ?? 0);
/** The web server this worker's pages open (the shared `test` sets it as `baseURL`). */
export const webOrigin = originOf(worker);
// Server-side reads (the public box page) go to a stub API the specs start on this port.
export const stubApiPort = stubApiPortOf(worker);
const executablePath = process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE_PATH;
// Software WebGL (SwiftShader through ANGLE) so the maps and the 3D body
// figure render the same on a GPU-less CI runner as on a laptop.
// Specs that set their own launch options extend these rather than replace them.
export const chromeArgs = [
  "--use-angle=swiftshader",
  "--enable-unsafe-swiftshader",
  "--ignore-gpu-blocklist",
  // Docker gives /dev/shm 64 MB, which crashes Chrome's GPU process.
  "--disable-dev-shm-usage",
];
const launchOptions = executablePath ? { executablePath, args: chromeArgs } : { args: chromeArgs };

const distDir = ".next-playwright";
// The build is `output: "standalone"` (next.config.ts), which `next start`
// refuses to serve properly: it is served the way the Dockerfile serves it,
// by the standalone server.js, with the static files copied next to it.
const standaloneDir = `${distDir}/standalone`;
const serve = (index: number) => `HOSTNAME=127.0.0.1 PORT=${portOf(index)} node ${standaloneDir}/server.js`;
const build = [
  `NEXT_DIST_DIR=${distDir} npm run build`,
  `rm -rf ${standaloneDir}/${distDir}/static ${standaloneDir}/public`,
  `cp -R ${distDir}/static ${standaloneDir}/${distDir}/static`,
  `cp -R public ${standaloneDir}/public`,
].join(" && ");
// The /api rewrite is fixed at build time, so the build is told every
// worker's pair (next.config.ts picks the stub API by the Host a request came
// to). Server-side reads take API_PROXY_TARGET when the server starts.
const apiProxies = Array.from({ length: workers }, (_, index) => `127.0.0.1:${portOf(index)}=${stubApiOf(index)}`).join(",");
// Playwright starts these one after the other, so the build (first) is there
// before the other workers' servers start.
const webServers = Array.from({ length: workers }, (_, index) => ({
  command: production
    ? index === 0
      ? `${build} && ${serve(index)}`
      : serve(index)
    : `NEXT_DIST_DIR=${distDir} npm run dev -- -H 127.0.0.1 -p ${portOf(index)}`,
  url: originOf(index),
  env: {
    API_PROXY_TARGET: stubApiOf(index),
    PALEE_E2E: "1",
    ...(workers > 1 ? { PALEE_E2E_API_PROXIES: apiProxies } : {}),
  },
  reuseExistingServer: !process.env.CI,
  // The production command builds before it serves.
  timeout: production && index === 0 ? 1_200_000 : 120_000,
}));

export default defineConfig({
  testDir: "./e2e",
  workers,
  // One retry on the production build (CI). With three workers, each with its own server and a
  // software-rendered Chrome on one runner, a test can lose its whole 60 s to a runner stall
  // before its first navigation even times out (Gitea CI, 2026-12-03: body-devices
  // "the watch row…" on mobile-chrome hit the test timeout inside its first, still-bounded
  // `goto("/me/devices")`, and its teardown overran too; the same test passed on chromium).
  // The in-test retry in e2e/support/test.ts cannot help a test whose time is already gone,
  // and a stalled browser stays stalled; Playwright's retry starts a fresh worker and browser.
  // A test that passes only on the retry is still reported, as "flaky", in the summary.
  retries: production ? 1 : 0,
  timeout: 60_000,
  expect: {
    timeout: 10_000,
  },
  use: {
    baseURL: webOrigin,
    serviceWorkers: "block",
    trace: "retain-on-failure",
    // The app's motion (ANR 2026-12-05: page rise, drawer slide-in, tab pop,
    // staggered cards, press scale) animates translate/scale for ~0.5 s after a
    // page or panel appears. Layout assertions read getBoundingClientRect, which
    // includes those transforms, so they raced the animations (Gitea CI
    // 2026-12-06: billing tabs at 320 px, the staff class drawer, the bell swipe
    // starting off-screen, the Γύρω μου bar). Every test runs with reduced
    // motion, where the app shows the finished state at once; motion itself is
    // covered by the unit tests in lib/motion.
    contextOptions: { reducedMotion: "reduce" },
  },
  webServer: webServers,
  projects: [
    {
      name: "chromium",
      use: { ...devices["Desktop Chrome"], launchOptions },
    },
    {
      name: "mobile-chrome",
      use: { ...devices["Pixel 7"], launchOptions },
    },
  ],
});
