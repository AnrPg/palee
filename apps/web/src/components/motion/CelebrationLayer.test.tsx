import { act, render } from "@testing-library/react";
import { NextIntlClientProvider } from "next-intl";
import { afterEach, describe, expect, it, vi } from "vitest";

import en from "../../../messages/en.json";
import { celebrate } from "@/lib/motion/celebrations";

import { CelebrationLayer } from "./CelebrationLayer";

function renderLayer() {
  return render(
    <NextIntlClientProvider locale="en" messages={en}>
      <CelebrationLayer />
    </NextIntlClientProvider>,
  );
}

afterEach(() => vi.useRealTimers());

// The stage is a live region without role="status": pages keep their own
// status messages as the only role="status" on screen.
function stage(): HTMLElement {
  const element = document.querySelector<HTMLElement>(".celebration-stage");
  if (!element) throw new Error("celebration stage missing");
  return element;
}

describe("CelebrationLayer", () => {
  it("never takes a tap and is announced politely", () => {
    renderLayer();
    expect(stage().getAttribute("aria-live")).toBe("polite");
    expect(stage().hasAttribute("role")).toBe(false);
    expect(document.querySelector("canvas")?.getAttribute("aria-hidden")).toBe("true");
  });

  it("shows the PR stamp with its label, then clears it", () => {
    vi.useFakeTimers();
    renderLayer();
    act(() => celebrate({ kind: "pr", label: "Back Squat 100 kg" }));
    expect(stage().textContent).toContain("Back Squat 100 kg");
    expect(stage().textContent).toContain(en.Ui.pr55af204);
    act(() => vi.advanceTimersByTime(2500));
    expect(stage().textContent).toBe("");
  });

  it("shows the streak and the badge cards with their words", () => {
    renderLayer();
    act(() => celebrate({ kind: "streak", weeks: 7, label: "7 weeks in a row" }));
    expect(stage().textContent).toContain("7 weeks in a row");
    act(() => celebrate({ kind: "badge", label: "10 workouts", symbol: "★" }));
    expect(stage().textContent).toContain("10 workouts");
  });

  it("draws no particles without motion (no canvas work in jsdom)", () => {
    renderLayer();
    const getContext = vi.spyOn(HTMLCanvasElement.prototype, "getContext");
    act(() => celebrate({ kind: "booking" }));
    act(() => celebrate({ kind: "weeklyGoal" }));
    expect(getContext).not.toHaveBeenCalled();
    getContext.mockRestore();
  });

  it("stops listening once unmounted", () => {
    const { unmount } = renderLayer();
    unmount();
    expect(() => celebrate({ kind: "pr" })).not.toThrow();
  });
});
