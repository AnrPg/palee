import { describe, expect, it } from "vitest";

import { BOX_RELATIONS, booksClasses, dropsClasses, relationOfRoles } from "@/api/box-relations";

describe("box relations (ADR-871)", () => {
  it("lists the three relations in order", () => {
    expect(BOX_RELATIONS).toEqual(["member", "athlete", "both"]);
  });

  it("books classes for «Μέλος box» and both, not for «Online αθλητής»", () => {
    expect(booksClasses("member")).toBe(true);
    expect(booksClasses("both")).toBe(true);
    expect(booksClasses("athlete")).toBe(false);
    expect(booksClasses(null)).toBe(false);
    expect(booksClasses(undefined)).toBe(false);
  });

  it("reads the relation from a set of roles", () => {
    expect(relationOfRoles(["member"])).toBe("member");
    expect(relationOfRoles(["athlete"])).toBe("athlete");
    expect(relationOfRoles(["athlete", "member"])).toBe("both");
    expect(relationOfRoles(["coach", "member"])).toBe("member");
    expect(relationOfRoles(["coach"])).toBeNull();
    expect(relationOfRoles([])).toBeNull();
  });

  it("drops classes only when leaving them", () => {
    expect(dropsClasses("member", "athlete")).toBe(true);
    expect(dropsClasses("both", "athlete")).toBe(true);
    expect(dropsClasses("member", "both")).toBe(false);
    expect(dropsClasses("athlete", "member")).toBe(false);
    expect(dropsClasses("athlete", "athlete")).toBe(false);
    expect(dropsClasses(null, "athlete")).toBe(false);
  });
});
