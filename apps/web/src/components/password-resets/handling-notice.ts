import type { PasswordResetRequest } from "@/api/password-resets";
import { personName } from "@/components/password-resets/request-labels";

type Translate = (key: string, values?: Record<string, string | number>) => string;

/**
 * ADR-1030: what another handler did with a request, in plain sentences, for
 * someone who opens it while it is not theirs: who holds it, since when, what
 * they did (opened it, sent a link, sent a new link that replaced someone's,
 * took it over from someone), whether a link is still out, and that the
 * viewer can take it over. Pure, so every case is tested without a browser.
 *
 * `time` and `expires` turn an ISO time into words ("5 minutes ago", "in 23
 * hours" / "4 Dec, 18:30").
 */
export function handlingNotice({
  request,
  viewerId,
  t,
  time,
  expires,
}: {
  request: Pick<PasswordResetRequest, "handling" | "claimed_by">;
  viewerId: string | null | undefined;
  t: Translate;
  time: (iso: string) => string;
  expires: (iso: string) => string;
}): string[] {
  const handling = request.handling;
  if (!handling) return [];

  const name = personName(handling.by ?? request.claimed_by, t);
  const at = handling.at ? time(handling.at) : "";
  const until = handling.link_expires_at ? expires(handling.link_expires_at) : "";
  const previous = handling.previous ?? null;
  const previousIsViewer = Boolean(viewerId && previous?.user_id === viewerId);
  const previousIsHolder = Boolean(previous && handling.by && previous.user_id === handling.by.user_id);
  const lines: string[] = [];

  switch (handling.stage) {
    case "opened":
      lines.push(t("handlingOpened", { name, time: at }));
      break;
    case "link_sent":
      lines.push(t("handlingLinkSent", { name, time: at, expires: until }));
      break;
    case "link_regenerated":
      lines.push(
        previousIsViewer
          ? t("handlingLinkRegeneratedYours", { name, time: at, expires: until })
          : previous && !previousIsHolder
            ? t("handlingLinkRegenerated", { name, time: at, expires: until, previous: personName(previous, t) })
            : t("handlingLinkRegeneratedOwn", { name, time: at, expires: until }),
      );
      break;
    case "taken_over": {
      lines.push(
        previousIsViewer
          ? t("handlingTakenOverFromYou", { name, time: at })
          : t("handlingTakenOver", { name, time: at, previous: personName(previous, t) }),
      );
      const issuer = handling.link_issued_by ?? null;
      if (issuer && until) {
        lines.push(
          viewerId && issuer.user_id === viewerId
            ? t("handlingLinkStillWorksYours", { expires: until })
            : t("handlingLinkStillWorks", { issuer: personName(issuer, t), expires: until }),
        );
      } else {
        lines.push(t("handlingNoLinkYet"));
      }
      break;
    }
  }

  lines.push(t("handlingTakeOverHint"));
  return lines;
}
