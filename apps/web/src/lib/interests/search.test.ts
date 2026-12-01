import { describe, expect, it } from "vitest";

import { DISCIPLINE_NAMES, GROUP_NAMES } from "./discipline-names";
import { SEARCH_WORDS } from "./search-words";
import { buildSearchIndex, foldText, oneEditAway, searchDisciplines } from "./search";

const GROUP_OF: Record<string, string> = {
  swimming: "aquatic",
  running: "endurance",
  boxing: "combat",
  dance: "dance",
  latin_dance: "dance",
  ballet: "dance",
  dance_fitness: "dance",
  bjj_grappling: "combat",
  strength: "strength",
  olympic_lifting: "strength",
  yoga: "mind_body",
};

const index = buildSearchIndex(
  Object.keys(DISCIPLINE_NAMES).map((key) => ({
    key,
    label: DISCIPLINE_NAMES[key]![0]!,
    names: [...DISCIPLINE_NAMES[key]!, ...(SEARCH_WORDS[key] ?? [])],
    groupNames: GROUP_NAMES[GROUP_OF[key] ?? ""] ?? [],
  })),
);

describe("«Τι κάνεις» search (ADR-950)", () => {
  it("folds accents, tonos, case and final sigma", () => {
    expect(foldText("  Χορός ")).toBe("χοροσ");
    expect(foldText("Άρση Βαρών")).toBe("αρση βαρων");
  });

  it("finds a discipline in any app language", () => {
    expect(searchDisciplines(index, "natation")[0]).toBe("swimming");
    expect(searchDisciplines(index, "Laufen")[0]).toBe("running");
    expect(searchDisciplines(index, "бокс")).toContain("boxing");
    expect(searchDisciplines(index, "πυγμαχια")[0]).toBe("boxing");
  });

  it("finds by the words people use", () => {
    expect(searchDisciplines(index, "zumba")[0]).toBe("dance_fitness");
    expect(searchDisciplines(index, "jiu")[0]).toBe("bjj_grappling");
    expect(searchDisciplines(index, "βαρη")).toEqual(expect.arrayContaining(["strength", "olympic_lifting"]));
  });

  it("forgives one wrong letter", () => {
    expect(searchDisciplines(index, "pilatez")).toContain("pilates");
    expect(oneEditAway("yoga", "yogaa")).toBe(true);
    expect(oneEditAway("yoga", "ygoaa")).toBe(false);
  });

  it("a group's name finds its disciplines", () => {
    expect(searchDisciplines(index, "χορο", 20)).toEqual(expect.arrayContaining(["ballet", "latin_dance"]));
  });

  it("finds nothing for a name the list lacks", () => {
    expect(searchDisciplines(index, "padel")).toEqual([]);
    expect(searchDisciplines(index, "   ")).toEqual([]);
  });
});
