import type { PasswordResetRequest } from "@/api/password-resets";

type Translate = (key: string, values?: Record<string, string | number>) => string;

/** Who the request came through: the boxes by name, "Your client", "Palee". */
export function sourceLabels(request: Pick<PasswordResetRequest, "sources" | "organizations">, t: Translate) {
  const labels: string[] = [];
  if (request.sources.includes("box")) labels.push(...request.organizations);
  if (request.sources.includes("coach")) labels.push(t("sourceCoach"));
  if (request.sources.includes("vendor")) labels.push(t("sourceVendor"));
  return Array.from(new Set(labels.filter(Boolean)));
}

type Named = { display_name?: string | null; handle?: string | null } | null | undefined;

/** A handler's name as people see it: display name, else @handle, else "someone else". */
export function personName(person: Named, t: Translate) {
  return person?.display_name || (person?.handle ? `@${person.handle}` : t("someone"));
}

export function claimerName(request: Pick<PasswordResetRequest, "claimed_by">, t: Translate) {
  return personName(request.claimed_by, t);
}

/** ADR-1030: any handler may take over a request someone else holds; the API says when. */
export function canTakeOver(request: Pick<PasswordResetRequest, "can_take_over">) {
  return request.can_take_over;
}
