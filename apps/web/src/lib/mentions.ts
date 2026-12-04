/**
 * ADR-1040: @mentions in texts.
 *
 * The server keeps ids, never names: `@[u:<id>]` a person, `@[o:<id>]` a box
 * or coach, `@[all]` `@[coaches]` `@[staff]` group tags, `@[class:<id>]` one
 * class. Each text comes with `mentions`, what every token stands for today.
 *
 * While writing, the field shows `@Name`; the picks made from the list under
 * the caret remember which token each `@Name` stands for, and `serialize`
 * turns them back into tokens when the text is sent.
 */

export type MentionInfo = {
  token: string;
  kind: "user" | "organization" | "special";
  id?: string | null;
  name?: string | null;
  handle?: string | null;
  avatar_url?: string | null;
  href?: string | null;
  /** `@class`: its start on the box's clock (HH:MM). */
  local_time?: string | null;
  removed: boolean;
};

export type MentionPick = { label: string; token: string };

export type MentionSegment =
  | { type: "text"; text: string }
  | { type: "mention"; text: string; mention: MentionInfo | null };

const TOKEN = /@\[(?:u|o|class):[0-9a-fA-F-]{36}\]|@\[(?:all|coaches|staff)\]/g;
const SPECIAL = /^@\[(all|coaches|staff)\]$/;

/** What a token reads as: today's name, a group tag in English, or a neutral fallback. */
export function mentionLabel(token: string, mention: MentionInfo | null | undefined, fallback: string): string {
  const special = SPECIAL.exec(token);
  if (special) return `@${special[1]}`;
  if (mention?.kind === "special" && mention.name === "class" && mention.local_time) return `@class ${mention.local_time}`;
  if (mention?.kind === "special" && mention.name) return `@${mention.name}`;
  if (mention?.name) return `@${mention.name}`;
  return fallback;
}

/** A body split into plain text and tokens, each token with what it stands for. */
export function mentionSegments(body: string, mentions: readonly MentionInfo[] = []): MentionSegment[] {
  const byToken = new Map(mentions.map((mention) => [mention.token.toLowerCase(), mention]));
  const segments: MentionSegment[] = [];
  let last = 0;
  for (const match of body.matchAll(TOKEN)) {
    const index = match.index ?? 0;
    if (index > last) segments.push({ type: "text", text: body.slice(last, index) });
    segments.push({ type: "mention", text: match[0], mention: byToken.get(match[0].toLowerCase()) ?? null });
    last = index + match[0].length;
  }
  if (last < body.length) segments.push({ type: "text", text: body.slice(last) });
  return segments;
}

/** Plain readable text (`@Name`), e.g. for a photo caption or a preview. */
export function mentionPlainText(body: string, mentions: readonly MentionInfo[] = [], fallback = "@…"): string {
  return mentionSegments(body, mentions)
    .map((segment) => (segment.type === "text" ? segment.text : mentionLabel(segment.text, segment.mention, fallback)))
    .join("");
}

/**
 * The word being typed after an `@` right before the caret, if any: the
 * `@` starts the text or follows a space, and the word has no space yet.
 */
export function activeMention(text: string, caret: number): { start: number; query: string } | null {
  const before = text.slice(0, caret);
  const at = before.lastIndexOf("@");
  if (at < 0) return null;
  if (at > 0 && !/\s/.test(before[at - 1])) return null;
  const query = before.slice(at + 1);
  if (query.length > 40 || /[\s@[\]]/.test(query)) return null;
  return { start: at, query };
}

/** The text with the typed `@query` replaced by `@Label `, and where the caret goes. */
export function insertMention(text: string, start: number, caret: number, label: string) {
  const inserted = `@${label} `;
  return { text: text.slice(0, start) + inserted + text.slice(caret), caret: start + inserted.length };
}

function escapeRegExp(value: string) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

/**
 * The text to send: every `@Label` that was picked from the list becomes its
 * token. A name typed by hand without picking stays plain text. Longer labels
 * go first so «@Άννα Μ» is not taken for «@Άννα».
 */
export function serializeMentions(text: string, picks: readonly MentionPick[]): string {
  const unique = [...new Map(picks.map((pick) => [pick.label, pick])).values()].sort(
    (a, b) => b.label.length - a.label.length,
  );
  let result = text;
  for (const pick of unique) {
    const pattern = new RegExp(`(^|[^\\p{L}\\p{N}_])@${escapeRegExp(pick.label)}(?![\\p{L}\\p{N}_])`, "gu");
    result = result.replace(pattern, (_match, lead: string) => `${lead}${pick.token}`);
  }
  return result;
}

/** Whether the viewer is tagged (by name) in these mentions and has not removed it. */
export function taggedMe(mentions: readonly MentionInfo[] | undefined, viewerId: string | null | undefined): boolean {
  if (!viewerId || !mentions) return false;
  return mentions.some((mention) => mention.kind === "user" && mention.id === viewerId && !mention.removed);
}
