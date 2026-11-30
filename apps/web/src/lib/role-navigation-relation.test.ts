import { describe, expect, it } from "vitest";

import { onlineOnly, providerTabLabelKey } from "@/lib/role-navigation";

describe("onlineOnly (ADR-871)", () => {
  it("is true for an athlete without member or staff roles", () => {
    expect(onlineOnly({ role: "athlete" })).toBe(true);
    expect(onlineOnly({ role: "member", roles: ["athlete"] })).toBe(true);
  });

  it("is false for members, both, staff and nobody", () => {
    expect(onlineOnly({ role: "member" })).toBe(false);
    expect(onlineOnly({ role: "athlete", roles: ["athlete", "member"] })).toBe(false);
    expect(onlineOnly({ role: "athlete", roles: ["athlete", "coach"] })).toBe(false);
    expect(onlineOnly(null)).toBe(false);
    expect(onlineOnly(undefined)).toBe(false);
  });
});

describe("providerTabLabelKey (ADR-871)", () => {
  it("says «Coach» at an independent coach", () => {
    expect(providerTabLabelKey({ role: "member", organization: { provider_kind: "coach" } })).toBe("coachTab");
  });

  it("says «Coach» for a box's online athlete", () => {
    expect(providerTabLabelKey({ role: "athlete", organization: { provider_kind: "box" } })).toBe("coachTab");
  });

  it("says «Box» otherwise", () => {
    expect(providerTabLabelKey({ role: "member", organization: { provider_kind: "box" } })).toBe("box");
    expect(providerTabLabelKey({ role: "athlete", roles: ["athlete", "member"], organization: null })).toBe("box");
    expect(providerTabLabelKey({ role: "coach" })).toBe("box");
    expect(providerTabLabelKey(null)).toBe("box");
  });
});
