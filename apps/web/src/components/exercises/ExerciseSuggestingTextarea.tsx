"use client";

import { useRef, type TextareaHTMLAttributes } from "react";

import type { MentionSourceKind } from "@/api/mentions";
import { useMentionSuggestions, type MentionTarget } from "@/components/mentions/MentionField";
import { useExerciseTextSuggestions } from "@/hooks/useExerciseTextSuggestions";

type Props = Omit<TextareaHTMLAttributes<HTMLTextAreaElement>, "value" | "onChange"> & {
  value: string;
  onValueChange: (text: string) => void;
  organizationId?: string | null;
  /** Classes of the wrapper the suggestions are placed in. */
  wrapperClassName?: string;
  /** ADR-1040: also offers people to tag after `@`, remembering each pick. */
  mentions?: { kind: MentionSourceKind; addPick: MentionTarget["addPick"] };
};

/**
 * ADR-461: a note's textarea that offers exercise names inline, at the
 * caret, while the words just typed match one (`useExerciseTextSuggestions`).
 */
export function ExerciseSuggestingTextarea({
  value,
  onValueChange,
  organizationId,
  wrapperClassName,
  mentions,
  onKeyDown,
  onBlur,
  ...props
}: Props) {
  const ref = useRef<HTMLTextAreaElement>(null);
  const { textareaProps, menu } = useExerciseTextSuggestions(ref, value, onValueChange, { organizationId });
  const tagging = useMentionSuggestions(
    ref,
    { text: value, setText: onValueChange, addPick: mentions?.addPick ?? (() => undefined) },
    mentions?.kind ?? "journal_note",
    Boolean(mentions),
  );
  return (
    <div className={`relative ${wrapperClassName ?? ""}`}>
      <textarea
        {...props}
        {...textareaProps}
        ref={ref}
        value={value}
        onChange={(event) => {
          onValueChange(event.target.value);
          tagging.fieldProps.onChange(event);
        }}
        {...(tagging.open
          ? {
              "aria-controls": tagging.fieldProps["aria-controls"],
              "aria-expanded": true,
              "aria-activedescendant": tagging.fieldProps["aria-activedescendant"],
            }
          : {})}
        onSelect={(event) => {
          textareaProps.onSelect?.(event);
          tagging.fieldProps.onSelect(event);
        }}
        onKeyDown={(event) => {
          // The @-list, while open, takes the keys before the exercise names.
          if (tagging.open) tagging.fieldProps.onKeyDown(event);
          if (!event.defaultPrevented) textareaProps.onKeyDown?.(event);
          if (!event.defaultPrevented) onKeyDown?.(event);
        }}
        onBlur={(event) => {
          tagging.fieldProps.onBlur();
          textareaProps.onBlur?.(event);
          onBlur?.(event);
        }}
      />
      {menu}
      {tagging.menu}
    </div>
  );
}
