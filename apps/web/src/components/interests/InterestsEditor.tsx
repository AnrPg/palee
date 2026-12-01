"use client";

import { useId, useMemo, useRef, useState, type KeyboardEvent, type ReactNode } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useLocale, useTranslations } from "next-intl";

import {
  INTEREST_LEVELS,
  fetchInterestsCatalogue,
  fetchMyInterests,
  saveMyInterests,
  type AccountInterests,
  type InterestLevel,
  type InterestsCatalogue,
} from "@/api/interests";
import { ChoiceChips } from "@/components/filters/FilterPage";
import { useSession } from "@/components/session-provider";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { DISCIPLINE_NAMES, GROUP_NAMES } from "@/lib/interests/discipline-names";
import { SEARCH_WORDS } from "@/lib/interests/search-words";
import { buildSearchIndex, foldText, searchDisciplines } from "@/lib/interests/search";

export const MY_INTERESTS_KEY = ["my-interests"] as const;
const CATALOGUE_KEY = ["interests-catalogue"] as const;

/** «Τι κάνεις» (ADR-183), read once per person and shared by every reader. */
export function useMyInterests() {
  const { tokens, currentUser } = useSession();
  const token = tokens?.access_token ?? null;
  return useQuery({
    queryKey: [...MY_INTERESTS_KEY, currentUser?.id ?? null],
    enabled: Boolean(token && currentUser),
    queryFn: () => fetchMyInterests(token!),
    staleTime: 5 * 60_000,
  });
}

/** The keys of the disciplines the person picked, in their order. */
export function useMyDisciplineKeys(): string[] {
  const disciplines = useMyInterests().data?.disciplines;
  return useMemo(() => (disciplines ?? []).map((entry) => entry.key), [disciplines]);
}

type Pick = { kind: "discipline"; key: string; level: InterestLevel | null } | { kind: "other"; name: string; group: string | null; level: InterestLevel | null };

const pickId = (pick: Pick) => (pick.kind === "discipline" ? `d:${pick.key}` : `o:${foldText(pick.name)}`);

function picksOf(interests: AccountInterests | undefined): Pick[] {
  if (!interests) return [];
  return [
    ...interests.disciplines.map((entry): Pick => ({ kind: "discipline", key: entry.key, level: entry.level ?? null })),
    ...interests.others.map((entry): Pick => ({ kind: "other", name: entry.name, group: entry.group ?? null, level: entry.level ?? null })),
  ];
}

function payloadOf(picks: Pick[]): AccountInterests {
  return {
    disciplines: picks.flatMap((pick) => (pick.kind === "discipline" ? [{ key: pick.key, level: pick.level }] : [])),
    others: picks.flatMap((pick) => (pick.kind === "other" ? [{ name: pick.name, group: pick.group, level: pick.level }] : [])),
  };
}

/**
 * «Τι κάνεις» (ADR-950): type to find a discipline in any app language, or
 * pick from the most popular and «Όλα τα αθλήματα». Each pick has its own
 * level. A name the list lacks is added as «Άλλο», with a group if the person
 * wants; the Palee team sees it. No limit on picks. The caller renders the
 * actions; `save` stores the picks, or just continues when nothing changed.
 */
export function InterestsEditor({
  onSaved,
  renderActions,
}: {
  onSaved?: (interests: AccountInterests) => void;
  renderActions: (actions: { save: () => void; busy: boolean; dirty: boolean }) => ReactNode;
}) {
  const t = useTranslations("FirstRun");
  const tags = useTranslations("BoxTags");
  const partners = useTranslations("Partners");
  const locale = useLocale().replace("-", "_");
  const { tokens, currentUser } = useSession();
  const token = tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  const catalogue = useQuery({
    queryKey: [...CATALOGUE_KEY, token ? "signed-in" : null],
    enabled: Boolean(token),
    queryFn: () => fetchInterestsCatalogue(token!),
    staleTime: 10 * 60_000,
  });
  const saved = useMyInterests();
  const [draft, setDraft] = useState<Pick[] | null>(null);
  const picks = draft ?? picksOf(saved.data);
  const dirty = draft !== null;

  const groups = useMemo(() => catalogue.data?.groups ?? [], [catalogue.data]);
  const label = useLabeller(catalogue.data, locale, tags);
  const groupOf = useMemo(() => new Map(groups.flatMap((group) => group.items.map((key) => [key, group.key] as const))), [groups]);
  const index = useMemo(
    () =>
      buildSearchIndex(
        groups.flatMap((group) =>
          group.items.map((key) => ({
            key,
            label: label(key),
            names: [
              ...(DISCIPLINE_NAMES[key] ?? []),
              ...Object.values(catalogue.data?.additions.find((addition) => addition.key === key)?.labels ?? {}),
              ...(SEARCH_WORDS[key] ?? []),
            ],
            groupNames: GROUP_NAMES[group.key] ?? [],
          })),
        ),
      ),
    [groups, catalogue.data, label],
  );

  const save = useMutation({
    mutationFn: () => saveMyInterests(token!, payloadOf(picks)),
    onSuccess: (interests) => {
      queryClient.setQueryData([...MY_INTERESTS_KEY, currentUser?.id ?? null], interests);
      setDraft(null);
      onSaved?.(interests);
    },
  });

  function submit() {
    if (!token) return;
    if (!dirty) {
      onSaved?.(saved.data ?? { disciplines: [], others: [] });
      return;
    }
    save.mutate();
  }

  const change = (next: Pick[]) => setDraft(next);
  const has = (key: string) => picks.some((pick) => pick.kind === "discipline" && pick.key === key);
  const toggle = (key: string) =>
    change(has(key) ? picks.filter((pick) => !(pick.kind === "discipline" && pick.key === key)) : [...picks, { kind: "discipline", key, level: null }]);
  const addOther = (name: string, group: string | null) => {
    const folded = foldText(name);
    if (picks.some((pick) => pick.kind === "other" && foldText(pick.name) === folded)) return;
    change([...picks, { kind: "other", name: name.trim().replace(/\s+/g, " "), group, level: null }]);
  };

  const [showAll, setShowAll] = useState(false);
  const popular = catalogue.data?.popular ?? [];
  const allCount = groups.reduce((sum, group) => sum + group.items.length, 0);
  // Without anyone to rank by yet, the whole list shows.
  const listOpen = showAll || popular.length === 0;

  return (
    <div className="flex flex-col gap-4">
      <DisciplineSearch
        index={index}
        label={label}
        groupLabel={(key) => groupOf.get(key)}
        groups={groups.map((group) => group.key)}
        has={has}
        onToggle={toggle}
        onAddOther={addOther}
        onRemoveLast={() => change(picks.slice(0, -1))}
        placeholder={picks.length > 0 ? t("searchPlaceholderMore") : t("searchPlaceholder")}
      />

      {picks.length > 0 ? (
        <ul aria-label={t("pickedCount", { count: picks.length })} className="flex flex-col gap-2">
          {picks.map((pick, position) => {
            const name =
              pick.kind === "discipline"
                ? label(pick.key)
                : pick.group
                  ? t("otherInGroup", { name: pick.name, group: tags(["group", pick.group].join(".")) })
                  : t("otherLabel", { name: pick.name });
            return (
              <li
                key={pickId(pick)}
                className="flex flex-wrap items-center justify-between gap-2 rounded-2xl px-3 py-2"
                style={{
                  background: "color-mix(in srgb, var(--primary) 10%, var(--panel))",
                  border: `1px ${pick.kind === "other" ? "dashed" : "solid"} var(--primary)`,
                }}
              >
                <span className="flex min-w-0 items-center gap-1 text-sm font-semibold" style={{ color: "var(--text)" }}>
                  <span className="min-w-0 break-words">{name}</span>
                  <button
                    type="button"
                    aria-label={t("removePick", { name })}
                    onClick={() => change(picks.filter((_, at) => at !== position))}
                    className="flex h-8 w-8 items-center justify-center rounded-full text-base"
                    style={{ color: "var(--text-soft)" }}
                  >
                    ×
                  </button>
                </span>
                <div role="group" aria-label={t("levelFor", { name })} className="flex flex-wrap gap-1">
                  {INTEREST_LEVELS.map((level) => {
                    const on = pick.level === level;
                    return (
                      <button
                        key={level}
                        type="button"
                        aria-pressed={on}
                        onClick={() => change(picks.map((entry, at) => (at === position ? { ...entry, level: on ? null : level } : entry)))}
                        className="min-h-8 rounded-full px-3 text-xs font-semibold"
                        style={{
                          background: on ? "var(--primary)" : "var(--panel)",
                          border: `1px solid ${on ? "var(--primary)" : "var(--border)"}`,
                          color: on ? "var(--primary-contrast)" : "var(--text-soft)",
                        }}
                      >
                        {partners(`level_${level}`)}
                      </button>
                    );
                  })}
                </div>
              </li>
            );
          })}
        </ul>
      ) : null}
      {picks.some((pick) => pick.kind === "other") ? (
        <p className="text-xs leading-5" style={{ color: "var(--text-soft)" }}>{t("otherNote")}</p>
      ) : null}

      {popular.length > 0 ? (
        <div className="flex flex-col gap-2">
          <h2 className="text-sm font-semibold" style={{ color: "var(--text)" }}>{t("popularTitle")}</h2>
          <ChoiceChips
            ariaLabel={t("popularTitle")}
            multiple
            options={popular.map((key) => ({ value: key, label: label(key) }))}
            selected={popular.filter(has)}
            onChange={(values) => {
              const changed = popular.find((key) => values.includes(key) !== has(key));
              if (changed) toggle(changed);
            }}
          />
        </div>
      ) : null}

      {popular.length > 0 && allCount > 0 ? (
        <button
          type="button"
          aria-expanded={listOpen}
          aria-controls="interests-all"
          onClick={() => setShowAll((value) => !value)}
          className="min-h-12 w-full rounded-2xl px-4 text-sm font-bold"
          style={{
            background: "color-mix(in srgb, var(--primary) 12%, var(--panel))",
            border: "2px solid var(--primary)",
            color: "var(--text)",
          }}
        >
          {showAll ? `${t("showLess")} ▴` : `${t("showAll", { count: allCount })} ▾`}
        </button>
      ) : null}

      {listOpen ? (
        <div id="interests-all" className="flex flex-col gap-5">
          {groups.map((group) => (
            <div key={group.key} className="flex flex-col gap-2">
              <h2 className="text-sm font-semibold" style={{ color: "var(--text)" }}>
                {tags(["group", group.key].join("."))}
              </h2>
              <ChoiceChips
                ariaLabel={tags(["group", group.key].join("."))}
                multiple
                options={group.items.map((key) => ({ value: key, label: label(key) }))}
                selected={group.items.filter(has)}
                onChange={(values) => {
                  const changed = group.items.find((key) => values.includes(key) !== has(key));
                  if (changed) toggle(changed);
                }}
              />
            </div>
          ))}
        </div>
      ) : null}

      {catalogue.isError ? <ErrorNotice>{t("loadFailed")}</ErrorNotice> : null}
      {save.isError ? <ErrorNotice>{t("saveFailed")}</ErrorNotice> : null}
      {renderActions({ save: submit, busy: save.isPending, dirty })}
    </div>
  );
}

/** The name of a key in the viewer's language: the message, or the addition's own label. */
function useLabeller(catalogue: InterestsCatalogue | undefined, locale: string, tags: ReturnType<typeof useTranslations>) {
  return useMemo(() => {
    const additions = new Map((catalogue?.additions ?? []).map((addition) => [addition.key, addition.labels]));
    return (key: string) => {
      const labels = additions.get(key);
      if (labels) return labels[locale] ?? labels[locale.split("_")[0]!] ?? labels.en ?? key;
      return tags.has(["discipline", key].join(".")) ? tags(["discipline", key].join(".")) : key;
    };
  }, [catalogue, locale, tags]);
}

/**
 * The search field with its suggestions (a combobox). Enter picks the
 * highlighted suggestion, ↑ ↓ move, Backspace in an empty field removes the
 * last pick, Escape closes. A name with no match is offered as «Άλλο».
 */
function DisciplineSearch({
  index,
  label,
  groupLabel,
  groups,
  has,
  onToggle,
  onAddOther,
  onRemoveLast,
  placeholder,
}: {
  index: ReturnType<typeof buildSearchIndex>;
  label: (key: string) => string;
  groupLabel: (key: string) => string | undefined;
  groups: string[];
  has: (key: string) => boolean;
  onToggle: (key: string) => void;
  onAddOther: (name: string, group: string | null) => void;
  onRemoveLast: () => void;
  placeholder: string;
}) {
  const t = useTranslations("FirstRun");
  const tags = useTranslations("BoxTags");
  const id = useId();
  const input = useRef<HTMLInputElement>(null);
  const [query, setQuery] = useState("");
  const [active, setActive] = useState(0);
  const [otherOpen, setOtherOpen] = useState(false);
  const typed = query.trim().replace(/\s+/g, " ");
  const results = useMemo(() => searchDisciplines(index, query), [index, query]);
  const open = typed.length > 0;
  const nameOk = typed.length >= 2 && typed.length <= 40;
  const showOther = open && nameOk && (results.length === 0 || otherOpen);

  function reset() {
    setQuery("");
    setActive(0);
    setOtherOpen(false);
    input.current?.focus();
  }

  function onKeyDown(event: KeyboardEvent<HTMLInputElement>) {
    if (event.key === "Enter") {
      event.preventDefault();
      const key = results[active];
      if (key) {
        onToggle(key);
        reset();
      } else if (results.length === 0 && nameOk) {
        onAddOther(typed, null);
        reset();
      }
    } else if ((event.key === "ArrowDown" || event.key === "ArrowUp") && results.length > 0) {
      event.preventDefault();
      setActive((current) => (current + (event.key === "ArrowDown" ? 1 : results.length - 1)) % results.length);
    } else if (event.key === "Backspace" && query === "") {
      onRemoveLast();
    } else if (event.key === "Escape") {
      setQuery("");
    }
  }

  return (
    <div className="relative">
      <label htmlFor={`${id}-input`} className="sr-only">{t("searchLabel")}</label>
      <div
        className="flex items-center gap-2 rounded-2xl px-3"
        style={{ background: "var(--panel)", border: "1.5px solid var(--border-strong, var(--border))" }}
      >
        <svg aria-hidden="true" viewBox="0 0 24 24" className="h-4 w-4 shrink-0" style={{ color: "var(--text-soft)" }}>
          <circle cx="11" cy="11" r="7" fill="none" stroke="currentColor" strokeWidth="2" />
          <path d="m20 20-3.5-3.5" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
        </svg>
        <input
          ref={input}
          id={`${id}-input`}
          role="combobox"
          aria-expanded={open}
          aria-controls={`${id}-list`}
          aria-autocomplete="list"
          aria-activedescendant={open && results[active] ? `${id}-option-${active}` : undefined}
          autoComplete="off"
          enterKeyHint="done"
          value={query}
          placeholder={placeholder}
          onChange={(event) => {
            setQuery(event.target.value);
            setActive(0);
            setOtherOpen(false);
          }}
          onKeyDown={onKeyDown}
          className="min-h-12 w-full bg-transparent text-base outline-none"
          style={{ color: "var(--text)" }}
        />
      </div>
      {open ? (
        <div
          className="absolute inset-x-0 top-full z-(--z-popover) mt-1 max-h-80 overflow-auto rounded-2xl p-1 shadow-lg"
          style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
        >
          <ul id={`${id}-list`} role="listbox" aria-label={t("searchLabel")} aria-multiselectable="true">
            {results.map((key, position) => {
              const group = groupLabel(key);
              return (
                <li
                  key={key}
                  id={`${id}-option-${position}`}
                  role="option"
                  aria-selected={has(key)}
                  onMouseDown={(event) => event.preventDefault()}
                  onClick={() => {
                    onToggle(key);
                    reset();
                  }}
                  className="flex min-h-11 cursor-pointer items-center justify-between gap-3 rounded-xl px-3 text-sm"
                  style={{
                    background: position === active ? "color-mix(in srgb, var(--primary) 12%, var(--panel))" : undefined,
                    color: "var(--text)",
                  }}
                >
                  <span className="min-w-0 break-words font-semibold">
                    {has(key) ? "✓ " : ""}
                    {label(key)}
                  </span>
                  {group ? (
                    <span className="shrink-0 text-xs" style={{ color: "var(--text-soft)" }}>
                      {tags(["group", group].join("."))}
                    </span>
                  ) : null}
                </li>
              );
            })}
          </ul>
          {results.length > 0 && nameOk && !otherOpen ? (
            <button
              type="button"
              onMouseDown={(event) => event.preventDefault()}
              onClick={() => setOtherOpen(true)}
              className="m-1 min-h-10 rounded-full px-3 text-sm font-semibold"
              style={{ border: "1px solid var(--border)", color: "var(--text-soft)" }}
            >
              {t("addOtherInstead", { name: typed })}
            </button>
          ) : null}
          {results.length === 0 && !nameOk ? (
            <p className="px-3 py-2 text-sm" style={{ color: "var(--text-soft)" }}>{t("noMatch")}</p>
          ) : null}
          {showOther ? (
            <div className="flex flex-col gap-2 p-2">
              {results.length === 0 ? <p className="text-sm" style={{ color: "var(--text-soft)" }}>{t("noMatch")}</p> : null}
              <button
                type="button"
                onMouseDown={(event) => event.preventDefault()}
                onClick={() => {
                  onAddOther(typed, null);
                  reset();
                }}
                className="min-h-11 rounded-2xl px-4 text-sm font-bold"
                style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
              >
                {t("addOther", { name: typed })}
              </button>
              <p className="text-xs" style={{ color: "var(--text-soft)" }}>{t("otherGroupPrompt")}</p>
              <div role="group" aria-label={t("otherGroupPrompt")} className="flex flex-wrap gap-1.5">
                {groups.map((group) => (
                  <button
                    key={group}
                    type="button"
                    onMouseDown={(event) => event.preventDefault()}
                    onClick={() => {
                      onAddOther(typed, group);
                      reset();
                    }}
                    className="min-h-9 rounded-full px-3 text-xs font-semibold"
                    style={{ border: "1px solid var(--border)", color: "var(--text-soft)" }}
                  >
                    {tags(["group", group].join("."))}
                  </button>
                ))}
              </div>
            </div>
          ) : null}
        </div>
      ) : null}
    </div>
  );
}
