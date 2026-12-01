"use client";

import { useRef, useState, type CSSProperties, type ReactNode } from "react";

import { Popover } from "./Popover";

export type MoreMenuItem = {
  label: string;
  onSelect: () => void;
  /** Destructive items (cancel, delete) show in the danger colour, after a divider. */
  tone?: "danger";
  /** One line under the label saying what the item does; shown when the menu has `showHints`. */
  hint?: string;
  disabled?: boolean;
  testId?: string;
};

/**
 * ⋯ with a short menu of the less common actions on a card, post or person.
 * Action rows keep one or two visible buttons and put the rest here, so a row
 * never overflows its card on a narrow screen or in a long language.
 * Destructive items always come last, below a divider.
 */
export function MoreMenu({
  label,
  items,
  testId,
  variant = "plain",
  showHints = false,
  trigger,
  icon,
}: {
  /** Accessible name of the ⋯ button and of the menu. */
  label: string;
  items: MoreMenuItem[];
  testId?: string;
  /**
   * `pill` matches the rounded action buttons next to it on a card; `tile` the
   * big square controls of a dock. ANR picks 2026-11-30: `solid` (filled, the
   * strongest contrast) for a page's own top bar, `outline` (ring, no fill)
   * for a card's ⋯, so the two menus never look like the same thing.
   */
  variant?: "plain" | "pill" | "tile" | "solid" | "outline" | "lux";
  /** Drawn instead of ⋯ (ADR-930: the package's ✎ that edits, copies and deletes). */
  icon?: ReactNode;
  /** Show each item's `hint` under its label (a screen's «?» help mode). */
  showHints?: boolean;
  /**
   * A worded button instead of ⋯ that opens the same menu (a page's bottom
   * bar offering «Επεξεργασία τμήματος» next to the ⋯ at its top).
   */
  trigger?: { text: string; className: string; style: CSSProperties };
}) {
  const [open, setOpen] = useState(false);
  const buttonRef = useRef<HTMLButtonElement>(null);
  const regular = items.filter((item) => item.tone !== "danger");
  const danger = items.filter((item) => item.tone === "danger");
  if (items.length === 0) return null;

  const renderItem = (item: MoreMenuItem) => (
    <li key={item.label} role="none">
      <button
        type="button"
        role="menuitem"
        disabled={item.disabled}
        data-testid={item.testId}
        onClick={() => {
          setOpen(false);
          item.onSelect();
        }}
        className="block min-h-11 w-full px-4 text-start text-sm font-semibold disabled:opacity-50"
        style={{ color: item.tone === "danger" ? "var(--danger)" : "var(--text)" }}
      >
        {item.label}
        {showHints && item.hint ? (
          <span className="block pb-1.5 text-xs font-normal" style={{ color: "var(--muted)" }}>
            {item.hint}
          </span>
        ) : null}
      </button>
    </li>
  );

  return (
    <div className={variant === "lux" ? "relative ms-auto shrink-0" : "relative shrink-0"}>
      <button
        ref={buttonRef}
        type="button"
        aria-label={trigger ? undefined : label}
        aria-haspopup="menu"
        aria-expanded={open}
        data-testid={testId}
        onClick={() => setOpen((value) => !value)}
        className={
          trigger
            ? trigger.className
            : variant === "lux"
            ? "flex h-9 w-9 items-center justify-center rounded-full"
            : variant === "pill" || variant === "solid" || variant === "outline"
            ? "flex h-10 min-w-10 items-center justify-center rounded-full px-3 text-lg font-bold leading-none"
            : variant === "tile"
              ? "flex h-full min-h-14 w-14 items-center justify-center rounded-2xl text-xl font-bold"
              : "flex h-11 w-11 items-center justify-center rounded-full text-lg font-bold"
        }
        style={
          trigger
            ? trigger.style
            : variant === "lux"
            ? LUX_ICON_STYLE
            : variant === "pill"
            ? { background: "var(--card)", color: "var(--text-soft)" }
            : variant === "solid"
            ? SOLID_ICON_STYLE
            : variant === "outline"
            ? OUTLINE_ICON_STYLE
            : variant === "tile"
              ? { background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }
              : { color: "var(--dim)" }
        }
      >
        {trigger ? trigger.text : <span aria-hidden="true">{icon ?? "⋯"}</span>}
      </button>
      <Popover
        anchorRef={buttonRef}
        open={open}
        onClose={() => setOpen(false)}
        align="end"
        minWidth={showHints ? 240 : 180}
        className="rounded-2xl py-1 shadow-lg"
        style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
      >
        <ul role="menu" aria-label={label}>
          {regular.map(renderItem)}
          {regular.length > 0 && danger.length > 0 ? (
            <li role="separator" className="my-1 h-px" style={{ background: "var(--border)" }} />
          ) : null}
          {danger.map(renderItem)}
        </ul>
      </Popover>
    </div>
  );
}

/** A page top bar's ✎, ⋯ and «Κλείσιμο»: filled, the strongest contrast in either theme. */
export const SOLID_ICON_STYLE: CSSProperties = { background: "var(--text)", color: "var(--bg)" };

/** A card's own ⋯: a ring in the text colour, no fill, so it differs from the page's menu. */
export const OUTLINE_ICON_STYLE: CSSProperties = {
  background: "transparent",
  color: "var(--text)",
  border: "2px solid var(--text)",
};

/**
 * ANR pick 2026-12-01: a delicate dark 36px circle with a soft shadow, for a
 * thin ✎ (1.7 stroke) next to a row of chips.
 */
export const LUX_ICON_STYLE: CSSProperties = {
  background: "var(--text)",
  color: "var(--bg)",
  boxShadow: "0 1px 2px color-mix(in srgb, #000 25%, transparent)",
};
