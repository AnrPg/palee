type Translate = (key: string, values?: Record<string, string | number>) => string;

/**
 * Every event of the password reset security log (ADR-187, ADR-206,
 * ADR-1030), labelled in the `passwordResets` namespace. An event this
 * build does not know yet (a newer API) shows as it is.
 */
export const LOG_EVENTS = new Set([
  "requested",
  "claimed",
  "released",
  "link_issued",
  "completed",
  "rejected",
  "dismissed",
  "recovery_code_used",
  "link_emailed",
  "throttled",
  "taken_over",
  "archived",
  "reopened",
  "link_emailed_unverified",
]);

export function logEventLabel(event: string, t: Translate) {
  return LOG_EVENTS.has(event) ? t(`event_${event}`) : event;
}

/** ADR-1030: whom a take-over replaced, or whose link a new one replaced. */
export function logPreviousLabel(event: string, handle: string, t: Translate) {
  return event === "taken_over" ? t("logTookOverFrom", { handle }) : t("logReplacedLinkOf", { handle });
}
