/**
 * ADR-881: the start-up guard, the first script of every page.
 *
 * It runs before any Next.js chunk, so it must parse and run on every browser
 * that can reach the site, however old: it is plain ES5 kept in a string
 * (never compiled, never minified differently from what the tests run), and
 * `startup-guard-source.test.ts` parses it as ES5. It only reads the page's
 * state and the copy the server gave it (`config`); it calls nothing of the app.
 *
 * What it does: until the app says it started (`window.__paleeStartup.booted()`,
 * from HydrationMarker), it listens for what can stop the start (a script that
 * does not download, a script the browser cannot parse, an error thrown while
 * starting) and, if the app has not started in time, finds the real cause and
 * covers the page with a message for that cause: an old browser (what to update
 * and how, on this device), no connection, a download that failed (and why it
 * usually does), our servers, a release that replaced the page's scripts (it
 * reloads once by itself), or a fault of ours (a code to quote). Each case is
 * reported once to the API (`config.report`). Once the app has started it does
 * nothing more.
 *
 * Do not use in this file: let/const, arrow functions, template literals,
 * classes, default or rest parameters, destructuring, for…of, `catch {}`
 * without a binding, or any built-in newer than ES5 without checking for it.
 */

import { APP_THEMES, DEFAULT_THEME_SLUG } from "@/lib/theme";
// The page's own colours when the theme's CSS did not load: the default
// theme's tokens (lib/theme.ts), written into the source as plain text.
const FALLBACK = APP_THEMES[DEFAULT_THEME_SLUG].tokens;

export const STARTUP_GUARD_SOURCE = String.raw`
function (window, document, config) {
  var BOOT_TIMEOUT_MS = config.bootTimeoutMs || 10000;
  var GRACE_MS = 1500;
  var RECHECK_MS = 5000;
  var PROBE_TIMEOUT_MS = 6000;
  var RELOAD_KEY = "palee-startup-reloaded-at";
  var copy = config.copy || {};
  var state = {
    booted: false,
    shown: null,
    reported: false,
    errors: [],
    loadFailures: [],
    timer: null,
    waitingOnline: false,
    code: makeCode()
  };

  function makeCode() {
    var alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    var out = "";
    for (var i = 0; i < 6; i++) out += alphabet.charAt(Math.floor(Math.random() * alphabet.length));
    return out;
  }

  // ---------------------------------------------------------------- detection

  function num(value) {
    var n = parseInt(value, 10);
    return isNaN(n) ? null : n;
  }

  function version(major, minor) {
    if (major === null) return null;
    return minor ? major + "." + minor : String(major);
  }

  function match(ua, re) {
    var m = re.exec(ua);
    return m ? m : null;
  }

  /** Which device, system and browser this is, from what the browser tells. */
  function detect(ua, maxTouchPoints) {
    var info = { os: "other", device: null, osMajor: null, osVersion: null, browser: "other", browserName: null, major: null, inApp: false };
    var m;
    if ((m = match(ua, /\b(iPhone|iPad|iPod)\b[^)]*? OS (\d+)(?:_(\d+))?/))) {
      info.os = "ios";
      info.device = m[1];
      info.osMajor = num(m[2]);
      info.osVersion = version(info.osMajor, m[3] && m[3] !== "0" ? m[3] : null);
    } else if (/Macintosh/.test(ua) && maxTouchPoints > 1 && (m = match(ua, /Version\/(\d+)(?:\.(\d+))?/))) {
      // An iPad asks for the desktop site and says it is a Mac.
      info.os = "ios";
      info.device = "iPad";
      info.osMajor = num(m[1]);
      info.osVersion = version(info.osMajor, m[2] && m[2] !== "0" ? m[2] : null);
    } else if (/Android/.test(ua)) {
      info.os = "android";
    } else if (/Macintosh|Mac OS X/.test(ua)) {
      info.os = "mac";
    } else if (/Windows/.test(ua)) {
      info.os = "windows";
    } else if (/Linux|CrOS/.test(ua)) {
      info.os = "linux";
    }

    if (info.os === "ios") {
      // Every browser on iOS runs Safari's engine: the system is what counts.
      info.browser = /CriOS/.test(ua) ? "chrome" : /FxiOS/.test(ua) ? "firefox" : /EdgiOS/.test(ua) ? "edge" : "safari";
      info.inApp = /FBAN|FBAV|Instagram|Line\/|GSA\//.test(ua);
      return info;
    }

    if ((m = match(ua, /SamsungBrowser\/(\d+)/))) {
      info.browser = "samsung";
      info.browserName = "Samsung Internet";
      info.major = num(m[1]);
    } else if ((m = match(ua, /Edg(?:e|A)?\/(\d+)/))) {
      info.browser = "edge";
      info.browserName = "Edge";
      info.major = num(m[1]);
    } else if ((m = match(ua, /(?:OPR|Opera)\/(\d+)/)) && (m = match(ua, /Chrome\/(\d+)/))) {
      info.browser = "opera";
      info.browserName = "Opera";
      info.major = num(m[1]);
    } else if ((m = match(ua, /Firefox\/(\d+)/))) {
      info.browser = "firefox";
      info.browserName = "Firefox";
      info.major = num(m[1]);
    } else if ((m = match(ua, /Chrome\/(\d+)/))) {
      info.browser = info.os === "android" && /; wv\)/.test(ua) ? "webview" : "chrome";
      info.browserName = "Chrome";
      info.major = num(m[1]);
    } else if (info.os === "mac" && (m = match(ua, /Version\/(\d+)(?:\.\d+)*(?:\.\d+)? Safari/))) {
      info.browser = "safari";
      info.browserName = "Safari";
      info.major = num(m[1]);
    }
    info.inApp = info.browser === "webview" || /FBAN|FBAV|Instagram/.test(ua);
    return info;
  }

  /** The oldest version this browser may be, or null when we cannot tell. */
  function minimumFor(info) {
    var min = config.min || {};
    if (info.os === "ios") return min.ios || null;
    if (info.browser === "safari") return min.safari || null;
    if (info.browser === "samsung") return min.samsung || null;
    if (info.browser === "firefox") return min.firefox || null;
    if (info.browser === "edge") return min.edge || null;
    if (info.browser === "chrome" || info.browser === "webview" || info.browser === "opera") return min.chrome || null;
    return null;
  }

  /** true: too old; false: new enough; null: we cannot tell. */
  function tooOld(info) {
    var min = minimumFor(info);
    var have = info.os === "ios" ? info.osMajor : info.major;
    if (min === null || have === null) return null;
    return have < min;
  }

  /** Built-ins the app cannot start without and that no polyfill adds. */
  function missingFeatures(win) {
    var missing = [];
    var checks = {
      Promise: typeof win.Promise === "function",
      fetch: typeof win.fetch === "function",
      Symbol: typeof win.Symbol === "function",
      Map: typeof win.Map === "function",
      WeakMap: typeof win.WeakMap === "function",
      Proxy: typeof win.Proxy === "function",
      Intl: typeof win.Intl === "object" && win.Intl !== null,
      "Object.assign": typeof Object.assign === "function"
    };
    for (var key in checks) {
      if (Object.prototype.hasOwnProperty.call(checks, key) && !checks[key]) missing.push(key);
    }
    return missing;
  }

  var info = detect(String(window.navigator && window.navigator.userAgent || ""), (window.navigator && window.navigator.maxTouchPoints) || 0);
  var missing = missingFeatures(window);

  // ----------------------------------------------------------- classification

  function sameOrigin(url) {
    if (!url) return false;
    var origin = window.location.protocol + "//" + window.location.host;
    return url.indexOf(origin + "/") === 0 || url.charAt(0) === "/";
  }

  function isSyntax(message, error) {
    if (error && error.name === "SyntaxError") return true;
    return /SyntaxError|Unexpected (token|identifier|keyword|string|number|private name|character)|Invalid regular expression|expected expression|Unexpected end of script|missing \) after|Invalid character/i.test(String(message || ""));
  }

  function chunkUrlFrom(message) {
    var m = /(https?:\/\/[^\s)]+|\/_next\/[^\s)]+)/.exec(String(message || ""));
    return m ? m[1] : null;
  }

  /**
   * The cause, from what happened. probe: the HTTP status of one failed
   * download asked again (0: no answer), or undefined when nothing failed to
   * download.
   */
  function classify(facts) {
    // Below the minimum, whatever else went wrong: updating comes first.
    if (facts.missing.length > 0 || facts.old === true) return "browser-old";
    if (facts.syntax) return facts.old === null ? "browser-unknown" : "bug";
    if (facts.loadFailed) {
      if (facts.online === false) return "offline";
      if (facts.probe === 404) return facts.reloadedRecently ? "bug" : "updated";
      if (facts.probe >= 500) return "server";
      return "network";
    }
    if (facts.online === false) return "offline";
    if (facts.pending > 0) return "slow";
    return "bug";
  }

  // ------------------------------------------------------------------ helpers

  function escapeHtml(value) {
    return String(value === null || value === undefined ? "" : value)
      .replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;").replace(/'/g, "&#39;");
  }

  function fill(template, values) {
    return String(template || "").replace(/\{(\w+)\}/g, function (whole, key) {
      return Object.prototype.hasOwnProperty.call(values, key) ? String(values[key]) : whole;
    });
  }

  function pendingScripts() {
    var scripts = document.getElementsByTagName("script");
    var done = {};
    var pending = 0;
    try {
      var entries = window.performance && window.performance.getEntriesByType ? window.performance.getEntriesByType("resource") : [];
      for (var i = 0; i < entries.length; i++) done[entries[i].name] = true;
    } catch (ignored) {
      return 0;
    }
    for (var j = 0; j < scripts.length; j++) {
      var src = scripts[j].src;
      if (src && src.indexOf("/_next/") !== -1 && !done[src]) pending++;
    }
    return pending;
  }

  function reloadedRecently() {
    try {
      var at = parseInt(window.sessionStorage.getItem(RELOAD_KEY) || "0", 10);
      return at > 0 && new Date().getTime() - at < 120000;
    } catch (ignored) {
      return true;
    }
  }

  function probe(url, done) {
    var finished = false;
    function finish(status) {
      if (finished) return;
      finished = true;
      done(status);
    }
    try {
      var xhr = new window.XMLHttpRequest();
      xhr.open("HEAD", url, true);
      xhr.timeout = PROBE_TIMEOUT_MS;
      xhr.onreadystatechange = function () {
        if (xhr.readyState === 4) finish(xhr.status || 0);
      };
      xhr.ontimeout = function () { finish(0); };
      xhr.onerror = function () { finish(0); };
      xhr.send();
      window.setTimeout(function () { finish(0); }, PROBE_TIMEOUT_MS + 500);
    } catch (ignored) {
      finish(0);
    }
  }

  // ------------------------------------------------------------------- report

  function report(cause) {
    if (state.reported || !config.report) return;
    state.reported = true;
    var first = state.errors[0] || null;
    var body = {
      code: state.code,
      cause: cause,
      path: window.location.pathname,
      user_agent: String(window.navigator && window.navigator.userAgent || "").slice(0, 400),
      os: info.os,
      os_version: info.osVersion,
      browser: info.browser,
      browser_version: info.major,
      online: window.navigator && typeof window.navigator.onLine === "boolean" ? window.navigator.onLine : null,
      missing: missing,
      error_kind: first ? first.kind : null,
      error_message: first ? String(first.message || "").slice(0, 500) : null,
      error_source: first && first.source ? String(first.source).split("?")[0].slice(0, 300) : (state.loadFailures[0] || null),
      error_count: state.errors.length + state.loadFailures.length,
      locale: document.documentElement.lang || null
    };
    var json;
    try {
      json = window.JSON.stringify(body);
    } catch (ignored) {
      return;
    }
    try {
      if (window.navigator.sendBeacon && window.Blob) {
        if (window.navigator.sendBeacon(config.report, new window.Blob([json], { type: "application/json" }))) return;
      }
    } catch (ignored) {}
    try {
      var xhr = new window.XMLHttpRequest();
      xhr.open("POST", config.report, true);
      xhr.setRequestHeader("Content-Type", "application/json");
      xhr.send(json);
    } catch (ignored) {}
  }

  // ------------------------------------------------------------------- render

  var STYLE = [
    "#palee-startup-failure{position:fixed;top:0;right:0;bottom:0;left:0;z-index:2147483647;overflow:auto;-webkit-overflow-scrolling:touch;",
    "background:var(--bg,${FALLBACK.bg});color:var(--text,${FALLBACK.text});font-family:Commissioner Variable,-apple-system,BlinkMacSystemFont,Segoe UI,Roboto,sans-serif;",
    "padding:max(24px,env(safe-area-inset-top)) 16px max(24px,env(safe-area-inset-bottom));box-sizing:border-box;line-height:1.5}",
    "#palee-startup-failure *{box-sizing:border-box}",
    "#palee-startup-failure .psf-card{max-width:30rem;margin:8vh auto 0;padding:24px;border-radius:24px;background:var(--panel,${FALLBACK.panel});border:1px solid var(--border,${FALLBACK.border})}",
    "#palee-startup-failure .psf-brand{font-weight:800;font-size:15px;letter-spacing:.02em;color:var(--primary,${FALLBACK.primary});margin:0 0 16px}",
    "#palee-startup-failure h1{font-size:21px;line-height:1.3;margin:0 0 10px;font-weight:750}",
    "#palee-startup-failure p{margin:0 0 12px;font-size:15px;color:var(--text-soft,${FALLBACK.textSoft})}",
    "#palee-startup-failure .psf-label{font-weight:700;color:var(--text,${FALLBACK.text});margin:16px 0 6px;font-size:15px}",
    "#palee-startup-failure ul,#palee-startup-failure ol{margin:0 0 12px;padding-inline-start:20px;font-size:15px;color:var(--text-soft,${FALLBACK.textSoft})}",
    "#palee-startup-failure li{margin:0 0 6px}",
    "#palee-startup-failure .psf-note{font-size:14px;color:var(--muted,${FALLBACK.muted});border-inline-start:3px solid var(--border-strong,${FALLBACK.borderStrong});padding-inline-start:10px}",
    "#palee-startup-failure .psf-browsers{display:flex;flex-wrap:wrap;gap:10px;margin:4px 0 12px}",
    "#palee-startup-failure .psf-browser{display:flex;align-items:center;gap:8px;padding:10px 14px;border-radius:16px;border:1px solid var(--border-strong,${FALLBACK.borderStrong});color:var(--text,${FALLBACK.text});text-decoration:none;font-weight:650;font-size:15px}",
    "#palee-startup-failure .psf-browser svg{width:24px;height:24px;flex:none}",
    "#palee-startup-failure .psf-actions{display:flex;flex-wrap:wrap;gap:10px;margin-top:18px}",
    "#palee-startup-failure .psf-primary{display:inline-block;padding:11px 18px;border-radius:16px;background:var(--primary,${FALLBACK.primary});color:var(--primary-contrast,${FALLBACK.primaryContrast});font-weight:700;text-decoration:none;font-size:15px}",
    "#palee-startup-failure .psf-secondary{display:inline-block;padding:11px 18px;border-radius:16px;border:1px solid var(--border-strong,${FALLBACK.borderStrong});color:var(--text-soft,${FALLBACK.textSoft});font-weight:650;text-decoration:none;font-size:15px}",
    "#palee-startup-failure .psf-code{margin:16px 0 0;font-size:13px;color:var(--muted,${FALLBACK.muted})}",
    "#palee-startup-failure .psf-code b{font-family:ui-monospace,Menlo,Consolas,monospace;letter-spacing:.06em}"
  ].join("");

  // Browser marks in the theme's own colour (currentColor), never brand colours.
  var BROWSERS = [
    { name: "Chrome", href: "https://www.google.com/chrome/", icon: '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="11" fill="currentColor" fill-opacity=".3"/><path d="M12 12 2.5 6.5A11 11 0 0 0 12 23z" fill="currentColor" fill-opacity=".55"/><path d="M12 12 12 23A11 11 0 0 0 21.5 6.5z" fill="currentColor" fill-opacity=".75"/><circle cx="12" cy="12" r="4.4" fill="currentColor"/></svg>' },
    { name: "Firefox", href: "https://www.mozilla.org/firefox/new/", icon: '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="11" fill="currentColor" fill-opacity=".3"/><circle cx="12.5" cy="12.5" r="6.5" fill="currentColor" fill-opacity=".75"/><path d="M5 9c1-3 4-5 7-5-1 1-1 2 0 3 3 0 6 2 6 6" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/></svg>' },
    { name: "Edge", href: "https://www.microsoft.com/edge/download", icon: '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="11" fill="currentColor" fill-opacity=".3"/><path d="M5 13c0-5 4-8 8-8 4 0 6 3 6 5 0 2-2 3-5 3H9c0 3 3 5 6 5 1.5 0 3-.4 4-1-1.5 2.5-4 4-7 4-4 0-7-3-7-8z" fill="currentColor"/></svg>' }
  ];

  function list(items, ordered) {
    var out = "";
    for (var i = 0; i < items.length; i++) if (items[i]) out += "<li>" + escapeHtml(items[i]) + "</li>";
    if (!out) return "";
    return ordered ? "<ol>" + out + "</ol>" : "<ul>" + out + "</ul>";
  }

  function browsersRow() {
    var out = "";
    for (var i = 0; i < BROWSERS.length; i++) {
      var b = BROWSERS[i];
      out += '<a class="psf-browser" href="' + b.href + '" target="_blank" rel="noopener noreferrer">' + b.icon + "<span>" + b.name + "</span></a>";
    }
    return '<p class="psf-label">' + escapeHtml(copy.otherBrowsers) + '</p><div class="psf-browsers">' + out + "</div>";
  }

  /** How to update this browser on this device, in the person's words. */
  function updateSteps(device) {
    if (device.inApp && device.os === "android") return copy.stepsInApp;
    if (device.os === "android") {
      if (device.browser === "webview") return copy.stepsInApp;
      return fill(copy.stepsAndroid, { browser: device.browserName || "Chrome" });
    }
    if (device.browser === "safari") return copy.stepsSafariMac;
    if (device.browser === "chrome") return copy.stepsChrome;
    if (device.browser === "edge") return copy.stepsEdge;
    if (device.browser === "firefox") return copy.stepsFirefox;
    return copy.stepsGeneric;
  }

  /** The message for a cause, as HTML. */
  function content(cause, device) {
    var min = minimumFor(device);
    var html = "";
    var retry = true;
    var values = {
      device: device.device || "iPhone",
      browser: device.browserName || "",
      version: device.os === "ios" ? device.osVersion : device.major,
      min: min,
      chromeMin: (config.min || {}).chrome,
      safariMin: (config.min || {}).safari,
      host: window.location.host,
      code: state.code
    };
    if (cause === "browser-old" && device.os === "ios" && values.version) {
      retry = false;
      html += "<h1>" + escapeHtml(fill(copy.oldIosTitle, values)) + "</h1>";
      html += "<p>" + escapeHtml(fill(copy.oldIosBody, values)) + "</p>";
      html += '<p class="psf-label">' + escapeHtml(copy.howToFix) + "</p>";
      html += "<p>" + escapeHtml(fill(copy.stepsIos, values)) + "</p>";
      html += '<p class="psf-note">' + escapeHtml(fill(copy.oldIosEngine, values)) + "</p>";
      html += '<p class="psf-note">' + escapeHtml(fill(copy.oldIosNoUpdate, values)) + "</p>";
    } else if (cause === "browser-old" && values.version && values.browser) {
      retry = false;
      html += "<h1>" + escapeHtml(fill(copy.oldTitle, values)) + "</h1>";
      html += "<p>" + escapeHtml(fill(copy.oldBody, values)) + "</p>";
      html += '<p class="psf-label">' + escapeHtml(copy.howToFix) + "</p>";
      html += "<p>" + escapeHtml(fill(updateSteps(device), values)) + "</p>";
      html += browsersRow();
    } else if (cause === "browser-old" || cause === "browser-unknown") {
      retry = false;
      html += "<h1>" + escapeHtml(copy.unknownTitle) + "</h1>";
      html += "<p>" + escapeHtml(fill(copy.unknownBody, values)) + "</p>";
      if (device.os === "ios") {
        html += '<p class="psf-label">' + escapeHtml(copy.howToFix) + "</p>";
        html += "<p>" + escapeHtml(fill(copy.stepsIos, values)) + "</p>";
        html += '<p class="psf-note">' + escapeHtml(fill(copy.oldIosEngine, values)) + "</p>";
      } else {
        html += '<p class="psf-label">' + escapeHtml(copy.howToFix) + "</p>";
        html += "<p>" + escapeHtml(fill(updateSteps(device), values)) + "</p>";
        html += browsersRow();
      }
    } else if (cause === "offline") {
      html += "<h1>" + escapeHtml(copy.offlineTitle) + "</h1>";
      html += "<p>" + escapeHtml(copy.offlineBody) + "</p>";
    } else if (cause === "network") {
      html += "<h1>" + escapeHtml(copy.networkTitle) + "</h1>";
      html += "<p>" + escapeHtml(copy.networkBody) + "</p>";
      html += list([copy.networkWeak, copy.networkPortal, fill(copy.networkBlocker, values), copy.networkVpn], false);
    } else if (cause === "server") {
      html += "<h1>" + escapeHtml(copy.serverTitle) + "</h1>";
      html += "<p>" + escapeHtml(copy.serverBody) + "</p>";
    } else if (cause === "slow") {
      html += "<h1>" + escapeHtml(copy.slowTitle) + "</h1>";
      html += "<p>" + escapeHtml(copy.slowBody) + "</p>";
    } else if (cause === "updated") {
      retry = false;
      html += "<h1>" + escapeHtml(copy.updatedTitle) + "</h1>";
      html += "<p>" + escapeHtml(copy.updatedBody) + "</p>";
    } else {
      html += "<h1>" + escapeHtml(copy.bugTitle) + "</h1>";
      html += "<p>" + escapeHtml(copy.bugBody) + "</p>";
    }

    var actions = "";
    if (retry) {
      actions += '<a class="psf-primary" data-psf-retry href="' + escapeHtml(window.location.href) + '">' + escapeHtml(copy.retry) + "</a>";
    }
    if (config.supportEmail && cause !== "updated" && cause !== "slow") {
      var subject = fill(copy.supportSubject, values);
      var mailBody = fill(copy.supportBody, values) + "\n\n" + state.code + " · " + cause + "\n" + window.location.href.split("?")[0] + "\n" + String(window.navigator.userAgent || "");
      actions += '<a class="psf-secondary" href="mailto:' + escapeHtml(config.supportEmail) + "?subject=" + encodeURIComponent(subject) + "&amp;body=" + encodeURIComponent(mailBody) + '">' + escapeHtml(copy.contactUs) + "</a>";
    }
    if (actions) html += '<div class="psf-actions">' + actions + "</div>";
    if (cause !== "updated" && cause !== "slow") {
      html += '<p class="psf-code">' + escapeHtml(copy.codeLabel) + " <b>" + escapeHtml(state.code) + "</b></p>";
    }
    return html;
  }

  function whenBody(run) {
    if (document.body) return run();
    document.addEventListener("DOMContentLoaded", run);
  }

  function show(cause, device) {
    if (state.booted && !device) return;
    state.shown = cause;
    whenBody(function () {
      if (state.booted && !device) return;
      var root = document.getElementById("palee-startup-failure");
      if (!root) {
        var style = document.createElement("style");
        style.id = "palee-startup-failure-style";
        style.appendChild(document.createTextNode(STYLE));
        document.head.appendChild(style);
        root = document.createElement("div");
        root.id = "palee-startup-failure";
        root.setAttribute("role", "alert");
        root.setAttribute("aria-live", "assertive");
        document.body.appendChild(root);
      }
      root.setAttribute("data-cause", cause);
      root.innerHTML = '<div class="psf-card"><p class="psf-brand">' + escapeHtml(copy.brand || "Palee") + "</p>" + content(cause, device || info) + "</div>";
      var retry = root.querySelector("[data-psf-retry]");
      if (retry) {
        retry.onclick = function (event) {
          if (event && event.preventDefault) event.preventDefault();
          window.location.reload();
        };
      }
    });
  }

  function hide() {
    var root = document.getElementById("palee-startup-failure");
    if (root && root.parentNode) root.parentNode.removeChild(root);
    state.shown = null;
  }

  // ------------------------------------------------------------------- decide

  function decide() {
    if (state.booted) return;
    var syntax = false;
    for (var i = 0; i < state.errors.length; i++) if (state.errors[i].kind === "syntax") syntax = true;
    var facts = {
      missing: missing,
      syntax: syntax,
      old: tooOld(info),
      errors: state.errors.length,
      loadFailed: state.loadFailures.length > 0,
      online: window.navigator && typeof window.navigator.onLine === "boolean" ? window.navigator.onLine : null,
      pending: pendingScripts(),
      reloadedRecently: reloadedRecently(),
      probe: undefined
    };
    if (facts.loadFailed && facts.online !== false && !facts.syntax && facts.missing.length === 0) {
      probe(state.loadFailures[0], function (status) {
        facts.probe = status;
        settle(classify(facts));
      });
      return;
    }
    settle(classify(facts));
  }

  function settle(cause) {
    if (state.booted) return;
    if (cause === "updated") {
      try { window.sessionStorage.setItem(RELOAD_KEY, String(new Date().getTime())); } catch (ignored) {}
      report(cause);
      show(cause);
      window.setTimeout(function () { window.location.reload(); }, 800);
      return;
    }
    show(cause);
    if (cause === "offline" && !state.waitingOnline) {
      // The copy promises the page opens by itself once the connection is back.
      state.waitingOnline = true;
      window.addEventListener("online", function () {
        if (!state.booted) window.location.reload();
      });
    }
    if (cause === "slow" || cause === "offline") {
      // Still loading, or waiting for the connection: look again later, and
      // stand aside by ourselves if the app starts after all.
      schedule(RECHECK_MS);
      if (cause === "slow" && state.errors.length === 0) return;
    }
    report(cause);
  }

  function schedule(ms) {
    if (state.timer) window.clearTimeout(state.timer);
    state.timer = window.setTimeout(decide, ms);
  }

  // ------------------------------------------------------------------- listen

  function onError(event) {
    if (state.booted) return;
    var target = event && event.target;
    if (target && target !== window && target.tagName) {
      var tag = String(target.tagName).toUpperCase();
      var src = tag === "SCRIPT" ? target.src : tag === "LINK" && /stylesheet/i.test(target.rel || "") ? target.href : null;
      if (src && sameOrigin(src)) {
        state.loadFailures.push(src);
        schedule(GRACE_MS);
      }
      return;
    }
    var file = event.filename || "";
    if (file && !sameOrigin(file)) return; // extensions, other sites' scripts
    var message = event.message || (event.error && event.error.message) || "";
    if (!file && /^Script error\.?$/.test(message)) return;
    if (isSyntax(message, event.error)) {
      state.errors.push({ kind: "syntax", message: message, source: file });
      schedule(GRACE_MS);
      return;
    }
    if (/ChunkLoadError|Loading (CSS )?chunk .* failed/i.test(message) || (event.error && event.error.name === "ChunkLoadError")) {
      state.loadFailures.push(chunkUrlFrom(message) || file || window.location.href);
      schedule(GRACE_MS);
      return;
    }
    state.errors.push({ kind: "runtime", message: message, source: file });
  }

  function onRejection(event) {
    if (state.booted) return;
    var reason = event && event.reason;
    var message = reason && (reason.message || String(reason)) || "";
    if ((reason && reason.name === "ChunkLoadError") || /Loading (CSS )?chunk .* failed|Failed to fetch dynamically imported module|Importing a module script failed/i.test(message)) {
      state.loadFailures.push(chunkUrlFrom(message) || window.location.href);
      schedule(GRACE_MS);
      return;
    }
    if (isSyntax(message, reason)) {
      state.errors.push({ kind: "syntax", message: message, source: null });
      schedule(GRACE_MS);
      return;
    }
    state.errors.push({ kind: "runtime", message: message, source: null });
  }

  function booted() {
    if (state.booted) return;
    state.booted = true;
    if (state.timer) window.clearTimeout(state.timer);
    window.removeEventListener("error", onError, true);
    window.removeEventListener("unhandledrejection", onRejection);
    if (state.shown && state.shown !== "updated") hide();
    try { window.sessionStorage.removeItem(RELOAD_KEY); } catch (ignored) {}
  }

  window.__paleeStartup = {
    booted: booted,
    code: state.code,
    /** Shows the message for a cause (previews, and the app's own last resort). */
    show: function (cause, device) { show(cause, device ? merge(info, device) : null); },
    classify: classify,
    detect: detect
  };

  function merge(base, extra) {
    var out = {};
    var key;
    for (key in base) if (Object.prototype.hasOwnProperty.call(base, key)) out[key] = base[key];
    for (key in extra) if (Object.prototype.hasOwnProperty.call(extra, key)) out[key] = extra[key];
    return out;
  }

  if (config.preview) return;

  if (missing.length > 0 || tooOld(info) === true) {
    // Nothing we ship can run here: say so at once, without waiting, and let
    // no later failure (there will be some) change the message.
    settle("browser-old");
    return;
  }

  window.addEventListener("error", onError, true);
  window.addEventListener("unhandledrejection", onRejection);
  schedule(BOOT_TIMEOUT_MS);
}
`;
