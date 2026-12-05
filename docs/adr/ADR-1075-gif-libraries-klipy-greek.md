# ADR-1075: GIF search from several libraries: GIPHY, KLIPY and «Ελληνικά»
Date: 2026-12-05
Status: Accepted

## Context
ADR-1070 added GIF search through GIPHY alone. ANR (2026-12-05) asked for a
second source and a third one with Greek GIFs. Tenor was the obvious second
source, but Google stopped issuing Tenor API keys on 2026-01-13 and shut the
API down on 2026-06-30. No Greek GIF library has a public API, and GIPHY's
`lang` does not include Greek. KLIPY (built as Tenor's replacement) is free,
asks for results per country (`locale`, ISO 3166-1 alpha-2) and has a
content filter. ANR chose «KLIPY + KLIPY Ελληνικά» and a PG-13 rating for
every library.

KLIPY's integration rules: requests and media straight from the end user's
client (no proxy, cache or copy), URLs used as sent, results kept in their
order and in their own tab (never mixed with another provider's), and the
search field's placeholder «Search KLIPY».

## Decision
1. **Libraries, not one provider.** `GifLibrary.libraries/0` lists what the
   server offers, in tab order: `giphy` (with `GIPHY_API_KEY`), `klipy` and
   `klipy_gr` (same provider, `locale: "gr"`, both with `KLIPY_API_KEY`).
   Each entry: `id`, `provider`, public `api_key`, `rating`, `locale`.
   `GET /api/me/media/capabilities` returns them as `gif_libraries`;
   `gif_search` (GIPHY only) stays for older clients, deprecated.
2. **One rating, mapped per provider.** The server sends the MPA-style
   rating `pg-13`; the web adapter turns it into GIPHY's `rating=pg-13` and
   KLIPY's `content_filter=low` (`g→high`, `pg→medium`, `pg-13→low`,
   `r→off`).
3. **References by provider.** `PostMediaRef` knows `giphy:<id>` and
   `klipy:<slug>` (`[A-Za-z0-9][A-Za-z0-9_-]{0,127}`); a reference to a
   provider this server has no key for is refused with
   `gif_search_unavailable`. KLIPY's search answers slugs with a `--suffix`
   and its by-slug endpoint answers the bare slug, so the KLIPY adapter
   matches both.
4. **Web: one adapter per provider.** `lib/gif-library.ts` holds the shared
   types (`GifLibraryConfig`, `LibraryGif`, `GifProviderAdapter`) and
   `normalizeGifLibraries`; `lib/giphy.ts` and `lib/klipy.ts` are the
   adapters (requests, parsing, host checks, attribution, required
   placeholder); `lib/gif-providers.ts` registers them and gives the CSP
   their origins (`api.klipy.com`, `*.klipy.com`). The search sheet shows a
   tab per library (arrow keys move between tabs, the last tab is
   remembered), «Powered by GIPHY/KLIPY», and KLIPY's placeholder. Posts
   resolve library GIFs per provider in batches (`LibraryGifMedia`).
5. **Deploy.** `KLIPY_API_KEY` comes from the optional SOPS secret
   `palee-klipy` (gitops), like `palee-giphy`. Without a key, its tabs are
   hidden and its references refused.

## Consequences
- A new provider is one `PostMediaRef` entry, one `api_key/1` clause and one
  web adapter; a new country tab is one `libraries/0` line and its label.
- Test keys are limited to 100 calls an hour (GIPHY and KLIPY); both need a
  production key before launch.
- Posts made with a library whose key is later removed show «This GIF isn't
  available».
