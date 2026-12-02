import { fireEvent, render, screen, within } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import en from "../../../messages/en.json";

import { DEFAULT_FILTER, type AroundFilter } from "./around";
import { AroundFilterButton, AroundFilterSummary } from "./AroundFilters";

const state = vi.hoisted(() => ({
  filter: null as unknown as AroundFilter,
  setFilter: vi.fn(),
  mine: [] as string[],
  trains: null as boolean | null,
  saved: [] as Array<{ id: string; name: string; params: unknown; alert: boolean }>,
}));

vi.mock("./use-around", () => ({
  useAround: () => ({ filter: state.filter, setFilter: state.setFilter, saved: state.saved }),
  useAroundArea: () => ({ data: [], isPending: false }),
  useNeighbourhoodSearch: () => ({ data: [] }),
  useResolvePlace: () => ({ mutate: vi.fn(), isPending: false, error: null }),
  useSavedFilterActions: () => ({ save: {}, alert: {}, rename: {}, remove: {} }),
}));

vi.mock("@/components/interests/InterestsEditor", () => ({
  useMyDisciplineKeys: () => state.mine,
}));

vi.mock("@/components/session-provider", () => ({
  useSession: () => ({ currentUser: { id: "u1", trains_with_palee: state.trains } }),
}));

vi.mock("@/api/public-profile", () => ({
  getBoxVocabulary: () => new Promise(() => {}),
}));

function renderRow(ui: React.ReactNode) {
  return render(
    <QueryClientProvider client={new QueryClient()}>
      <NextIntlClientProvider locale="en" messages={en}>
        {ui}
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
}

beforeEach(() => {
  state.filter = DEFAULT_FILTER;
  state.setFilter = vi.fn();
  state.mine = [];
  state.trains = null;
  state.saved = [];
});

afterEach(() => vi.restoreAllMocks());

describe("AroundFilterButton", () => {
  it("is one funnel with no chip tokens, counting what narrows the search", () => {
    state.mine = ["hyrox"];
    renderRow(<AroundFilterButton resultCount={3} />);
    expect(screen.getAllByRole("button").map((button) => button.getAttribute("aria-label"))).toEqual(["Filters"]);
    expect(screen.queryByRole("button", { name: "My sports" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Free" })).toBeNull();
    expect(screen.queryByText(/km/)).toBeNull();
  });

  it("counts every facet in its badge", () => {
    state.filter = { ...DEFAULT_FILTER, radius_km: 10, cost: ["trial"], kinds: [...DEFAULT_FILTER.kinds, "posts"], disciplines: ["yoga"] };
    renderRow(<AroundFilterButton resultCount={3} />);
    expect(screen.getByRole("button", { name: "Filters (4)" })).toBeTruthy();
  });

  it("offers My sports first in Sport, only to someone who trains and has interests (ADR-183, ADR-463)", () => {
    state.mine = ["hyrox", "yoga"];
    const { unmount } = renderRow(<AroundFilterButton resultCount={3} />);
    fireEvent.click(screen.getByRole("button", { name: "Filters" }));
    const mine = screen.getByRole("button", { name: "My sports" });
    const sport = screen.getByRole("group", { name: en.Around.sectionDiscipline });
    expect(mine.compareDocumentPosition(sport) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    fireEvent.click(mine);
    expect(state.setFilter).toHaveBeenCalledWith({ ...DEFAULT_FILTER, disciplines: ["hyrox", "yoga"] });
    unmount();

    state.trains = false;
    renderRow(<AroundFilterButton resultCount={3} />);
    fireEvent.click(screen.getByRole("button", { name: "Filters" }));
    expect(screen.queryByRole("button", { name: "My sports" })).toBeNull();
  });

  it("puts When and Cost before Where in the sheet, and keeps every option there", () => {
    state.saved = [{ id: "s1", name: "Weekend near home", params: { v: 1, when: "weekend" }, alert: false }];
    renderRow(<AroundFilterButton resultCount={3} />);
    expect(screen.queryByRole("button", { name: "Weekend near home" })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Filters" }));
    expect(screen.getByRole("group", { name: en.Around.sectionSaved })).toBeTruthy();
    expect(screen.getByRole("button", { name: "Weekend near home" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "Trial" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "Posts" })).toBeTruthy();
    const today = screen.getByRole("button", { name: en.Around.when_today });
    const free = screen.getByRole("button", { name: "Free" });
    const radius = screen.getByRole("slider", { name: en.Around.radius });
    expect(today.compareDocumentPosition(free) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(free.compareDocumentPosition(radius) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it("puts date pickers above the When shortcuts and a price range above the Cost shortcuts", () => {
    state.filter = { ...DEFAULT_FILTER, when: "range", date_from: "2030-05-02", date_to: "2030-05-04" };
    renderRow(<AroundFilterButton resultCount={3} />);
    fireEvent.click(screen.getByRole("button", { name: "Filters (1)" }));

    const dates = screen.getByRole("group", { name: en.Around.dates });
    const from = within(dates).getByRole("button", { name: en.Around.dateFrom });
    expect(from.getAttribute("data-value")).toBe("2030-05-02");
    expect(within(dates).getByRole("button", { name: en.Around.dateTo }).getAttribute("data-value")).toBe("2030-05-04");
    const today = screen.getByRole("button", { name: en.Around.when_today });
    expect(dates.compareDocumentPosition(today) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();

    const lowest = screen.getByRole("slider", { name: en.Around.priceFrom });
    const free = screen.getByRole("button", { name: "Free" });
    expect(lowest.compareDocumentPosition(free) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    fireEvent.change(lowest, { target: { value: "500" } });
    expect(state.setFilter).toHaveBeenLastCalledWith({ ...state.filter, min_price_cents: 500, max_price_cents: null });
  });

  it("makes Free and Up to €15 shortcuts that replace each other", () => {
    state.filter = { ...DEFAULT_FILTER, cost: ["free"] };
    renderRow(<AroundFilterButton resultCount={3} />);
    fireEvent.click(screen.getByRole("button", { name: "Filters (1)" }));
    fireEvent.click(screen.getByRole("button", { name: "Up to €15" }));
    expect(state.setFilter).toHaveBeenLastCalledWith({ ...DEFAULT_FILTER, max_price_cents: 1500 });
  });
});

describe("AroundFilterSummary", () => {
  it("says nothing while nothing narrows the search, the radius included", () => {
    state.filter = { ...DEFAULT_FILTER, radius_km: 10 };
    const { container } = renderRow(<AroundFilterSummary />);
    expect(container.textContent).toBe("");
  });

  it("names what narrows the search on one quiet line, with a way to clear it", () => {
    state.mine = ["hyrox", "yoga"];
    state.filter = { ...DEFAULT_FILTER, radius_km: 10, when: "today", cost: ["free"], disciplines: ["hyrox", "yoga"] };
    renderRow(<AroundFilterSummary />);
    expect(screen.getByText("My sports · Today · Free")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: en.Filters.clear }));
    expect(state.setFilter).toHaveBeenCalledWith({ ...DEFAULT_FILTER, radius_km: 10 });
  });
});
