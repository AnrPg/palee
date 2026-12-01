import { STARTUP_GUARD_SOURCE } from "./startup-guard-source";

/** ADR-881: the causes the start-up guard tells apart (see startup-guard-source.ts). */
export const STARTUP_FAILURE_CAUSES = [
  "browser-old",
  "browser-unknown",
  "offline",
  "network",
  "server",
  "slow",
  "updated",
  "bug",
] as const;

export type StartupFailureCause = (typeof STARTUP_FAILURE_CAUSES)[number];

/**
 * The oldest versions the app is built for: package.json "browserslist"
 * (iOS / Safari 12, Chrome / Edge / Firefox 111). Samsung Internet 22 runs
 * Chromium 111. Keep in step with browserslist.
 */
export const MINIMUM_BROWSERS = {
  ios: 12,
  safari: 12,
  chrome: 111,
  edge: 111,
  firefox: 111,
  samsung: 22,
} as const;

/** Every string the message may need, already in the person's language. */
export const STARTUP_COPY_KEYS = [
  "brand",
  "howToFix",
  "oldIosTitle",
  "oldIosBody",
  "stepsIos",
  "oldIosEngine",
  "oldIosNoUpdate",
  "oldTitle",
  "oldBody",
  "stepsChrome",
  "stepsEdge",
  "stepsFirefox",
  "stepsSafariMac",
  "stepsAndroid",
  "stepsInApp",
  "stepsGeneric",
  "otherBrowsers",
  "unknownTitle",
  "unknownBody",
  "offlineTitle",
  "offlineBody",
  "networkTitle",
  "networkBody",
  "networkWeak",
  "networkPortal",
  "networkBlocker",
  "networkVpn",
  "serverTitle",
  "serverBody",
  "slowTitle",
  "slowBody",
  "updatedTitle",
  "updatedBody",
  "bugTitle",
  "bugBody",
  "retry",
  "contactUs",
  "supportSubject",
  "supportBody",
  "codeLabel",
] as const;

export type StartupCopyKey = (typeof STARTUP_COPY_KEYS)[number];

export type StartupGuardConfig = {
  copy: Record<StartupCopyKey, string>;
  min: typeof MINIMUM_BROWSERS;
  /** Where the guard reports a failed start (POST, JSON). */
  report: string | null;
  supportEmail: string | null;
  bootTimeoutMs?: number;
  /** Install the API only, without listening or showing anything (mockups, tests). */
  preview?: boolean;
};

/** JSON that is safe inside an inline <script> (no `</script>`, no U+2028). */
function inlineJson(value: unknown): string {
  return JSON.stringify(value)
    .replace(/</g, "\\u003c")
    .replace(/>/g, "\\u003e")
    .replace(/&/g, "\\u0026")
    .replace(/\u2028/g, "\\u2028")
    .replace(/\u2029/g, "\\u2029");
}

/** The inline script for the root layout's <head>: plain ES5, runs at once. */
export function startupGuardScript(config: StartupGuardConfig): string {
  return `(${STARTUP_GUARD_SOURCE.trim()})(window, document, ${inlineJson(config)});`;
}

/** What the guard puts on `window` (startup-guard-source.ts). */
export type StartupGuardApi = {
  booted: () => void;
  code: string;
  show: (cause: StartupFailureCause, device?: Record<string, unknown>) => void;
};

declare global {
  interface Window {
    __paleeStartup?: StartupGuardApi;
  }
}
