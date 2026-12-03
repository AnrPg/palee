/**
 * ADR-1000: the weekly-theme form edits only Greek and English, but a theme
 * is stored in every app locale it has. These helpers decide what the other
 * locales of a field become when the team saves.
 *
 * A field remembers its *source*: the template it was picked from, or the
 * saved week being edited (null when written from scratch). On save:
 *
 *   * Greek and English are always what the team typed.
 *   * The source's other locales are kept while the field still says what
 *     the source says, i.e. while the Greek or the English is unchanged (a
 *     typo fix in one language keeps them). Once both are rewritten they are
 *     no longer translations of it, so they are dropped and those languages
 *     read the English (WeeklyTheme.text/2).
 *   * An athlete story template has one `{feat}`. When the typed English (or
 *     else Greek) is the template with `{feat}` filled in, the same feat is
 *     written into every other locale; otherwise they are dropped.
 */

export type Texts = Record<string, string>;

export const FEAT = "{feat}";

const EDITED = new Set(["el", "en"]);

/** The non-empty, trimmed Greek and English of a field. */
export function typedTexts(el: string, en: string): Texts {
  return Object.fromEntries(Object.entries({ el: el.trim(), en: en.trim() }).filter(([, value]) => value !== ""));
}

/** True while a text still carries the `{feat}` the team has to fill in. */
export function hasFeat(text: string): boolean {
  return text.includes(FEAT);
}

function escape(text: string): string {
  return text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

/** What fills `{feat}` when `text` is `template` with it filled in, else null. */
export function featFrom(template: string | undefined, text: string): string | null {
  if (!template || !hasFeat(template)) return null;
  const [before, ...rest] = template.trim().split(FEAT);
  const pattern = new RegExp(`^${escape(before!)}(.+?)${escape(rest.join(FEAT))}$`, "su");
  const feat = text.trim().match(pattern)?.[1]?.trim();
  return feat && !hasFeat(feat) ? feat : null;
}

function otherLocales(source: Texts): Texts {
  return Object.fromEntries(Object.entries(source).filter(([locale]) => !EDITED.has(locale)));
}

/** A field's texts to save: what was typed, plus the source's other locales where they still apply. */
export function mergeTexts(el: string, en: string, source: Texts | null): Texts {
  const typed = typedTexts(el, en);
  if (!source || Object.keys(typed).length === 0) return typed;

  const others = otherLocales(source);
  if (Object.values(source).some(hasFeat)) {
    const feat = featFrom(source.en, en) ?? featFrom(source.el, el);
    if (feat === null) return typed;
    const filled = Object.entries(others).map(([locale, text]) => [locale, text.split(FEAT).join(feat)]);
    return { ...Object.fromEntries(filled), ...typed };
  }

  const same = (text: string, original: string | undefined) => text.trim() !== "" && text.trim() === (original ?? "").trim();
  return same(el, source.el) || same(en, source.en) ? { ...others, ...typed } : typed;
}
