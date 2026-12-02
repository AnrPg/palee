import { fireEvent, render, screen } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import { describe, expect, it, vi } from "vitest";

import en from "../../../messages/en.json";

import { TrainingHistory } from "./TrainingHistory";

function renderHistory(presentation: "inline" | "sheet") {
  const fetchPage = vi.fn().mockResolvedValue({ entries: [], total: 0, next_offset: null });
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <NextIntlClientProvider locale="en" messages={en}>
        <TrainingHistory queryKey={["history-test", presentation]} fetchPage={fetchPage} defaultKind="workouts" presentation={presentation} />
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
  return fetchPage;
}

describe("TrainingHistory", () => {
  it("as a sheet: a compact row that opens the history in its own scrolling dialog (ANR 2026-12-02)", async () => {
    const fetchPage = renderHistory("sheet");
    expect(fetchPage).not.toHaveBeenCalled();
    fireEvent.click(screen.getByTestId("training-history-open"));
    const sheet = await screen.findByRole("dialog");
    expect(sheet).toHaveAttribute("data-testid", "training-history-sheet");
    expect(await screen.findByRole("tab", { selected: true })).toBeInTheDocument();
    expect(fetchPage).toHaveBeenCalledWith("workouts", 0);
  });

  it("inline (staff profile): an accordion that opens in place", () => {
    renderHistory("inline");
    const toggle = screen.getByRole("button", { expanded: false });
    fireEvent.click(toggle);
    expect(toggle).toHaveAttribute("aria-expanded", "true");
    expect(screen.queryByRole("dialog")).toBeNull();
  });
});
