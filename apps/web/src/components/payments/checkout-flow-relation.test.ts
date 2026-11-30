import { describe, expect, it } from "vitest";

import { offersBothRelations, packagesForRelation } from "./checkout-flow";

const classes = { id: "classes", relation_grants: ["member" as const] };
const online = { id: "online", relation_grants: ["athlete" as const] };
const combo = { id: "combo", relation_grants: ["member" as const, "athlete" as const] };
const credit = { id: "credit", relation_grants: null };
const empty = { id: "empty", relation_grants: [] };

describe("relation packages (ADR-871)", () => {
  it("offers both relations only when packages grant both", () => {
    expect(offersBothRelations([classes, online])).toBe(true);
    expect(offersBothRelations([combo])).toBe(true);
    expect(offersBothRelations([classes, credit])).toBe(false);
    expect(offersBothRelations([online])).toBe(false);
    expect(offersBothRelations([])).toBe(false);
  });

  it("keeps all packages for both or no choice", () => {
    const all = [classes, online, combo, credit];
    expect(packagesForRelation(all, null)).toEqual(all);
    expect(packagesForRelation(all, "both")).toEqual(all);
  });

  it("filters by the chosen relation, keeping packages that grant neither", () => {
    const all = [classes, online, combo, credit, empty];
    expect(packagesForRelation(all, "member").map((p) => p.id)).toEqual(["classes", "combo", "credit", "empty"]);
    expect(packagesForRelation(all, "athlete").map((p) => p.id)).toEqual(["online", "combo", "credit", "empty"]);
  });
});
