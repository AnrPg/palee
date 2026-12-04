"use client";

import { useEffect, useId, useRef, useState, type CSSProperties, type KeyboardEvent } from "react";
import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import {
  fetchMentionSuggestions,
  mentionSuggestKey,
  type MentionSourceKind,
  type MentionSuggestionPerson,
} from "@/api/mentions";
import type { PeopleSearchPerson } from "@/api/social";
import { useSession } from "@/components/session-provider";
import { PersonAvatar } from "@/components/social/PersonAvatar";
import { relationKey } from "@/components/social/social-model";
import { Popover } from "@/components/ui/Popover";
import {
  activeMention,
  insertMention,
  mentionPlainText,
  serializeMentions,
  type MentionInfo,
  type MentionPick,
} from "@/lib/mentions";

/**
 * ADR-1040: a text being written with @mentions. The field shows `@Name`;
 * `toSend()` gives the text with the picked names as tokens.
 */
export function useMentionDraft(initial = "", mentions: readonly MentionInfo[] = []) {
  // An existing text opens with today's names; its tokens are remembered as picks.
  const [text, setText] = useState(() => mentionPlainText(initial, mentions));
  const [picks, setPicks] = useState<MentionPick[]>(() =>
    mentions
      .filter((mention) => mention.kind !== "special" && mention.name && !mention.removed)
      .map((mention) => ({ label: mention.name!, token: mention.token })),
  );
  return {
    text,
    setText,
    picks,
    addPick: (pick: MentionPick) => setPicks((current) => [...current, pick]),
    /** The trimmed text with tokens, as the API takes it. */
    toSend: () => serializeMentions(text.trim(), picks),
    reset: () => {
      setText("");
      setPicks([]);
    },
  };
}

export type MentionDraft = ReturnType<typeof useMentionDraft>;

type Option =
  | { key: string; type: "person"; label: string; token: string; person: MentionSuggestionPerson }
  | { key: string; type: "special"; label: string; token: string; special: string };

const DEBOUNCE_MS = 200;

/**
 * A textarea (or one-line field) where typing `@` opens the people to tag
 * right under the field: photo, name, @handle and why they show. ↓/↑ move,
 * Enter or Tab pick, Esc closes; a tap picks on a phone. Only people who
 * admit a tag from you are offered (blocks and «Ποιος μπορεί να με κάνει
 * tag» are kept by the API).
 */
export function MentionField({
  draft,
  kind,
  id,
  label,
  placeholder,
  multiline = true,
  rows = 4,
  maxLength,
  className,
  style,
}: {
  /** A `useMentionDraft()`, or a form's own text with how it remembers picks. */
  draft: Pick<MentionDraft, "text" | "addPick"> & { setText: (text: string) => void };
  kind: MentionSourceKind;
  id: string;
  label: string;
  placeholder?: string;
  multiline?: boolean;
  rows?: number;
  maxLength?: number;
  className?: string;
  style?: CSSProperties;
}) {
  const t = useTranslations("Mentions");
  const tSocial = useTranslations("Social");
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const listId = useId();
  const fieldRef = useRef<HTMLTextAreaElement & HTMLInputElement>(null);
  const [mention, setMention] = useState<{ start: number; query: string } | null>(null);
  const [query, setQuery] = useState<string | null>(null);
  const [active, setActive] = useState(0);
  const [dismissed, setDismissed] = useState(false);

  useEffect(() => {
    const next = mention?.query ?? null;
    const timer = window.setTimeout(() => setQuery(next), next === "" ? 0 : DEBOUNCE_MS);
    return () => window.clearTimeout(timer);
  }, [mention?.query]);

  const suggestions = useQuery({
    queryKey: mentionSuggestKey(kind, query ?? ""),
    enabled: Boolean(token) && query !== null,
    queryFn: () => fetchMentionSuggestions(token!, kind, query ?? ""),
    placeholderData: keepPreviousData,
    staleTime: 30_000,
  });

  const options: Option[] = mention
    ? [
        ...(suggestions.data?.people ?? []).map(
          (person): Option => ({
            key: `u:${person.id}`,
            type: "person",
            label: person.nickname || person.handle || "?",
            token: person.token,
            person,
          }),
        ),
        ...(suggestions.data?.specials ?? []).map(
          (special): Option => ({
            key: `s:${special.special}`,
            type: "special",
            label: special.special,
            token: special.token,
            special: special.special,
          }),
        ),
      ]
    : [];
  const open = Boolean(mention) && !dismissed && options.length > 0;
  const activeIndex = Math.min(active, options.length - 1);

  function track(element: HTMLTextAreaElement | HTMLInputElement) {
    const next = activeMention(element.value, element.selectionStart ?? element.value.length);
    setMention((current) => {
      if (!next || !current || next.start !== current.start) {
        setActive(0);
        setDismissed(false);
      }
      return next;
    });
  }

  function pick(option: Option) {
    const field = fieldRef.current;
    if (!field || !mention) return;
    const caret = field.selectionStart ?? draft.text.length;
    const next = insertMention(draft.text, mention.start, caret, option.label);
    draft.setText(next.text);
    draft.addPick({ label: option.label, token: option.token });
    setMention(null);
    requestAnimationFrame(() => {
      field.focus();
      field.setSelectionRange(next.caret, next.caret);
    });
  }

  function onKeyDown(event: KeyboardEvent<HTMLTextAreaElement | HTMLInputElement>) {
    if (!open || event.altKey || event.ctrlKey || event.metaKey) return;
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      const step = event.key === "ArrowDown" ? 1 : -1;
      setActive((activeIndex + step + options.length) % options.length);
    } else if ((event.key === "Enter" || event.key === "Tab") && !event.shiftKey) {
      event.preventDefault();
      pick(options[activeIndex]);
    } else if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      setDismissed(true);
    }
  }

  const shared = {
    id,
    ref: fieldRef,
    value: draft.text,
    maxLength,
    placeholder,
    className,
    style,
    role: "combobox" as const,
    "aria-label": label,
    "aria-autocomplete": "list" as const,
    "aria-expanded": open,
    "aria-controls": open ? listId : undefined,
    "aria-activedescendant": open ? `${listId}-${options[activeIndex].key}` : undefined,
    onChange: (event: React.ChangeEvent<HTMLTextAreaElement | HTMLInputElement>) => {
      draft.setText(event.target.value);
      track(event.target);
    },
    onSelect: (event: React.SyntheticEvent<HTMLTextAreaElement | HTMLInputElement>) => track(event.currentTarget),
    onKeyDown,
    onBlur: () => setMention(null),
  };

  return (
    <>
      {multiline ? <textarea rows={rows} {...shared} /> : <input type="text" autoComplete="off" {...shared} />}
      <Popover
        anchorRef={fieldRef}
        open={open}
        onClose={() => setDismissed(true)}
        minWidth={260}
        role="listbox"
        id={listId}
        ariaLabel={t("listLabel")}
        restoreFocus={false}
        className="rounded-2xl py-1 shadow-lg"
        style={{ background: "var(--panel)", border: "1px solid var(--border)", maxHeight: 320 }}
      >
        {options.map((option, index) => (
          <div
            key={option.key}
            id={`${listId}-${option.key}`}
            role="option"
            aria-selected={index === activeIndex}
            data-testid="mention-option"
            // Keep focus in the field: a press must not blur it before the pick.
            onMouseDown={(event) => event.preventDefault()}
            onMouseEnter={() => setActive(index)}
            onClick={() => pick(option)}
            className="flex min-h-11 cursor-pointer items-center gap-3 px-3 py-2 text-sm"
            style={{
              background: index === activeIndex ? "color-mix(in srgb, var(--primary) 14%, transparent)" : "transparent",
              color: "var(--text)",
            }}
          >
            {option.type === "person" ? (
              <>
                <PersonAvatar name={option.label} url={option.person.avatar_url} size={32} />
                <span className="min-w-0">
                  <span className="block truncate font-semibold">{option.label}</span>
                  <span className="block truncate text-xs" style={{ color: "var(--dim)" }}>
                    {[option.person.handle ? `@${option.person.handle}` : null, relationText(option.person, tSocial)]
                      .filter(Boolean)
                      .join(" · ")}
                  </span>
                </span>
              </>
            ) : (
              <span className="min-w-0">
                <span className="block font-semibold">@{option.special}</span>
                <span className="block text-xs" style={{ color: "var(--dim)" }}>{t(`special_${option.special}`)}</span>
              </span>
            )}
          </div>
        ))}
      </Popover>
    </>
  );
}

function relationText(person: MentionSuggestionPerson, t: (key: string) => string): string | null {
  const key = relationKey({
    relation: (person.relation ?? null) as PeopleSearchPerson["relation"],
    buddy: Boolean(person.buddy),
    my_status: ((person as { my_status?: PeopleSearchPerson["my_status"] }).my_status ?? "none") as PeopleSearchPerson["my_status"],
  });
  if (!key) return null;
  return t(key);
}
