import { render, screen } from "@testing-library/react";
import { NextIntlClientProvider } from "next-intl";
import { describe, expect, it } from "vitest";

import en from "../../../../messages/en.json";

import { GreetingCard, firstQuoteToday, quoteWords } from "./GreetingCard";

const QUOTE = {
  body: "Strength does not come from what you can do. It comes from overcoming the things you once thought you couldn't.",
  author: "Rikki Rogers",
};

function renderCard(quote: typeof QUOTE | null) {
  return render(
    <NextIntlClientProvider locale="en" messages={en}>
      <GreetingCard nickname="Maria" quote={quote as never} />
    </NextIntlClientProvider>,
  );
}

describe("GreetingCard quote («Αφίσα», ANR 2026-12-05)", () => {
  it("always shows the whole quote, its author and the tag", () => {
    renderCard(QUOTE);
    const card = screen.getByTestId("quote-of-the-day");
    expect(card.textContent).toContain(QUOTE.body);
    expect(card.textContent).toContain(QUOTE.author);
    expect(card.textContent).toContain(en.Ui.quoteOfTheDayTag);
    // The dark card in every theme.
    expect(card.getAttribute("data-surface")).toBe("deep");
  });

  it("paints the first two words in Spark", () => {
    renderCard(QUOTE);
    const keys = screen.getByTestId("quote-of-the-day").querySelectorAll(".quote-poster-key");
    expect([...keys].map((key) => key.textContent)).toEqual(["Strength", "does"]);
  });

  it("falls back to the house line without a quote", () => {
    renderCard(null);
    expect(screen.getByTestId("quote-of-the-day").textContent).toContain(en.Ui.yourTrainingIsInMotioncfd94f0);
  });

  it("splits words on any whitespace", () => {
    expect(quoteWords("  one\ttwo\nthree ")).toEqual(["one", "two", "three"]);
  });

  it("reveals the words once a day per device", () => {
    const map = new Map<string, string>();
    const store = { getItem: (k: string) => map.get(k) ?? null, setItem: (k: string, v: string) => void map.set(k, v) };
    expect(firstQuoteToday(store, "2026-12-5")).toBe(true);
    expect(firstQuoteToday(store, "2026-12-5")).toBe(false);
    expect(firstQuoteToday(store, "2026-12-6")).toBe(true);
    expect(firstQuoteToday(null, "2026-12-6")).toBe(false);
  });
});
