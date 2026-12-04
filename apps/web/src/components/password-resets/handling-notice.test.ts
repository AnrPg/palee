import { describe, expect, it } from "vitest";

import type { PasswordResetRequest } from "@/api/password-resets";
import { handlingNotice } from "@/components/password-resets/handling-notice";
import { logEventLabel, logPreviousLabel } from "@/components/password-resets/log-labels";

const t = (key: string, values?: Record<string, string | number>) =>
  values ? `${key}(${Object.entries(values).map(([k, v]) => `${k}=${v}`).join(",")})` : key;

const anna = { user_id: "u-anna", handle: "anna", display_name: "Anna" };
const bob = { user_id: "u-bob", handle: "bob", display_name: "Bob" };
const me = { user_id: "u-me", handle: "me", display_name: "Me" };

function notice(handling: PasswordResetRequest["handling"], viewerId = "u-viewer") {
  return handlingNotice({
    request: { handling, claimed_by: handling?.by ?? null },
    viewerId,
    t,
    time: (iso) => `ago(${iso})`,
    expires: (iso) => `at(${iso})`,
  });
}

describe("handlingNotice (ADR-1030)", () => {
  it("says nothing when nobody holds the request", () => {
    expect(notice(null)).toEqual([]);
  });

  it("opened: who opened it and when, then how to take over", () => {
    expect(notice({ stage: "opened", by: anna, at: "T1" })).toEqual([
      "handlingOpened(name=Anna,time=ago(T1))",
      "handlingTakeOverHint",
    ]);
  });

  it("link sent: who sent it, when, until when it works", () => {
    expect(notice({ stage: "link_sent", by: anna, at: "T1", link_issued_by: anna, link_expires_at: "E" })[0]).toBe(
      "handlingLinkSent(name=Anna,time=ago(T1),expires=at(E))",
    );
  });

  it("regenerated: names whose link was replaced, and speaks to the viewer when it was theirs", () => {
    const base = { stage: "link_regenerated" as const, by: anna, at: "T1", link_issued_by: anna, link_expires_at: "E" };
    expect(notice({ ...base, previous: bob })[0]).toBe(
      "handlingLinkRegenerated(name=Anna,time=ago(T1),expires=at(E),previous=Bob)",
    );
    expect(notice({ ...base, previous: me }, "u-me")[0]).toBe("handlingLinkRegeneratedYours(name=Anna,time=ago(T1),expires=at(E))");
    expect(notice({ ...base, previous: anna })[0]).toBe("handlingLinkRegeneratedOwn(name=Anna,time=ago(T1),expires=at(E))");
  });

  it("taken over: from whom, and whether a link is still out", () => {
    expect(notice({ stage: "taken_over", by: anna, at: "T1", previous: bob })).toEqual([
      "handlingTakenOver(name=Anna,time=ago(T1),previous=Bob)",
      "handlingNoLinkYet",
      "handlingTakeOverHint",
    ]);

    expect(
      notice({ stage: "taken_over", by: anna, at: "T1", previous: me, link_issued_by: me, link_expires_at: "E" }, "u-me"),
    ).toEqual([
      "handlingTakenOverFromYou(name=Anna,time=ago(T1))",
      "handlingLinkStillWorksYours(expires=at(E))",
      "handlingTakeOverHint",
    ]);

    expect(
      notice({ stage: "taken_over", by: anna, at: "T1", previous: bob, link_issued_by: bob, link_expires_at: "E" })[1],
    ).toBe("handlingLinkStillWorks(issuer=Bob,expires=at(E))");
  });
});

describe("log labels", () => {
  it("labels every event it knows and shows an unknown one as it is", () => {
    for (const event of ["taken_over", "archived", "reopened", "link_emailed_unverified", "link_emailed", "throttled"]) {
      expect(logEventLabel(event, t)).toBe(`event_${event}`);
    }
    expect(logEventLabel("from_the_future", t)).toBe("from_the_future");
  });

  it("names whom a take-over replaced, or whose link a new one replaced", () => {
    expect(logPreviousLabel("taken_over", "bob", t)).toBe("logTookOverFrom(handle=bob)");
    expect(logPreviousLabel("link_issued", "bob", t)).toBe("logReplacedLinkOf(handle=bob)");
  });
});
