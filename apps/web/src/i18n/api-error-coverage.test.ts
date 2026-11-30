// @vitest-environment node
import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";

import { API_ERROR_CODE_PREFIX, API_ERROR_CODES } from "@/i18n/api-error-codes";
import { API_ERROR_BRANCH_CODES, hasHandWrittenApiErrorKey } from "@/i18n/presentation";

/**
 * Guard: every error code the API can answer with has a message of its own,
 * so nobody reads a status-wide sentence such as «Έλεγξε τις τιμές που
 * επισημαίνονται» when the API knows exactly what went wrong.
 *
 * The codes come from the API's FallbackController maps (`code: {:status,
 * "English text"}`). A code is covered by a hand-written key
 * (API_ERROR_KEYS), a branch of localizeError, or `apiErrorCode_<code>`
 * (API_ERROR_CODES). A new code with none fails here: add it to
 * api-error-codes.ts and write its message in messages/en.json and el.json.
 */

const repoRoot = path.resolve(__dirname, "../../../..");
const fallback = fs.readFileSync(
  path.join(repoRoot, "apps/api/lib/palee_web/controllers/fallback_controller.ex"),
  "utf8",
);
const apiCodes = [...new Set([...fallback.matchAll(/^ {4}([a-z_0-9]+):\s*\n?\s*\{\s*:[a-z_]+,/gm)].map((m) => m[1]))];

function ui(locale: string): Record<string, string> {
  const file = path.resolve(__dirname, `../../messages/${locale}.json`);
  return (JSON.parse(fs.readFileSync(file, "utf8")) as { Ui: Record<string, string> }).Ui;
}

const en = ui("en");
const el = ui("el");

describe("API error messages", () => {
  it("reads the API's error codes", () => {
    expect(apiCodes.length).toBeGreaterThan(700);
  });

  it("gives every API error code a message of its own", () => {
    const uncovered = apiCodes.filter(
      (code) => !hasHandWrittenApiErrorKey(code) && !API_ERROR_CODES.has(code) && !API_ERROR_BRANCH_CODES.has(code),
    );
    expect(uncovered).toEqual([]);
  });

  it("writes each message in English and Greek", () => {
    const missing = [...API_ERROR_CODES].filter(
      (code) => !en[`${API_ERROR_CODE_PREFIX}${code}`] || !el[`${API_ERROR_CODE_PREFIX}${code}`],
    );
    expect(missing).toEqual([]);

    const untranslated = [...API_ERROR_CODES].filter(
      (code) => el[`${API_ERROR_CODE_PREFIX}${code}`] === en[`${API_ERROR_CODE_PREFIX}${code}`],
    );
    expect(untranslated).toEqual([]);
  });

  it("keeps no message for a code that is gone", () => {
    const stale = Object.keys(en)
      .filter((key) => key.startsWith(API_ERROR_CODE_PREFIX))
      .map((key) => key.slice(API_ERROR_CODE_PREFIX.length))
      .filter((code) => !API_ERROR_CODES.has(code));
    expect(stale).toEqual([]);

    const gone = [...API_ERROR_CODES].filter((code) => !apiCodes.includes(code));
    expect(gone).toEqual([]);
  });

  it("never falls back to the status-wide sentence for a known code", () => {
    const generic = [en.apiErrorValidationFailed, en.apiErrorConflict];
    const echoing = [...API_ERROR_CODES].filter((code) => generic.includes(en[`${API_ERROR_CODE_PREFIX}${code}`]));
    expect(echoing).toEqual([]);
  });
});
