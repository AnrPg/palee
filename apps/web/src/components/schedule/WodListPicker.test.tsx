import { fireEvent, render, screen, within } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { useState, type ReactNode } from "react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { WodListPicker } from "./WodListPicker";

const fetchSuggestedWorkoutChoices = vi.fn();

vi.mock("next-intl", () => ({
  useTranslations: () => (key: string, values?: Record<string, string | number>) =>
    values ? `${key}:${Object.values(values).join(",")}` : key,
  useLocale: () => "en",
}));
vi.mock("@/i18n/ui", () => ({ useUiTranslations: () => (key: string) => key }));
vi.mock("@/api/workout-choices", () => ({
  searchWorkoutChoices: vi.fn(async () => ({ workouts: [], has_more: false })),
  fetchSuggestedWorkoutChoices: (...args: unknown[]) => fetchSuggestedWorkoutChoices(...args),
}));
vi.mock("@/api/workouts", () => ({
  WOD_ASSISTANT_AVAILABILITY_KEY: ["authoring-settings"],
  fetchWorkoutAuthoringSettings: vi.fn(async () => ({ wod_assistant_enabled: false })),
  fetchAdminWorkout: vi.fn(async (_token: string, id: string) => ({ id, title: `Workout ${id}`, type: "strength" })),
  listWorkoutFolders: vi.fn(async () => []),
}));

const choice = (id: string, title: string) => ({ id, title, type: "crossfit", icon: null });

function Harness({ initial, onChange }: { initial: string[]; onChange: (ids: string[]) => void }) {
  const [values, setValues] = useState(initial);
  return (
    <WodListPicker
      label="WOD"
      token="tok"
      values={values}
      onChange={(next) => {
        setValues(next);
        onChange(next);
      }}
      onCreateNew={vi.fn()}
      date="2026-11-30"
    />
  );
}

function renderList(initial: string[]) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  const wrapper = ({ children }: { children: ReactNode }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>;
  const onChange = vi.fn();
  render(<Harness initial={initial} onChange={onChange} />, { wrapper });
  return { onChange };
}

describe("WodListPicker (ADR-847)", () => {
  beforeEach(() => {
    fetchSuggestedWorkoutChoices.mockReset();
    fetchSuggestedWorkoutChoices.mockResolvedValue({ date: "2026-11-30", same_day: [choice("w9", "Murph")], recent: [], newest: [] });
  });

  it("without a WOD shows the one field it always had, and no «+ WOD»", () => {
    renderList([]);
    expect(screen.getAllByTestId("wod-list-item")).toHaveLength(1);
    expect(screen.queryByTestId("wod-list-add-more")).not.toBeInTheDocument();
  });

  it("«+ WOD» adds a second WOD after the first", async () => {
    const { onChange } = renderList(["w1"]);
    fireEvent.click(screen.getByTestId("wod-list-add-more"));
    const rows = screen.getAllByTestId("wod-list-item");
    expect(rows).toHaveLength(2);
    // The day's WOD is one tap away in the new, empty picker.
    fireEvent.click(await within(rows[1]!).findByRole("button", { name: "wodPickerUse:Murph" }));
    expect(onChange).toHaveBeenLastCalledWith(["w1", "w9"]);
    expect(screen.getAllByTestId("wod-list-item")).toHaveLength(2);
    expect(screen.getByTestId("wod-list-add-more")).toBeInTheDocument();
  });

  it("moves and removes WODs", () => {
    const { onChange } = renderList(["w1", "w2"]);
    const rows = screen.getAllByTestId("wod-list-item");
    fireEvent.click(within(rows[1]!).getByRole("button", { name: "moveEarlier" }));
    expect(onChange).toHaveBeenLastCalledWith(["w2", "w1"]);
    fireEvent.click(within(screen.getAllByTestId("wod-list-item")[0]!).getByRole("button", { name: "wodPickerClear" }));
    expect(onChange).toHaveBeenLastCalledWith(["w1"]);
  });

  it("a WOD already in the list is not added twice", async () => {
    const { onChange } = renderList(["w9"]);
    fireEvent.click(screen.getByTestId("wod-list-add-more"));
    // Only an empty picker offers the day's WOD.
    const rows = screen.getAllByTestId("wod-list-item");
    fireEvent.click(await within(rows[1]!).findByRole("button", { name: "wodPickerUse:Murph" }));
    expect(onChange).toHaveBeenLastCalledWith(["w9"]);
  });
});
