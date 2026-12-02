import path from "node:path";

import type { NextConfig } from "next";
import createNextIntlPlugin from "next-intl/plugin";

import { BUDDY_REDIRECTS } from "./src/components/buddy/buddy-links";
import { AROUND_KIND_REDIRECTS, MEMBER_EXACT_MOVES, MEMBER_ROUTE_MOVES } from "./src/lib/member-routes";

const withNextIntl = createNextIntlPlugin("./src/i18n/request.ts");

const nextConfig: NextConfig = {
  output: "standalone",
  // package.json "browserslist" reaches back to iOS 12, the oldest an iPhone
  // XS Max runs: Next.js 16 alone targets Safari 16.4, and its scripts then
  // fail to parse on older phones, so the page never starts and the start-up
  // splash stays for good. Packages that ship syntax newer than the target
  // (class fields and static blocks, `?.`, `??`) are compiled down with the
  // app; scripts/check-browser-support.mjs fails the build when any page
  // script would still not parse there, and names what to add here.
  transpilePackages: [
    "@formatjs/fast-memoize",
    "@formatjs/icu-messageformat-parser",
    "@formatjs/icu-skeleton-parser",
    "@formatjs/intl-localematcher",
    "@reduxjs/toolkit",
    "@tanstack/query-core",
    "@tanstack/react-query",
    "es-toolkit",
    "fast-png",
    "immer",
    "intl-messageformat",
    "iobuffer",
    "next",
    "next-intl",
    "react-redux",
    "recharts",
    "reselect",
    "use-intl",
  ],
  distDir: process.env.NEXT_DIST_DIR ?? ".next",
  // Under Playwright the dev indicator (bottom-left) sits over buttons on a
  // phone-sized page and swallows taps; build errors still show.
  // And no server read outlives its request (e2e/support/no-data-cache.cjs).
  ...(process.env.PALEE_E2E === "1"
    ? {
        devIndicators: false as const,
        cacheHandler: path.resolve("e2e/support/no-data-cache.cjs"),
        cacheMaxMemorySize: 0,
      }
    : {}),
  turbopack: {
    root: process.cwd(),
  },
  typescript: {
    tsconfigPath: "tsconfig.next.json",
  },
  experimental: {
    // Dev-only /api rewrite: the workout assistant can take longer than the
    // 30 s default. Production routes /api straight to Phoenix via Caddy.
    proxyTimeout: 90_000,
    // Pages are client shells that fetch their own data, so a page's RSC
    // payload carries no user data and can be reused across navigations:
    // revisiting a page needs no server round trip (one less wait per tap
    // on high-latency mobile networks).
    staleTimes: {
      dynamic: 300,
    },
  },
  // ADR-164: the dev-only anatomy preview (`page.dev.tsx`) is a route in `next dev` only,
  // and in the production build Playwright serves (PALEE_E2E): anatomy-figure.spec.ts opens it.
  pageExtensions:
    process.env.NODE_ENV === "production" && process.env.PALEE_E2E !== "1"
      ? ["tsx", "ts", "jsx", "js"]
      : ["dev.tsx", "tsx", "ts", "jsx", "js"],
  async headers() {
    // ADR-164: atlas files are versioned by folder (v1), so they never change in place.
    return [
      {
        source: "/anatomy/v1/:file*",
        headers: [{ key: "Cache-Control", value: "public, max-age=31536000, immutable" }],
      },
    ];
  },
  // ADR-137: member pages moved under their tab; old links keep working.
  // Temporary (307) while the redesign settles, so a later move is not cached.
  async redirects() {
    // ADR-160: the API's paths for buddy screens open the web's.
    const buddy = BUDDY_REDIRECTS.map((entry) => ({ ...entry, permanent: false }));
    const aroundKinds = AROUND_KIND_REDIRECTS.map((entry) => ({ ...entry, permanent: false }));
    // ADR-196: exact old paths that open a place on another page.
    const exact = MEMBER_EXACT_MOVES.flatMap(([from, to]) => [
      { source: from, destination: to, permanent: false },
      { source: `/org/:organization_slug${from}`, destination: `/org/:organization_slug${to}`, permanent: false },
    ]);
    return [...buddy, ...aroundKinds, ...exact, ...MEMBER_ROUTE_MOVES.flatMap(([from, to]) => [
      { source: `${from}/:path*`, destination: `${to}/:path*`, permanent: false },
      {
        source: `/org/:organization_slug${from}/:path*`,
        destination: `/org/:organization_slug${to}/:path*`,
        permanent: false,
      },
    ])];
  },
  async rewrites() {
    const proxyTarget = process.env.API_PROXY_TARGET ?? "http://127.0.0.1:4000";
    // Playwright with several workers (playwright.config.ts) serves this one
    // build once per worker, each with its own stub API. A rewrite is fixed
    // when the app is built, so the build lists every worker's
    // `host:port=stub API` and the Host a request came to picks the stub.
    const e2eApiProxies = (process.env.PALEE_E2E === "1" ? (process.env.PALEE_E2E_API_PROXIES ?? "") : "")
      .split(",")
      .filter(Boolean)
      .map((pair) => {
        const [host, target] = pair.split("=");
        return {
          source: "/api/:path*",
          has: [{ type: "header" as const, key: "host", value: host.replaceAll(".", "\\.") }],
          destination: `${target}/api/:path*`,
        };
      });

    return [
      {
        source: "/org/:organization_slug/:path*",
        destination: "/:path*",
      },
      ...e2eApiProxies,
      {
        source: "/api/:path*",
        destination: `${proxyTarget}/api/:path*`,
      },
    ];
  },
};

export default withNextIntl(nextConfig);
