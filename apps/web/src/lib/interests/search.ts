/**
 * «Τι κάνεις» search (ADR-950): finds a discipline by any of its names in
 * the 12 app languages, without accents or tonos, by a few words people use
 * for it (zumba, spinning, jiu jitsu), with one wrong letter, and by its
 * group's name («χορός» finds every dance).
 *
 * The set is small and fixed per deploy (the box vocabulary plus the Palee
 * team's additions), so it is searched in the page; nothing grows per gym.
 */

export type SearchEntry = {
  key: string;
  /** The name in the viewer's language, shown and ranked first. */
  label: string;
  /** Every other name: other languages and the search words. */
  names: readonly string[];
  /** The group's names in every language. */
  groupNames: readonly string[];
};

type Indexed = { key: string; label: string; first: string; words: string[][]; group: string[] };

/** Folds text for comparison: no accents or tonos, lowercase, final sigma. */
export function foldText(value: string): string {
  return value
    .normalize("NFD")
    .replace(/\p{Mn}/gu, "")
    .toLowerCase()
    .replace(/ς/g, "σ")
    .replace(/\s+/g, " ")
    .trim();
}

const SPLIT = /[\s/(),&.·+-]+/u;

export function buildSearchIndex(entries: readonly SearchEntry[]): Indexed[] {
  return entries.map((entry) => {
    const names = [entry.label, ...entry.names].map(foldText).filter(Boolean);
    return {
      key: entry.key,
      label: entry.label,
      first: foldText(entry.label),
      words: names.map((name) => [name, ...name.split(SPLIT).filter(Boolean)]),
      group: entry.groupNames.flatMap((name) => foldText(name).split(SPLIT)).filter(Boolean),
    };
  });
}

/** Keys that match `query`, best first. */
export function searchDisciplines(index: readonly Indexed[], query: string, limit = 8): string[] {
  const q = foldText(query);
  if (!q) return [];
  const scored: Array<[number, number, string]> = [];
  index.forEach((entry, position) => {
    const score = scoreEntry(entry, q);
    if (score > 0) scored.push([score, position, entry.key]);
  });
  return scored
    .sort((a, b) => b[0] - a[0] || a[1] - b[1])
    .slice(0, limit)
    .map(([, , key]) => key);
}

function scoreEntry(entry: Indexed, q: string): number {
  if (entry.first.startsWith(q)) return 6;
  let best = 0;
  for (const [whole, ...words] of entry.words) {
    if (whole!.startsWith(q)) best = Math.max(best, 5);
    else if (words.some((word) => word.startsWith(q))) best = Math.max(best, 4);
    else if (q.length >= 3 && whole!.includes(q)) best = Math.max(best, 3);
    else if (q.length >= 4 && words.some((word) => oneEditAway(word.slice(0, q.length), q) || oneEditAway(word, q)))
      best = Math.max(best, 1);
  }
  if (best === 0 && q.length >= 3 && entry.group.some((word) => word.startsWith(q))) best = 2;
  return best;
}

/** At most one letter added, dropped or changed. */
export function oneEditAway(a: string, b: string): boolean {
  if (a === b) return true;
  if (Math.abs(a.length - b.length) > 1) return false;
  let i = 0;
  let j = 0;
  let edits = 0;
  while (i < a.length && j < b.length) {
    if (a[i] === b[j]) {
      i += 1;
      j += 1;
      continue;
    }
    edits += 1;
    if (edits > 1) return false;
    if (a.length > b.length) i += 1;
    else if (b.length > a.length) j += 1;
    else {
      i += 1;
      j += 1;
    }
  }
  return edits + (a.length - i) + (b.length - j) <= 1;
}
