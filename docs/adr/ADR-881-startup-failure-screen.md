# ADR-881: When the web app cannot start, say why and what to do
Date: 2026-12-01
Status: Accepted

## Context
On an iPhone XS Max the site stayed on the start-up splash for good (Next.js 16
targets Safari 16.4; its scripts did not parse on iOS 12). 47ffb121c fixed the
cause, but the failure mode remained: whenever the page's scripts cannot run
(an old browser, a failed download, a release that replaced the scripts, a bug
of ours), the person sees a splash that never ends and no reason. The 12 s CSS
fallback (auth-guard `SplashFallback`) only offers «Δοκίμασε ξανά», which helps
nobody whose browser is too old.

ANR (2026-12-01): show an intuitive message instead of a stuck page, with
upgrade instructions where an upgrade is possible; the message must name the
real cause, never a blanket «unsupported browser»; no «Δοκίμασε ξανά» when it
cannot help; suggest other browsers (three clickable icons) where that helps.
Mockups: `/mnt/project-files/milos/startup-failure/startup-failure-mockups-2026-12-01.html`.

## Decision
1. **A start-up guard, first in `<head>`** (`apps/web/src/lib/startup-guard`).
   Plain ES5 kept in a string (never compiled; a test parses it as ES5), so it
   runs on any browser that reaches the site. Until HydrationMarker calls
   `window.__paleeStartup.booted()` it listens (capture phase) for scripts and
   stylesheets of our origin that fail to download, for errors thrown from our
   scripts, and for unhandled rejections (ChunkLoadError). Errors from other
   origins (extensions) are ignored.
2. **It finds the cause** (`classify`):
   - `browser-old`: a built-in the app cannot do without is missing (Promise,
     fetch, Symbol, Map, WeakMap, Proxy, Intl, Object.assign), or the browser
     is below `MINIMUM_BROWSERS` (package.json browserslist: iOS/Safari 12,
     Chrome/Edge/Firefox 111, Samsung Internet 22). Shown at once.
   - a script that does not parse: `browser-old` if the browser is below the
     minimum, `browser-unknown` if we cannot tell the browser, else `bug` (a
     supported browser that cannot parse our code is our fault: check:browsers
     should have caught it).
   - a failed download: `offline` (navigator.onLine false); otherwise the file
     is asked for again (HEAD): 404 → `updated` (a release replaced the page's
     scripts: reload once, then `bug`), 5xx → `server`, else `network`.
   - no start after 10 s: `offline`, `slow` (our scripts still downloading),
     else `bug`.
3. **Each cause has its own message** in the person's language (12 locales,
   `messages/*.json` › `StartupFailure`, rendered into the page by the server,
   so it needs none of the scripts that failed): what is wrong, with the
   version found and the version needed; how to fix it on this device (iOS
   Software Update; the browser's own About page on desktop; Play Store on
   Android; «open in browser» inside another app; macOS update for Safari).
   On iPhone and iPad it says that other browsers use Safari's engine and do
   not help, and what to do when iOS cannot be updated any more. Elsewhere it
   links Chrome, Firefox and Edge download pages. «Δοκίμασε ξανά» only where
   trying again can help (connection, servers, slow, bug). Our faults show a
   6-character code and «Γράψε μας» (mailto with code, page and browser).
   Offline reloads by itself when the connection returns; slow stands aside by
   itself when the app starts.
4. **JavaScript off**: a `<noscript>` message with where to turn it on.
5. **Every failure is reported once** to `POST /api/startup-reports` (public,
   10/min per client; `sendBeacon`, XHR fallback). The API types and bounds
   every field (`Palee.Application.StartupReports.Report`; path without query,
   no account, no address stored) and records through the
   `Palee.Application.Ports.StartupReports` port; the adapter
   (`Infrastructure.Observability.StartupReportLog`) writes a log line and the
   metric `palee_web_startup_failures_total{cause,browser,os}`.

## Rationale
The guard must work exactly where everything else failed, so it depends on
nothing: no framework, no compiled code, no network for its copy. Telling the
causes apart is what makes the message useful: an old iPhone needs an iOS
update and nothing else; a gym Wi-Fi needs its sign-in page; a release needs a
reload; a fault of ours needs a report, not a lecture about browsers.

## Alternatives Considered
- A React error boundary: never runs when the scripts do not run.
- One generic «unsupported browser» page: wrong for most causes (ANR rejected).
- A static `/unsupported` page with a redirect: loses the page the person
  wanted and still needs the same detection.
- Storing reports in a table: per-person data with no use beyond the metric
  and the log; a table can come later behind the same port.

## Consequences
- `MINIMUM_BROWSERS` must follow package.json browserslist.
- HydrationMarker stays in the root layout; it is the "started" signal.
- New causes need copy in all 12 locales (a test checks every key).
