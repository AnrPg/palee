import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

import { disciplineNamesSource } from "./discipline-names-source";

// `npm run interests:names` sets this to rewrite the file instead of checking it.
const WRITE = process.env.PALEE_WRITE_DISCIPLINE_NAMES === "1";

describe("discipline names in every locale (ADR-950)", () => {
  it("discipline-names.ts matches messages/*.json", () => {
    const file = join(__dirname, "discipline-names.ts");
    const contents = disciplineNamesSource(join(__dirname, "../../../messages"));
    if (WRITE) writeFileSync(file, contents);
    expect(existsSync(file), "discipline-names.ts is missing: run npm run interests:names").toBe(true);
    expect(readFileSync(file, "utf8"), "discipline-names.ts is out of date: run npm run interests:names").toBe(contents);
  });
});
