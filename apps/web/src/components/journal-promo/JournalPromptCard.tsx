"use client";

import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { apiRequest } from "@/api/client";
import type { FeelValue } from "@/api/class-moments";
import type { CommunityClub } from "@/api/community";
import {
  dismissJournalPrompt,
  fetchJournalPrompt,
  JOURNAL_PROMPT_KEY,
  type JournalPromptCard as Card,
} from "@/api/journal-nudges";
import { ClassFeelPicker } from "@/components/class-moments/ClassFeel";
import { ComposeSheet } from "@/components/community/ComposeSheet";
import { dayQuestion } from "@/components/journal-promo/day-questions";
import { QuickJournalEntry } from "@/components/journal-promo/QuickJournalEntry";
import { useSession } from "@/components/session-provider";

/**
 * ADR-1000 (ANR pick «inapp» A): one card at the top of the Feed, never a
 * pop-up, at most one a day. After a class: «Πώς πήγε;» with one tap. After
 * a PR: share it. A new account: «Πες γεια». Otherwise, on the first open of
 * the day, a rotating question written straight into the Journal. ✕ closes
 * it for today and keeps that kind away for 3 days.
 */
export function JournalPromptCard({ clubs }: { clubs: CommunityClub[] }) {
  const t = useTranslations("JournalPromo");
  const { tokens, currentUser } = useSession();
  const token = tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  const key = [...JOURNAL_PROMPT_KEY, currentUser?.id] as const;
  const prompt = useQuery({
    queryKey: key,
    enabled: Boolean(token),
    queryFn: () => fetchJournalPrompt(token!),
    staleTime: 5 * 60_000,
  });
  const [closed, setClosed] = useState(false);
  const dismiss = useMutation({
    mutationFn: () => dismissJournalPrompt(token!),
    onMutate: () => setClosed(true),
    onSettled: () => queryClient.invalidateQueries({ queryKey: JOURNAL_PROMPT_KEY }),
  });

  const card = prompt.data;
  if (!card || closed) return null;

  return (
    <section
      aria-label={t("card.label")}
      className="relative rounded-3xl p-4"
      style={{ background: "var(--panel)", border: "1px solid var(--primary)" }}
      data-testid="journal-prompt"
      data-kind={card.kind}
    >
      <div className="mb-2 flex items-center justify-between gap-2">
        <p className="text-xs font-bold uppercase tracking-[0.16em]" style={{ color: "var(--primary)" }}>
          {card.kind === "hello" || card.kind === "pr" ? t("card.kickerFeed") : t("card.kickerJournal")}
        </p>
        <button
          type="button"
          onClick={() => dismiss.mutate()}
          aria-label={t("card.close")}
          className="grid h-9 w-9 place-items-center rounded-full"
          style={{ color: "var(--muted)" }}
          data-testid="journal-prompt-close"
        >
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" aria-hidden="true">
            <path d="M6 6l12 12M18 6L6 18" />
          </svg>
        </button>
      </div>
      <CardBody card={card} clubs={clubs} />
    </section>
  );
}

function CardBody({ card, clubs }: { card: Card; clubs: CommunityClub[] }) {
  const t = useTranslations("JournalPromo");
  switch (card.kind) {
    case "class":
      return <ClassCard card={card} />;
    case "pr":
      return (
        <ShareCard
          clubs={clubs}
          title={t("card.pr.title", { name: card.pr_name ?? "", score: String(card.pr_score ?? ""), unit: card.pr_unit ?? "" })}
          body={t("card.pr.body")}
          cta={t("card.pr.cta")}
          attachment={card.pr_id ? { type: "pr", id: card.pr_id } : null}
        />
      );
    case "hello":
      return (
        <ShareCard
          clubs={clubs}
          title={t("card.hello.title")}
          body={t("card.hello.body")}
          cta={t("card.hello.cta")}
          initialBody={t("card.hello.opening")}
        />
      );
    default: {
      const kind = dayQuestion(card.template);
      return <QuickJournalEntry kind={kind} question={t(`card.day.${kind}`)} hint={t("card.day.hint")} />;
    }
  }
}

function ClassCard({ card }: { card: Card }) {
  const t = useTranslations("JournalPromo");
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  const [feel, setFeel] = useState<FeelValue | null>(null);
  // ADR-1050: without a check-in, first «Πήγες;», so nobody is asked how a class went that they missed.
  const [went, setWent] = useState(card.checked_in !== false);
  const classPath = `/org/${encodeURIComponent(card.organization_slug ?? "")}/me/classes/${encodeURIComponent(card.scheduled_class_id ?? "")}`;
  const save = useMutation({
    mutationFn: (value: FeelValue) =>
      apiRequest(`${classPath}/feel`, { method: "PUT", token: token!, scope: "account", body: { feel: value } }),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ["my", "journal"] }),
  });
  const notToday = useMutation({
    mutationFn: () => apiRequest(`${classPath}/not-today`, { method: "POST", token: token!, scope: "account" }),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: JOURNAL_PROMPT_KEY }),
  });

  if (notToday.isSuccess) {
    return (
      <p className="text-sm font-semibold" role="status" style={{ color: "var(--text)" }} data-testid="class-not-today-done">
        {t("card.class.notTodayDone")}
      </p>
    );
  }

  if (!went) {
    return (
      <div className="flex flex-col gap-3">
        <div>
          <p className="text-base font-semibold" style={{ color: "var(--text)" }}>
            {card.class_name ? t("card.class.went", { class: card.class_name }) : t("card.class.wentPlain")}
          </p>
          <p className="mt-0.5 text-xs leading-5" style={{ color: "var(--muted)" }}>{t("card.class.wentHint")}</p>
        </div>
        <div className="grid grid-cols-2 gap-2">
          <button
            type="button"
            onClick={() => setWent(true)}
            className="min-h-11 rounded-2xl text-sm font-semibold"
            style={{ background: "var(--primary)", color: "var(--primary-contrast, var(--bg))" }}
            data-testid="class-went"
          >
            {t("card.class.yes")}
          </button>
          <button
            type="button"
            onClick={() => notToday.mutate()}
            disabled={notToday.isPending || !card.organization_slug}
            className="min-h-11 rounded-2xl text-sm font-semibold disabled:opacity-60"
            style={{ border: "1px solid var(--border)", color: "var(--text)" }}
            data-testid="class-not-today"
          >
            {t("card.class.notToday")}
          </button>
        </div>
        {notToday.isError ? <p className="text-xs" style={{ color: "var(--danger)" }}>{t("entry.error")}</p> : null}
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-3">
      <div>
        <p className="text-base font-semibold" style={{ color: "var(--text)" }}>
          {card.class_name ? t("card.class.title", { class: card.class_name }) : t("card.class.titlePlain")}
        </p>
        <p className="mt-0.5 text-xs leading-5" style={{ color: "var(--muted)" }}>{t("card.class.hint")}</p>
      </div>
      {save.isSuccess ? (
        <p className="text-sm font-semibold" role="status" style={{ color: "var(--text)" }}>{t("entry.done")}</p>
      ) : (
        <ClassFeelPicker
          value={feel}
          disabled={save.isPending || !card.organization_slug}
          onPick={(value) => {
            setFeel(value);
            save.mutate(value);
          }}
        />
      )}
      {save.isError ? <p className="text-xs" style={{ color: "var(--danger)" }}>{t("entry.error")}</p> : null}
    </div>
  );
}

function ShareCard({
  clubs,
  title,
  body,
  cta,
  attachment = null,
  initialBody,
}: {
  clubs: CommunityClub[];
  title: string;
  body: string;
  cta: string;
  attachment?: { type: "pr"; id: string } | null;
  initialBody?: string;
}) {
  const [open, setOpen] = useState(false);
  return (
    <div className="flex flex-col gap-3">
      <div>
        <p className="text-base font-semibold" style={{ color: "var(--text)" }}>{title}</p>
        <p className="mt-0.5 text-sm leading-5" style={{ color: "var(--muted)" }}>{body}</p>
      </div>
      <button
        type="button"
        onClick={() => setOpen(true)}
        className="min-h-11 rounded-2xl text-sm font-semibold"
        style={{ background: "var(--primary)", color: "var(--primary-contrast, var(--bg))" }}
      >
        {cta}
      </button>
      {open ? (
        <ComposeSheet clubs={clubs} initialAttachment={attachment} initialBody={initialBody} onClose={() => setOpen(false)} />
      ) : null}
    </div>
  );
}
