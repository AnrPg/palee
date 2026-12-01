import { defineConfig, devices } from "@playwright/test";

const port = Number(process.env.PLAYWRIGHT_PORT ?? 18301);
// Server-side reads (the public box page) go to a stub API the specs start on this port.
export const stubApiPort = Number(process.env.PLAYWRIGHT_STUB_API_PORT ?? 18302);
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

// PLAYWRIGHT_SERVER=production serves a production build instead of the dev
// server. The dev server compiles each route on its first request, which on
// CI made the suite take an hour and time tests out while a route compiled;
// the build compiles everything once, up front. Local runs keep the dev
// server (and an already running one) unless they ask for the build.
const production = process.env.PLAYWRIGHT_SERVER === "production";
const distDir = ".next-playwright";
// The build is `output: "standalone"` (next.config.ts), which `next start`
// refuses to serve properly: it is served the way the Dockerfile serves it,
// by the standalone server.js, with the static files copied next to it.
const standaloneDir = `${distDir}/standalone`;
const serverCommand = production
  ? [
      `NEXT_DIST_DIR=${distDir} npm run build`,
      `rm -rf ${standaloneDir}/${distDir}/static ${standaloneDir}/public`,
      `cp -R ${distDir}/static ${standaloneDir}/${distDir}/static`,
      `cp -R public ${standaloneDir}/public`,
      `HOSTNAME=127.0.0.1 PORT=${port} node ${standaloneDir}/server.js`,
    ].join(" && ")
  : `NEXT_DIST_DIR=${distDir} npm run dev -- -H 127.0.0.1 -p ${port}`;

export default defineConfig({
  testDir: "./e2e",
  workers: 1,
  timeout: 60_000,
  expect: {
    timeout: 10_000,
  },
  use: {
    baseURL: `http://127.0.0.1:${port}`,
    serviceWorkers: "block",
    trace: "retain-on-failure",
  },
  webServer: {
    command: serverCommand,
    url: `http://127.0.0.1:${port}`,
    env: { API_PROXY_TARGET: `http://127.0.0.1:${stubApiPort}`, PALEE_E2E: "1" },
    reuseExistingServer: !process.env.CI,
    // The production command builds before it serves.
    timeout: production ? 1_200_000 : 120_000,
  },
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
