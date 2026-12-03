import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";

import { parse } from "acorn";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import en from "../../../messages/en.json";
import el from "../../../messages/el.json";
import { STARTUP_GUARD_SOURCE } from "./startup-guard-source";
import { MINIMUM_BROWSERS, STARTUP_COPY_KEYS, startupGuardScript, type StartupGuardConfig } from "./startup-guard";

const UA = {
  iphoneIos11:
    "Mozilla/5.0 (iPhone; CPU iPhone OS 11_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/11.0 Mobile/15E148 Safari/604.1",
  iphoneIos12Chrome:
    "Mozilla/5.0 (iPhone; CPU iPhone OS 12_5_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/103.0.5060.63 Mobile/15E148 Safari/604.1",
  ipadDesktop:
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_6) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/11.1 Safari/605.1.15",
  chrome98Windows:
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/98.0.4758.102 Safari/537.36",
  chrome120Windows:
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
  chrome100Android:
    "Mozilla/5.0 (Linux; Android 10; SM-G973F) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/100.0.4896.127 Mobile Safari/537.36",
  webview90Android:
    "Mozilla/5.0 (Linux; Android 9; SM-J530F; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/90.0.4430.91 Mobile Safari/537.36",
  edge100: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/100.0 Safari/537.36 Edg/100.0.1185.36",
  firefox100: "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:100.0) Gecko/20100101 Firefox/100.0",
  safari11Mac:
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_13_6) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/11.1.2 Safari/605.1.15",
  unknown: "SomeOddBrowser/1.0",
};

function copyFor(messages: { StartupFailure: Record<string, string> }) {
  return Object.fromEntries(STARTUP_COPY_KEYS.map((key) => [key, messages.StartupFailure[key]])) as StartupGuardConfig["copy"];
}

type Probe = { status: number };
let probe: Probe = { status: 200 };
let beacons: Array<{ url: string; body: Record<string, unknown> }> = [];

class FakeXhr {
  readyState = 0;
  status = 0;
  timeout = 0;
  onreadystatechange: (() => void) | null = null;
  ontimeout: (() => void) | null = null;
  onerror: (() => void) | null = null;
  open() {}
  setRequestHeader() {}
  send() {
    setTimeout(() => {
      this.readyState = 4;
      this.status = probe.status;
      this.onreadystatechange?.();
    }, 50);
  }
}

function setNavigator(ua: string, online = true) {
  Object.defineProperty(window.navigator, "userAgent", { value: ua, configurable: true });
  Object.defineProperty(window.navigator, "onLine", { value: online, configurable: true });
  Object.defineProperty(window.navigator, "maxTouchPoints", { value: ua === UA.ipadDesktop ? 5 : 0, configurable: true });
}

function install(ua: string, options: { online?: boolean; config?: Partial<StartupGuardConfig> } = {}) {
  setNavigator(ua, options.online ?? true);
  const script = startupGuardScript({
    copy: copyFor(en),
    min: MINIMUM_BROWSERS,
    report: "/api/startup-reports",
    supportEmail: "help@example.com",
    ...options.config,
  });
  new Function(script)();
}

function overlay() {
  return document.getElementById("palee-startup-failure");
}

function addScript(src: string) {
  const script = document.createElement("script");
  script.src = src;
  document.head.appendChild(script);
  return script;
}

function failToLoad(element: HTMLElement) {
  element.dispatchEvent(new Event("error"));
}

function throwFromChunk(error: Error, filename = `${window.location.origin}/_next/static/chunks/app.js`) {
  window.dispatchEvent(
    new ErrorEvent("error", { error, message: `${error.name}: ${error.message}`, filename, cancelable: true }),
  );
}

// The errors these tests raise are the page's, not the test run's.
function swallow(event: Event) {
  event.preventDefault();
  event.stopImmediatePropagation();
}

beforeEach(() => {
  window.addEventListener("error", swallow);
  vi.useFakeTimers();
  probe = { status: 200 };
  beacons = [];
  document.head.innerHTML = "";
  document.body.innerHTML = "";
  window.sessionStorage.clear();
  vi.stubGlobal("XMLHttpRequest", FakeXhr);
  Object.defineProperty(window.navigator, "sendBeacon", {
    configurable: true,
    value: (url: string, data: Blob) => {
      void data.text().then((text) => beacons.push({ url, body: JSON.parse(text) }));
      return true;
    },
  });
  vi.spyOn(window.performance, "getEntriesByType").mockReturnValue([]);
});

afterEach(() => {
  window.removeEventListener("error", swallow);
  window.__paleeStartup?.booted();
  delete window.__paleeStartup;
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
  vi.useRealTimers();
});

describe("the start-up guard script", () => {
  it("is plain ES5, so the oldest browser can run it and tell what is wrong", () => {
    expect(() => parse(`(${STARTUP_GUARD_SOURCE.trim()})`, { ecmaVersion: 5 })).not.toThrow();
    const script = startupGuardScript({ copy: copyFor(el), min: MINIMUM_BROWSERS, report: "/r", supportEmail: null });
    expect(() => parse(script, { ecmaVersion: 5 })).not.toThrow();
  });

  it("cannot be closed early by copy that contains </script>", () => {
    const copy = { ...copyFor(en), bugTitle: "</script><script>alert(1)</script>" };
    const script = startupGuardScript({ copy, min: MINIMUM_BROWSERS, report: null, supportEmail: null });
    expect(script).not.toContain("</script>");
  });

  it("has every string in every language", () => {
    // Read and parse the files directly: importing twelve 1–2 MB JSON files through Vite's
    // transform takes seconds and timed out on CI.
    const dir = path.join(__dirname, "../../../messages");
    const locales = readdirSync(dir).filter((file) => file.endsWith(".json")).map((file) => file.slice(0, -".json".length));
    expect(locales).toEqual(expect.arrayContaining(["ar", "bg", "de", "el", "en", "es", "fr", "he", "it", "nl", "pt-PT", "ru"]));
    for (const locale of locales) {
      const messages = JSON.parse(readFileSync(path.join(dir, `${locale}.json`), "utf8")) as { StartupFailure: Record<string, string> };
      for (const key of STARTUP_COPY_KEYS) expect(messages.StartupFailure[key], `${locale}.${key}`).toBeTruthy();
    }
  });
});

describe("when the app starts", () => {
  it("does nothing once the app says it started", () => {
    install(UA.chrome120Windows);
    window.__paleeStartup?.booted();
    throwFromChunk(new SyntaxError("Unexpected token '?'"));
    vi.advanceTimersByTime(30_000);
    expect(overlay()).toBeNull();
    expect(beacons).toHaveLength(0);
  });

  it("stands aside when a slow start finishes after the message showed", () => {
    addScript("/_next/static/chunks/main.js");
    install(UA.chrome120Windows);
    vi.advanceTimersByTime(10_000);
    expect(overlay()?.dataset.cause).toBe("slow");
    window.__paleeStartup?.booted();
    expect(overlay()).toBeNull();
  });
});

describe("an old browser", () => {
  it("on an old iPhone: names the iOS it has and needs, how to update, and that other browsers do not help", () => {
    install(UA.iphoneIos11);
    const root = overlay();
    expect(root?.dataset.cause).toBe("browser-old");
    expect(root?.textContent).toContain("Your iPhone needs a newer iOS for Palee");
    expect(root?.textContent).toContain("Palee needs iOS 12 or later. Your iPhone has iOS 11.4.");
    expect(root?.textContent).toContain("Settings → General → Software Update");
    expect(root?.textContent).toContain("switching browsers will not help");
    expect(root?.textContent).toContain("Apple no longer releases new versions");
    // No «try again» (it would change nothing) and no other browsers (same engine).
    expect(root?.querySelector("[data-psf-retry]")).toBeNull();
    expect(root?.querySelector(".psf-browser")).toBeNull();
  });

  it("keeps the old-browser message when the scripts then fail too", () => {
    const script = addScript("/_next/static/chunks/main.js");
    install(UA.iphoneIos11);
    failToLoad(script);
    throwFromChunk(new SyntaxError("Unexpected token '?'"));
    vi.advanceTimersByTime(20_000);
    expect(overlay()?.dataset.cause).toBe("browser-old");
  });

  it("on an iPad that asks for the desktop site, still speaks of the iPad's iOS", () => {
    install(UA.ipadDesktop);
    expect(overlay()?.textContent).toContain("Your iPad has iOS 11.1.");
  });

  it("on an old desktop Chrome: version, update steps and three browsers to install, no retry", () => {
    install(UA.chrome98Windows);
    const root = overlay();
    expect(root?.dataset.cause).toBe("browser-old");
    expect(root?.textContent).toContain("Your Chrome is too old for Palee");
    expect(root?.textContent).toContain("Palee needs Chrome 111 or later. You have version 98.");
    expect(root?.textContent).toContain("About Google Chrome");
    const links = Array.from(root?.querySelectorAll<HTMLAnchorElement>(".psf-browser") ?? []).map((a) => a.href);
    expect(links).toEqual([
      "https://www.google.com/chrome/",
      "https://www.mozilla.org/firefox/new/",
      "https://www.microsoft.com/edge/download",
    ]);
    expect(root?.querySelector("[data-psf-retry]")).toBeNull();
  });

  it.each([
    [UA.edge100, "About Microsoft Edge"],
    [UA.firefox100, "About Firefox"],
    [UA.safari11Mac, "System Settings → General → Software Update"],
    [UA.chrome100Android, "Open the Play Store, search for “Chrome”"],
    [UA.webview90Android, "inside another app"],
  ])("gives the update steps for this browser (%s)", (ua, steps) => {
    install(ua);
    expect(overlay()?.textContent).toContain(steps);
  });

  it("lacking what the app cannot do without, says so at once", () => {
    vi.stubGlobal("fetch", undefined);
    install(UA.unknown);
    expect(overlay()?.dataset.cause).toBe("browser-old");
    expect(overlay()?.textContent).toContain("Your browser cannot run Palee");
  });

  it("an iPhone on iOS 12 with a script it cannot parse is our fault, not the phone's", () => {
    install(UA.iphoneIos12Chrome);
    expect(overlay()).toBeNull();
    throwFromChunk(new SyntaxError("Unexpected token '.'"));
    vi.advanceTimersByTime(1_500);
    expect(overlay()?.dataset.cause).toBe("bug");
    expect(overlay()?.textContent).toContain("The fault is ours");
    expect(overlay()?.querySelector("[data-psf-retry]")).not.toBeNull();
  });

  it("a browser we cannot name that cannot parse the app gets the generic message", () => {
    install(UA.unknown);
    throwFromChunk(new SyntaxError("Unexpected token"));
    vi.advanceTimersByTime(1_500);
    expect(overlay()?.dataset.cause).toBe("browser-unknown");
    expect(overlay()?.textContent).toContain("Chrome, Edge and Firefox 111 or later, and in Safari 12 or later");
    expect(overlay()?.querySelectorAll(".psf-browser")).toHaveLength(3);
  });
});

describe("a download that failed", () => {
  it("offline: says so, with retry", () => {
    const script = addScript("/_next/static/chunks/main.js");
    install(UA.chrome120Windows, { online: false });
    failToLoad(script);
    vi.advanceTimersByTime(1_500);
    expect(overlay()?.dataset.cause).toBe("offline");
    expect(overlay()?.textContent).toContain("You are not connected to the internet");
    expect(overlay()?.querySelector("[data-psf-retry]")).not.toBeNull();
  });

  it("the file is there but did not arrive: lists the usual causes (Wi-Fi sign-in, blocker, VPN)", () => {
    const script = addScript("/_next/static/chunks/main.js");
    install(UA.chrome120Windows);
    failToLoad(script);
    vi.advanceTimersByTime(1_500 + 100);
    const root = overlay();
    expect(root?.dataset.cause).toBe("network");
    expect(root?.textContent).toContain("asks you to sign in");
    expect(root?.textContent).toContain(`add ${window.location.host} to its exceptions`);
    expect(root?.querySelector("[data-psf-retry]")).not.toBeNull();
  });

  it("no answer from the server at all is a connection problem", () => {
    probe = { status: 0 };
    const script = addScript("/_next/static/chunks/main.js");
    install(UA.chrome120Windows);
    failToLoad(script);
    vi.advanceTimersByTime(1_600);
    expect(overlay()?.dataset.cause).toBe("network");
  });

  it("the server answers with an error: our servers, not the person", () => {
    probe = { status: 503 };
    const script = addScript("/_next/static/chunks/main.js");
    install(UA.chrome120Windows);
    failToLoad(script);
    vi.advanceTimersByTime(1_600);
    expect(overlay()?.dataset.cause).toBe("server");
    expect(overlay()?.textContent).toContain("It is not you or your device");
  });

  it("the file is gone (a release replaced it): reloads once, then calls it a fault", () => {
    probe = { status: 404 };
    const script = addScript("/_next/static/chunks/old.js");
    install(UA.chrome120Windows);
    failToLoad(script);
    vi.advanceTimersByTime(1_600);
    expect(overlay()?.dataset.cause).toBe("updated");
    expect(window.sessionStorage.getItem("palee-startup-reloaded-at")).not.toBeNull();

    document.body.innerHTML = "";
    const again = addScript("/_next/static/chunks/old.js");
    install(UA.chrome120Windows);
    failToLoad(again);
    vi.advanceTimersByTime(1_600);
    expect(overlay()?.dataset.cause).toBe("bug");
  });

  it("a chunk the app loads later that fails (ChunkLoadError) counts as a failed download", () => {
    install(UA.chrome120Windows);
    const error = new Error("Loading chunk 123 failed. (error: /_next/static/chunks/123.js)");
    error.name = "ChunkLoadError";
    window.dispatchEvent(Object.assign(new Event("unhandledrejection"), { reason: error }));
    vi.advanceTimersByTime(1_600);
    expect(overlay()?.dataset.cause).toBe("network");
  });
});

describe("no start and no clear cause", () => {
  it("an error thrown while starting: our fault, a code to quote, retry and a prefilled email", async () => {
    install(UA.chrome120Windows);
    throwFromChunk(new TypeError("undefined is not a function"));
    vi.advanceTimersByTime(10_000);
    const root = overlay();
    expect(root?.dataset.cause).toBe("bug");
    const code = window.__paleeStartup?.code ?? "";
    expect(code).toMatch(/^[A-Z2-9]{6}$/);
    expect(root?.textContent).toContain(`Error code: ${code}`);
    const mail = root?.querySelector<HTMLAnchorElement>('a[href^="mailto:"]');
    expect(mail?.href).toContain("help@example.com");
    expect(decodeURIComponent(mail?.href ?? "")).toContain(code);

    await vi.runAllTimersAsync();
    expect(beacons).toHaveLength(1);
    expect(beacons[0]).toMatchObject({
      url: "/api/startup-reports",
      body: { cause: "bug", code, browser: "chrome", browser_version: 120, error_kind: "runtime" },
    });
    expect(String(beacons[0].body.error_message)).toContain("undefined is not a function");
  });

  it("ignores errors from extensions and other sites", () => {
    install(UA.chrome120Windows);
    throwFromChunk(new SyntaxError("Unexpected token"), "chrome-extension://abc/content.js");
    vi.advanceTimersByTime(2_000);
    expect(overlay()).toBeNull();
  });

  it("escapes what it shows", () => {
    install(UA.chrome120Windows, { config: { copy: { ...copyFor(en), bugTitle: "<img src=x onerror=alert(1)>" } } });
    vi.advanceTimersByTime(10_000);
    expect(overlay()?.querySelector("img")).toBeNull();
    expect(overlay()?.textContent).toContain("<img src=x onerror=alert(1)>");
  });

  it("shows Greek to a Greek visitor", () => {
    install(UA.iphoneIos11, { config: { copy: copyFor(el) } });
    expect(overlay()?.textContent).toContain("Το iPhone σου χρειάζεται νεότερο iOS για το Palee");
    expect(overlay()?.textContent).toContain("Ρυθμίσεις → Γενικά → Ενημέρωση λογισμικού");
  });
});
