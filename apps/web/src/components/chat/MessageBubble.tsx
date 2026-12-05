

import {useUiTranslations} from "@/i18n/ui";
import type { ChatMessage, MessageTopic } from "@/api/messaging";
import { TOPIC_KEYS } from "./message-topics";
import { OutboxFailureControls } from "@/components/outbox/OutboxFailureControls";
import type { DisplayChatMessage } from "@/lib/offline-message-outbox";
import { formatClock } from "@/lib/clock";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { MentionText } from "@/components/mentions/MentionText";
import type { MentionInfo } from "@/lib/mentions";
import type { MessageAttachment } from "@/api/conversations";
import { MessageAttachmentsView } from "@/components/messages/MessageAttachmentsView";
import { dayKey } from "@/lib/message-search";

interface MessageBubbleProps {
  message: ChatMessage | DisplayChatMessage;
  isOwnMessage: boolean;
  senderNickname?: string;
  /** Re-enqueue a failed message with its original operation id (ADR-120). */
  onRetry?: (operationId: string) => void | Promise<void>;
  /** Drop a failed message from the device outbox after confirmation. */
  onDiscard?: (operationId: string) => void | Promise<void>;
  /** ADR-1090: the author stops their live location. */
  onStopLive?: (messageId: string) => void;
  /** ADR-1090: a search result just jumped here. */
  flash?: boolean;
}

export function MessageBubble({
  message,
  isOwnMessage,
  senderNickname,
  onRetry,
  onDiscard,
  onStopLive,
  flash = false,
}: MessageBubbleProps) {
  const i18n = useUiTranslations();
  const uiLocale = useUiLocale();
  // ADR-140 §6: a coaching message and a message from the box are marked;
  // chat is not, unless the person wrote to the box about a topic (ADR-282).
  const topic = "topic" in message ? message.topic : null;
  const topicLabel = topic && topic in TOPIC_KEYS ? i18n(TOPIC_KEYS[topic as MessageTopic]) : null;
  const kindLabel =
    message.message_type === "coaching_message"
      ? i18n("msgKindCoaching")
      : message.message_type === "box_message"
        ? [i18n("msgKindBox"), topicLabel].filter(Boolean).join(" · ")
        : topicLabel;
  const failedOperationId =
    "delivery_status" in message && message.delivery_status === "failed"
      ? (message.client_operation_id ?? null)
      : null;
  const time = formatClock(new Date(message.inserted_at), uiLocale, {
    hour: "2-digit",
    minute: "2-digit",
  });

  const attachments = (message as { attachments?: MessageAttachment[] | null }).attachments ?? [];
  const attachmentsStatus = (message as { attachments_status?: string | null }).attachments_status ?? null;
  const pending = message.id.startsWith("pending:");

  return (
    <div
      data-side={isOwnMessage ? "own" : "other"}
      data-message-id={pending ? undefined : message.id}
      data-day={dayKey(message.inserted_at)}
      className={"flex flex-col gap-0.5 max-w-[78%] rounded-2xl " + (isOwnMessage ? "self-end items-end" : "self-start items-start")}
      style={flash ? { boxShadow: "0 0 0 3px var(--primary)" } : undefined}
    >
      {senderNickname && !isOwnMessage && (
        <span className="text-[10px] font-medium px-1" style={{ color: "var(--muted)" }}>
          {senderNickname}
        </span>
      )}
      <MessageAttachmentsView
        attachments={attachments}
        status={attachmentsStatus}
        author={senderNickname ?? ""}
        mine={isOwnMessage && !pending}
        onStopLive={onStopLive ? () => onStopLive(message.id) : undefined}
      />
      {message.body || kindLabel ? (
      <div
        className="whitespace-pre-wrap break-words rounded-2xl px-3 py-2 text-sm leading-relaxed [overflow-wrap:anywhere]"
        data-user-text
        style={
          isOwnMessage
            ? { background: "var(--primary)", color: "var(--primary-contrast)" }
            : { background: "var(--card)", color: "var(--text-soft)", border: "1px solid var(--border-strong)" }
        }
      >
        {kindLabel && (
          <span
            className="block text-[10px] font-semibold uppercase tracking-widest mb-1"
            style={{ color: isOwnMessage ? "var(--primary-contrast)" : "var(--primary-strong)" }}
          >
            {kindLabel}
          </span>
        )}
        <MentionText text={message.body} mentions={(message as { mentions?: MentionInfo[] }).mentions} />
      </div>
      ) : null}
      <span className="text-[10px] px-1" style={{ color: "var(--dim)" }}>
        {time}
        {"delivery_status" in message && message.delivery_status === "pending"
          ? ` · ${i18n("sendingcf76551")}`
          : ""}
        {"delivery_status" in message && message.delivery_status === "failed"
          ? ` · ${i18n("messageCouldNotBeSent7aa3b0a")}`
          : ""}
      </span>
      {isOwnMessage && failedOperationId && onRetry && onDiscard ? (
        <div className="px-1" role="status">
          <OutboxFailureControls
            align="end"
            failure={"delivery_failure" in message ? message.delivery_failure : undefined}
            confirmKey="outboxDiscardMessageConfirm"
            onRetry={() => onRetry(failedOperationId)}
            onDiscard={() => onDiscard(failedOperationId)}
          />
        </div>
      ) : null}
    </div>
  );
}
