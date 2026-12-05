"use client";

import { useRef, useState, type ReactNode } from "react";

import { currentOrganizationSlug } from "@/api/client";
import { useMentionSuggestions } from "@/components/mentions/MentionField";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { serializeMentions, type MentionPick } from "@/lib/mentions";

type MessageComposerProps = {
  value: string;
  onChange: (value: string) => void;
  /** Called with the text to send: picked @names already turned into tokens. */
  onSend: (body: string) => void;
  /** ADR-1040: a group chat (more than two people) offers people to tag after `@`. */
  mentions?: boolean;
  onFocus?: () => void;
  onBlur?: () => void;
  placeholder: string;
  sendLabel: string;
  sendingLabel?: string;
  sending?: boolean;
  error?: string | null;
  /** ADR-1090: the «+» left of the field. */
  leading?: ReactNode;
  /** ADR-1090: the picked attachments, above the field. */
  above?: ReactNode;
  /** ADR-1090: whether Send works; by default, when there is text. */
  canSend?: boolean;
};

export function MessageComposer({
  value,
  onChange,
  onSend,
  onFocus,
  onBlur,
  placeholder,
  sendLabel,
  sendingLabel,
  sending = false,
  error,
  mentions = false,
  leading,
  above,
  canSend,
}: MessageComposerProps) {
  const sendDisabled = !(canSend ?? Boolean(value.trim())) || sending;
  const fieldRef = useRef<HTMLTextAreaElement>(null);
  const [picks, setPicks] = useState<MentionPick[]>([]);
  const tagging = useMentionSuggestions(
    fieldRef,
    { text: value, setText: onChange, addPick: (pick) => setPicks((current) => [...current, pick]) },
    "group_message",
    mentions,
    // ADR-1040: anyone in a group chat may write `@all`; `@class` offers the box's classes.
    mentions ? { all: true, organizationSlug: currentOrganizationSlug() } : {},
  );

  function send() {
    onSend(mentions ? serializeMentions(value, picks) : value);
    setPicks([]);
  }

  return (
    <div>
      {error ? (
        <ErrorNotice className="mb-2 whitespace-pre-wrap">
          {error}
        </ErrorNotice>
      ) : null}
      {above}
      <div className="flex items-end gap-2">
        {leading}
        <textarea
          {...(mentions ? tagging.fieldProps : {})}
          ref={fieldRef}
          className="min-h-20 max-h-48 flex-1 resize-y rounded-[1rem] px-3 py-2 text-sm leading-5 outline-none"
          style={{
            background: "var(--card)",
            color: "var(--text)",
            border: "1px solid var(--border-strong)",
          }}
          placeholder={placeholder}
          rows={3}
          value={value}
          onBlur={() => {
            tagging.fieldProps.onBlur();
            onBlur?.();
          }}
          onChange={(event) => {
            onChange(event.target.value);
            tagging.fieldProps.onChange(event);
          }}
          onFocus={onFocus}
        />
        {tagging.menu}
        <button
          type="button"
          onClick={send}
          disabled={sendDisabled}
          className="rounded-full px-3 py-2 text-xs font-semibold"
          style={{
            background: "var(--primary)",
            color: "var(--primary-contrast)",
            opacity: sendDisabled ? 0.4 : 1,
          }}
        >
          {sending && sendingLabel ? sendingLabel : sendLabel}
        </button>
      </div>
    </div>
  );
}
