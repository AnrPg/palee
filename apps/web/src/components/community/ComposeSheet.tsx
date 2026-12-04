"use client";

import { useMemo, useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { FEED_KEY, type AttachmentType, type CommunityClub } from "@/api/community";
import { SUMMARY_KEY } from "@/api/social";
import { fetchJournalPage, typedItem, type TypedJournalItem } from "@/api/journal";
import { fetchPostAttachment, type ShareableAttachmentType } from "@/api/media";
import { clientErrorMessage } from "@/components/client/errors";
import { formatDateTime } from "@/components/client/format";
import {
  attachmentTypeOf,
  audienceReach,
  channelName,
  composeTargetGroups,
  initialComposeTarget,
  newOperationId,
  sameTarget,
  type ComposeTarget,
} from "@/components/community/community";
import { Attachment } from "@/components/community/PostCard";
import {
  publishToTarget,
  readStored,
  rememberedTarget,
  rememberTarget,
  targetLabel as labelOfTarget,
  writeStored,
} from "@/components/community/publish-target";
import { ComposeMediaPicker } from "@/components/media/ComposeMediaPicker";
import { MentionField, useMentionDraft } from "@/components/mentions/MentionField";
import { useComposeMedia } from "@/components/media/useComposeMedia";
import { formatScore } from "@/components/pantheon/PantheonCard";
import { useSession } from "@/components/session-provider";
import { useSocialSummary } from "@/components/social/use-social";
import { useUiTranslations } from "@/i18n/ui";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { Dialog } from "@/components/ui/Dialog";
import { ErrorNotice } from "@/components/ui/ErrorNotice";

/**
 * ADR-621: «Γράψε κάτι στο club…», a field-like button over a club's Ροή on
 * the box page; it opens the same compose sheet as ⊕, aimed at the club.
 */
export function ComposePrompt({
  clubs,
  clubId,
  channelId,
}: {
  clubs: CommunityClub[];
  clubId: string;
  channelId?: string | null;
}) {
  const t = useTranslations("Community");
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        className="flex min-h-14 w-full items-center gap-3 rounded-3xl px-3 text-start"
        style={{ background: "var(--panel)", border: "1px solid var(--border)" }}
        data-testid="club-compose-prompt"
      >
        <span aria-hidden="true" className="grid h-9 w-9 shrink-0 place-items-center rounded-full" style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}>
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4">
            <path d="M12 5v14M5 12h14" />
          </svg>
        </span>
        <span className="min-w-0 flex-1 truncate rounded-full px-4 py-2.5 text-sm" style={{ background: "var(--panel-raised)", color: "var(--dim)" }}>
          {t("composePrompt")}
        </span>
      </button>
      {open ? <ComposeSheet clubs={clubs} clubId={clubId} channelId={channelId} onClose={() => setOpen(false)} /> : null}
    </>
  );
}

/**
 * ⊕ button that opens compose (vision §7.1). Everyone can post: to a club
 * channel, or to their own profile for followers or everyone (ADR-142).
 */
export function ComposeButton({
  clubs,
  clubId,
  channelId,
}: {
  clubs: CommunityClub[];
  clubId?: string | null;
  channelId?: string | null;
}) {
  const t = useTranslations("Community");
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        type="button"
        onClick={() => setOpen(true)}
        aria-label={t("compose")}
        className="flex h-11 w-11 items-center justify-center rounded-full"
        style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
      >
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" aria-hidden="true">
          <path d="M12 5v14M5 12h14" />
        </svg>
      </button>
      {open ? <ComposeSheet clubs={clubs} clubId={clubId} channelId={channelId} onClose={() => setOpen(false)} /> : null}
    </>
  );
}

const SHAREABLE_KINDS = ["execution", "training_log", "pr"] as const;
const PUBLIC_NOTE_KEY = "palee:compose-public-note-seen";

function isPublic(target: ComposeTarget) {
  return target.kind === "profile" ? target.audience === "public" : target.public;
}

/**
 * Compose (vision §7.1, mockup `compose`): photos or a video first (ADR-157),
 * then the text, a journal attachment and who sees it. `initialAttachment`
 * prefills a just-logged PR («Μοιράσου το»); nothing posts before «Δημοσίευση».
 */
export function ComposeSheet({
  clubs,
  clubId,
  channelId,
  initialAttachment,
  initialBody = "",
  onClose,
}: {
  clubs: CommunityClub[];
  clubId?: string | null;
  channelId?: string | null;
  initialAttachment?: { type: ShareableAttachmentType; id: string } | null;
  /** ADR-1000: a prompt's opening words («Πες γεια…», the week's theme). */
  initialBody?: string;
  onClose: () => void;
}) {
  const t = useTranslations("Community");
  const tUi = useUiTranslations();
  const locale = useUiLocale();
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const tMedia = useTranslations("Media");
  const queryClient = useQueryClient();
  const media = useComposeMedia();
  const cancel = () => {
    media.release(true);
    onClose();
  };
  const groups = composeTargetGroups(clubs);
  const [target, setTarget] = useState<ComposeTarget>(() =>
    initialComposeTarget(clubs, initialAttachment ? null : rememberedTarget(), clubId, channelId),
  );
  const [picking, setPicking] = useState(false);
  const [publicNoteSeen, setPublicNoteSeen] = useState(() => readStored<boolean>(PUBLIC_NOTE_KEY) === true);
  const draft = useMentionDraft(initialBody);
  const body = draft.text;
  const [attachment, setAttachment] = useState<{ type: AttachmentType; id: string } | null>(initialAttachment ?? null);
  const [operationId] = useState(newOperationId);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const entries = useQuery({
    queryKey: ["community", "attachable"],
    enabled: Boolean(token),
    queryFn: () => fetchJournalPage(token!, { kinds: [...SHAREABLE_KINDS], limit: 10 }),
  });
  const attachable = useMemo(() => (entries.data?.items ?? []).map(typedItem), [entries.data]);
  const preset = useQuery({
    queryKey: ["community", "attachment-preview", initialAttachment?.type, initialAttachment?.id],
    enabled: Boolean(token && initialAttachment),
    queryFn: () => fetchPostAttachment(token!, initialAttachment!.type, initialAttachment!.id),
    staleTime: 60_000,
  });
  const presetListed = Boolean(initialAttachment && attachable.some((item) => item.id === initialAttachment.id));
  const presetChosen = Boolean(initialAttachment && attachment?.id === initialAttachment.id);
  const channelTarget =
    target.kind === "channel"
      ? groups.flatMap((group) => group.channels.map((channel) => ({ club: group.club, channel }))).find(
          (option) => option.channel.id === target.channelId,
        )
      : undefined;
  const ready = target.kind === "profile" || Boolean(channelTarget);
  const showPublicNote = isPublic(target) && !publicNoteSeen;

  const targetLabel = (value: ComposeTarget) => labelOfTarget(clubs, value, t);

  const hasContent = Boolean(body.trim() || attachment || media.count > 0);
  const canPublish = !busy && ready && hasContent && !media.blocked;

  async function publish() {
    if (!token || !canPublish) return;
    setBusy(true);
    setError(null);
    const content = {
      body: draft.toSend() || undefined,
      attachment_type: attachment?.type,
      attachment_id: attachment?.id,
      media_ids: media.mediaIds.length ? media.mediaIds : undefined,
      client_operation_id: operationId,
    };
    try {
      await publishToTarget(token, clubs, target, content);
      if (target.kind === "profile") await queryClient.invalidateQueries({ queryKey: SUMMARY_KEY });
      rememberTarget(target);
      if (isPublic(target)) writeStored(PUBLIC_NOTE_KEY, true);
      await queryClient.invalidateQueries({ queryKey: FEED_KEY });
      media.release(false);
      onClose();
    } catch (caught) {
      setError(clientErrorMessage(caught, tUi));
      setBusy(false);
    }
  }

  return (
    <>
      <Dialog
        onClose={cancel}
        title={t("compose")}
        size="md"
        bodyClassName="flex flex-col gap-4"
        footer={
        <div className="flex flex-wrap w-full gap-2">
          <button
            type="button"
            onClick={cancel}
            className="min-h-12 flex-1 rounded-2xl text-sm font-semibold"
            style={{ border: "1px solid var(--border)", color: "var(--text)" }}
          >
            {t("cancel")}
          </button>
          <button
            type="button"
            onClick={() => void publish()}
            disabled={!canPublish}
            className="min-h-12 flex-1 rounded-2xl text-sm font-bold disabled:opacity-50"
            style={{ background: "var(--primary)", color: "var(--primary-contrast)" }}
          >
            {busy ? t("publishing") : t("publish")}
          </button>
        </div>
        }
      >
        <ComposeMediaPicker media={media} />
        <MentionField
          draft={draft}
          kind={target.kind === "profile" ? "profile_post" : "club_post"}
          context={{
            all: Boolean(channelTarget?.channel.can_moderate),
            organizationSlug: channelTarget?.club.organization_slug ?? null,
          }}
          id="compose-body"
          label={t("composePlaceholder")}
          maxLength={5000}
          rows={4}
          placeholder={t("composePlaceholder")}
          className="rounded-2xl p-3 text-sm"
          style={{ background: "var(--panel-raised)", border: "1px solid var(--border)", color: "var(--text)" }}
        />

        <fieldset className="flex flex-col gap-2">
          <legend className="mb-1 text-xs font-bold uppercase tracking-[0.18em]" style={{ color: "var(--dim)" }}>
            {t("composeAttach")}
          </legend>
          <Choice name="attachment" checked={!attachment} onChange={() => setAttachment(null)} label={t("composeAttachNone")} />
          {initialAttachment && !presetListed ? (
            <Choice
              name="attachment"
              checked={presetChosen}
              onChange={() => setAttachment(initialAttachment)}
              label={presetLabel(preset.data?.attachment, t)}
            />
          ) : null}
          {entries.isSuccess && attachable.length === 0 ? (
            <p className="text-sm" style={{ color: "var(--dim)" }}>{t("composeAttachEmpty")}</p>
          ) : null}
          {attachable.map((item) => {
            const type = attachmentTypeOf(item.kind);
            if (!type) return null;
            return (
              <Choice
                key={`${item.kind}:${item.id}`}
                name="attachment"
                checked={attachment?.id === item.id}
                onChange={() => setAttachment({ type, id: item.id })}
                label={entryLabel(item, t)}
                hint={formatDateTime(item.occurred_at, locale)}
              />
            );
          })}
        </fieldset>

        {presetChosen && preset.data ? (
          <div data-testid="compose-attachment-preview">
            <Attachment type={preset.data.attachment_type} snapshot={preset.data.attachment} />
          </div>
        ) : null}

        <button
          type="button"
          onClick={() => setPicking(true)}
          aria-haspopup="dialog"
          className="flex min-h-12 items-center justify-between gap-3 rounded-2xl px-3 text-start"
          style={{ border: "1px solid var(--border)" }}
        >
          <span className="flex min-w-0 flex-col">
            <span className="text-xs font-bold uppercase tracking-[0.18em]" style={{ color: "var(--dim)" }}>
              {t("composeWhere")}
            </span>
            <span className="truncate text-sm font-semibold" style={{ color: "var(--text)" }}>{targetLabel(target)}</span>
          </span>
          <span aria-hidden="true" style={{ color: "var(--dim)" }}>›</span>
        </button>
        {showPublicNote ? (
          <p role="note" className="rounded-2xl p-3 text-sm" style={{ background: "var(--panel-raised)", color: "var(--text-soft)" }}>
            {t("publicNote")}{" "}
            <button
              type="button"
              className="font-semibold underline"
              style={{ color: "var(--text)" }}
              onClick={() => {
                writeStored(PUBLIC_NOTE_KEY, true);
                setPublicNoteSeen(true);
              }}
            >
              {t("publicNoteOk")}
            </button>
          </p>
        ) : null}

        {media.count > 0 && media.blocked && !busy ? (
          <p role="status" className="text-xs" style={{ color: "var(--dim)" }}>
            {media.busy ? tMedia("waitUploads") : tMedia("fixUploads")}
          </p>
        ) : null}
        {error ? <ErrorNotice>{error}</ErrorNotice> : null}
      </Dialog>
      {picking ? (
        <AudienceSheet
          groups={groups}
          selected={target}
          onPick={(value) => {
            setTarget(value);
            setPicking(false);
          }}
          onClose={() => setPicking(false)}
        />
      ) : null}
    </>
  );
}

/** The prefilled attachment's line before (or without) its journal entry in the list. */
function presetLabel(snapshot: Record<string, unknown> | undefined, t: (key: string) => string) {
  const title = typeof snapshot?.title === "string" ? snapshot.title : null;
  if (!title) return t("attachmentPr");
  const score = Number(snapshot?.score);
  return snapshot?.score != null && Number.isFinite(score) && typeof snapshot?.unit === "string"
    ? [title, formatScore(score, snapshot.unit as Parameters<typeof formatScore>[1])].join(" · ")
    : title;
}

/**
 * «Ποιος το βλέπει» (plan §5a Q13): channels grouped by club, then the
 * profile audiences, each saying who sees it and where; under them
 * «Πού θα φανεί» for the chosen one (mockup A, 2026-11-09).
 */
export function AudienceSheet({
  groups,
  selected,
  onPick,
  onClose,
}: {
  groups: ReturnType<typeof composeTargetGroups>;
  selected: ComposeTarget;
  onPick: (target: ComposeTarget) => void;
  onClose: () => void;
}) {
  const t = useTranslations("Community");
  const summary = useSocialSummary();
  const aroundVisible = summary.data?.around_visibility?.visible ?? false;
  const selectedChannel =
    selected.kind === "channel"
      ? groups.flatMap(({ club, channels }) => channels.map((channel) => ({ club, channel }))).find(
          ({ channel }) => channel.id === selected.channelId,
        )
      : undefined;
  const option = (target: ComposeTarget, label: string, hint: string, key: string) => (
    <Choice key={key} name="audience" checked={sameTarget(target, selected)} onChange={() => onPick(target)} label={label} hint={hint} />
  );

  return (
    <Dialog onClose={onClose} title={t("composeWhere")} size="md" bodyClassName="flex flex-col gap-4">
        {groups.map(({ club, channels, publicChannel }) => (
          <fieldset key={club.id} className="flex flex-col gap-2">
            <legend className="mb-1 text-xs font-bold uppercase tracking-[0.18em]" style={{ color: "var(--dim)" }}>
              {club.name}
            </legend>
            {channels.map((channel) =>
              option(
                { kind: "channel", channelId: channel.id, public: false },
                `#${channelName(channel, t)}`,
                t("composeAudienceHint"),
                channel.id,
              ),
            )}
            {publicChannel
              ? option(
                  { kind: "channel", channelId: publicChannel.id, public: true },
                  t("audienceBoxPublic", { club: club.name }),
                  t("audienceBoxPublicHint"),
                  `${publicChannel.id}:public`,
                )
              : null}
          </fieldset>
        ))}
        <fieldset className="flex flex-col gap-2">
          <legend className="mb-1 text-xs font-bold uppercase tracking-[0.18em]" style={{ color: "var(--dim)" }}>
            {t("audienceProfile")}
          </legend>
          {option({ kind: "profile", audience: "followers" }, t("audienceFollowers"), t("audienceFollowersHint"), "followers")}
          {option({ kind: "profile", audience: "public" }, t("audiencePublic"), t("audiencePublicHint"), "public")}
        </fieldset>
        <div
          data-testid="compose-reach"
          aria-live="polite"
          className="rounded-2xl p-3 text-sm"
          style={{ background: "var(--panel-raised)", color: "var(--text-soft)" }}
        >
          <p className="font-semibold" style={{ color: "var(--text)" }}>{t("whereTitle")}</p>
          <ul className="mt-1 flex flex-col gap-0.5 ps-5" style={{ listStyleType: "disc" }}>
            {audienceReach(selected, aroundVisible).map((place) => {
              const label = t(place.key, {
                channel: selectedChannel ? channelName(selectedChannel.channel, t) : "",
                club: selectedChannel?.club.name ?? "",
              });
              return place.shown ? (
                <li key={place.key}>{label}</li>
              ) : (
                <li key={place.key} className="line-through" style={{ color: "var(--dim)" }}>
                  <span className="sr-only">{t("whereNot")} </span>
                  {label}
                </li>
              );
            })}
          </ul>
        </div>
    </Dialog>
  );
}

function entryLabel(item: TypedJournalItem, t: (key: string) => string): string {
  switch (item.kind) {
    case "execution":
      return item.entry.workout_title ?? t("attachmentWorkout");
    case "training_log":
      return item.entry.title ?? t("attachmentWorkout");
    case "pr":
      return `${item.entry.name} · ${formatScore(Number(item.entry.current_score), item.entry.unit)}`;
    default:
      return t("attachmentWorkout");
  }
}

function Choice({
  name,
  checked,
  onChange,
  label,
  hint,
}: {
  name: string;
  checked: boolean;
  onChange: () => void;
  label: string;
  hint?: string;
}) {
  return (
    <label className="flex min-h-11 cursor-pointer items-center gap-3 rounded-2xl px-3 py-2" style={{ border: "1px solid var(--border)" }}>
      <input type="radio" name={name} checked={checked} onChange={onChange} />
      <span className="flex min-w-0 flex-col">
        <span className="truncate text-sm font-semibold" style={{ color: "var(--text)" }}>{label}</span>
        {hint ? <span className="text-xs" style={{ color: "var(--dim)" }}>{hint}</span> : null}
      </span>
    </label>
  );
}
