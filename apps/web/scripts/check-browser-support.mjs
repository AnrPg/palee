#!/usr/bin/env node
// Fails when a built browser script uses syntax the oldest supported browser
// cannot parse (package.json "browserslist": iOS 12 Safari, the oldest an
// iPhone XS Max can run). One such script on a page and the page never
// starts: the start-up splash stays for good (2026-12). Next.js does not
// compile node_modules down to the target by itself; a package caught here
// goes in next.config transpilePackages.
//
// Usage: node scripts/check-browser-support.mjs [.next/static/chunks]
import { readdirSync, readFileSync, statSync } from "node:fs";
import { createRequire } from "node:module";
import { join, relative } from "node:path";

const require = createRequire(import.meta.url);
const acorn = require("acorn");

/**
 * iOS 12 Safari parses ES2019 syntax (optional catch binding, object
 * rest/spread, async iteration), but not ES2020 (optional chaining, `??`,
 * BigInt literals) nor regex lookbehind (Safari 16.4).
 */
const TARGET = { name: "iOS 12 Safari", ecmaVersion: 2019 };

/**
 * Scripts loaded only by a feature that needs a newer browser anyway, loaded
 * on demand (a failure there leaves the rest of the app working). Matched by
 * content, since chunk names are hashes.
 */
const ALLOWED = [
  // The map needs WebGL2 (iOS 15) and ships modern syntax in its worker too.
  { name: "maplibre-gl", marker: /maplibre/i },
];

function lookbehind(ast) {
  const stack = [ast];
  while (stack.length) {
    const node = stack.pop();
    if (!node || typeof node.type !== "string") continue;
    if (node.type === "Literal" && node.regex && /\(\?<[=!]/.test(node.regex.pattern)) return true;
    for (const key in node) {
      const value = node[key];
      if (Array.isArray(value)) {
        for (const child of value) if (child && typeof child.type === "string") stack.push(child);
      } else if (value && typeof value.type === "string") stack.push(value);
    }
  }
  return false;
}

function scripts(dir) {
  return readdirSync(dir).flatMap((entry) => {
    const path = join(dir, entry);
    if (statSync(path).isDirectory()) return scripts(path);
    return entry.endsWith(".js") ? [path] : [];
  });
}

const dir = process.argv[2] ?? join(process.cwd(), ".next/static/chunks");
const problems = [];
let checked = 0;
for (const file of scripts(dir)) {
  const source = readFileSync(file, "utf8");
  if (ALLOWED.some((entry) => entry.marker.test(source))) continue;
  checked += 1;
  const name = relative(process.cwd(), file);
  try {
    const ast = acorn.parse(source, { ecmaVersion: TARGET.ecmaVersion, sourceType: "script" });
    if (lookbehind(ast)) problems.push(`${name}: regex lookbehind`);
  } catch (error) {
    const at = typeof error.pos === "number" ? source.slice(Math.max(0, error.pos - 100), error.pos + 40) : "";
    problems.push(`${name}: ${error.message} near ${JSON.stringify(at)}`);
  }
}

if (problems.length > 0) {
  console.error(
    `These browser scripts would not parse on ${TARGET.name}, so pages using them would never start:\n  ${problems.join("\n  ")}\n` +
      "Add the package that ships this syntax to transpilePackages in next.config.ts.",
  );
  process.exit(1);
}
console.log(`Browser support: ${checked} scripts parse on ${TARGET.name}.`);
