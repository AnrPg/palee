"use client";

import { useTranslations } from "next-intl";

import { useUiLocale } from "@/i18n/use-ui-locale";
import { dayName } from "@/lib/message-search";

/** The day of the topmost message, floating at the top while scrolling (ADR-1090). */
export function FloatingDay({ day }: { day: string | null }) {
  const t = useTranslations("MessageExtras");
  const locale = useUiLocale();
  if (!day) return null;
  return (
    <div className="pointer-events-none sticky top-1 z-10 flex justify-center" aria-hidden="true">
      <span
        className="rounded-full px-3 py-1 text-xs font-semibold shadow"
        style={{ background: "var(--panel-raised)", color: "var(--text-soft)", border: "1px solid var(--border)" }}
        data-testid="floating-day"
      >
        {dayName(day, new Date(), locale, { today: t("today"), yesterday: t("yesterday") })}
      </span>
    </div>
  );
}

/** «↓» back to the newest message, with how many arrived meanwhile (ADR-1090). */
export function JumpToNewest({ unseen, onClick }: { unseen: number; onClick: () => void }) {
  const t = useTranslations("MessageExtras");
  return (
    <div className="pointer-events-none sticky bottom-2 z-10 flex justify-end">
      <button
        type="button"
        onClick={onClick}
        className="pointer-events-auto flex min-h-11 items-center gap-1 rounded-full px-4 text-sm font-semibold shadow"
        style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
        aria-label={unseen ? t("newMessages", { count: unseen }) : t("toNewest")}
        data-testid="jump-to-newest"
      >
        <span aria-hidden="true">↓</span>
        {unseen ? t("newMessages", { count: unseen }) : null}
      </button>
    </div>
  );
}
