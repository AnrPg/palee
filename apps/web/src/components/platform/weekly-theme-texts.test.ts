import { describe, expect, it } from "vitest";

import { featFrom, mergeTexts } from "@/components/platform/weekly-theme-texts";

const template = { el: "Το πρώτο σου PR", en: "Your first PR", de: "Dein erster PR", ru: "Твой первый PR" };
const story = {
  en: "From 0 to {feat}, with notes in the Journal every week.",
  el: "Από 0 σε {feat}, με σημειώσεις στο Journal κάθε εβδομάδα.",
  ru: "С нуля до {feat}, с записями в дневнике каждую неделю.",
};

describe("weekly theme texts on save", () => {
  it("keeps a template's other locales while the text is the template's", () => {
    expect(mergeTexts(" Το πρώτο σου PR ", "Your first PR", template)).toEqual(template);
  });

  it("keeps them when only one of Greek or English was edited", () => {
    expect(mergeTexts("Το πρώτο σου PR!", "Your first PR", template)).toEqual({ ...template, el: "Το πρώτο σου PR!" });
  });

  it("drops them once both Greek and English were rewritten", () => {
    expect(mergeTexts("Κάτι άλλο", "Something else", template)).toEqual({ el: "Κάτι άλλο", en: "Something else" });
  });

  it("drops them when the field was emptied in one language and rewritten in the other", () => {
    expect(mergeTexts("", "Something else", template)).toEqual({ en: "Something else" });
  });

  it("saves only Greek and English without a source", () => {
    expect(mergeTexts("Γεια", "", null)).toEqual({ el: "Γεια" });
    expect(mergeTexts(" ", "", template)).toEqual({});
  });

  it("fills a story's {feat} into every other locale", () => {
    expect(
      mergeTexts(
        "Από 0 σε 10 pull-ups, με σημειώσεις στο Journal κάθε εβδομάδα.",
        "From 0 to 10 pull-ups, with notes in the Journal every week.",
        story,
      ),
    ).toEqual({
      el: "Από 0 σε 10 pull-ups, με σημειώσεις στο Journal κάθε εβδομάδα.",
      en: "From 0 to 10 pull-ups, with notes in the Journal every week.",
      ru: "С нуля до 10 pull-ups, с записями в дневнике каждую неделю.",
    });
  });

  it("takes the feat from Greek when the English no longer matches", () => {
    const saved = mergeTexts("Από 0 σε 5 muscle-ups, με σημειώσεις στο Journal κάθε εβδομάδα.", "Rewritten.", story);
    expect(saved.ru).toBe("С нуля до 5 muscle-ups, с записями в дневнике каждую неделю.");
  });

  it("drops a story's other locales when neither text matches the template", () => {
    expect(mergeTexts("Άλλη ιστορία", "Another story", story)).toEqual({ el: "Άλλη ιστορία", en: "Another story" });
  });

  it("reads the feat only when the rest of the template is unchanged", () => {
    expect(featFrom(story.en, "From 0 to 3 (strict) pull-ups, with notes in the Journal every week.")).toBe("3 (strict) pull-ups");
    expect(featFrom(story.en, story.en)).toBeNull();
    expect(featFrom(story.en, "From 0 to , with notes in the Journal every week.")).toBeNull();
    expect(featFrom("No placeholder", "No placeholder")).toBeNull();
  });
});
