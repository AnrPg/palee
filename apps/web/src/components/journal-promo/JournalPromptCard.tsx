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
import { QuickJournalEntry } from "@/components/journal-promo/QuickJournalEntry";
import { useSession } from "@/components/session-provider";

/** The «day» card's questions, by the template the server chose for today. */
const DAY_QUESTIONS = ["day_feel", "day_sleep", "day_goal", "day_body", "day_win", "day_grateful", "day_plan"] as const;
type DayQuestion = (typeof DAY_QUESTIONS)[number];

function dayQuestion(template: string | null | undefined): DayQuestion {
  return (DAY_QUESTIONS as readonly string[]).includes(template ?? "") ? (template as DayQuestion) : "day_feel";
}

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
    default:
      return (
        <QuickJournalEntry
          question={t(`card.day.${dayQuestion(card.template)}`)}
          hint={t("card.day.hint")}
        />
      );
  }
}

function ClassCard({ card }: { card: Card }) {
  const t = useTranslations("JournalPromo");
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const queryClient = useQueryClient();
  const [feel, setFeel] = useState<FeelValue | null>(null);
  const save = useMutation({
    mutationFn: (value: FeelValue) =>
      apiRequest(
        `/org/${encodeURIComponent(card.organization_slug ?? "")}/me/classes/${encodeURIComponent(card.scheduled_class_id ?? "")}/feel`,
        { method: "PUT", token: token!, scope: "account", body: { feel: value } },
      ),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ["my", "journal"] }),
  });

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
