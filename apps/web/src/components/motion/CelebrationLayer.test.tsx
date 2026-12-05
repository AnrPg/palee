import { act, render, screen } from "@testing-library/react";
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

describe("CelebrationLayer", () => {
  it("never takes a tap and is announced politely", () => {
    renderLayer();
    expect(screen.getByRole("status").getAttribute("aria-live")).toBe("polite");
    expect(document.querySelector("canvas")?.getAttribute("aria-hidden")).toBe("true");
  });

  it("shows the PR stamp with its label, then clears it", () => {
    vi.useFakeTimers();
    renderLayer();
    act(() => celebrate({ kind: "pr", label: "Back Squat 100 kg" }));
    expect(screen.getByRole("status").textContent).toContain("Back Squat 100 kg");
    expect(screen.getByRole("status").textContent).toContain(en.Ui.pr55af204);
    act(() => vi.advanceTimersByTime(2500));
    expect(screen.getByRole("status").textContent).toBe("");
  });

  it("shows the streak and the badge cards with their words", () => {
    renderLayer();
    act(() => celebrate({ kind: "streak", weeks: 7, label: "7 weeks in a row" }));
    expect(screen.getByRole("status").textContent).toContain("7 weeks in a row");
    act(() => celebrate({ kind: "badge", label: "10 workouts", symbol: "★" }));
    expect(screen.getByRole("status").textContent).toContain("10 workouts");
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
