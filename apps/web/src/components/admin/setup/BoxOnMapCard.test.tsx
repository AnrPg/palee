import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { act, render, screen } from "@testing-library/react";
import { NextIntlClientProvider } from "next-intl";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import en from "../../../../messages/en.json";

import { BoxOnMapCard } from "./BoxOnMapCard";
import { BOX_ON_MAP_VISIBLE_MS } from "./setup-card";

const facility = vi.hoisted(() => ({ listAdminLocations: vi.fn() }));

vi.mock("@/api/facility", () => facility);
vi.mock("@/components/session-provider", () => ({ useSession: () => ({ tokens: { access_token: "token" } }) }));
vi.mock("@/lib/organization-slug", () => ({ useOrganizationSlug: () => "kypseli", adminHref: (href: string) => href }));

function renderCard() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <NextIntlClientProvider locale="en" messages={en}>
      <QueryClientProvider client={client}>
        <BoxOnMapCard />
      </QueryClientProvider>
    </NextIntlClientProvider>,
  );
}

beforeEach(() => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  facility.listAdminLocations.mockReset();
  facility.listAdminLocations.mockResolvedValue([{ archived_at: null, city: null, latitude: null, longitude: null }]);
});

afterEach(() => vi.useRealTimers());

describe("BoxOnMapCard", () => {
  it("shows on each visit to Αρχική and hides itself after a few seconds", async () => {
    const first = renderCard();
    expect(await screen.findByTestId("box-on-map-card")).toBeInTheDocument();
    await act(async () => vi.advanceTimersByTime(BOX_ON_MAP_VISIBLE_MS));
    expect(screen.queryByTestId("box-on-map-card")).not.toBeInTheDocument();
    first.unmount();

    renderCard();
    expect(await screen.findByTestId("box-on-map-card")).toBeInTheDocument();
  });

  it("opens the locations section of the settings", async () => {
    renderCard();
    const card = await screen.findByTestId("box-on-map-card");
    // /admin/settings/locations is not a page: only /admin/settings/locations/[id] is.
    expect(card.querySelector("a")).toHaveAttribute("href", "/admin/settings#locations");
  });

  it("never shows once the box has a town or a map pin", async () => {
    facility.listAdminLocations.mockResolvedValue([{ archived_at: null, city: "Βόλος", latitude: null, longitude: null }]);
    renderCard();
    await vi.waitFor(() => expect(facility.listAdminLocations).toHaveBeenCalled());
    await act(async () => {});
    expect(screen.queryByTestId("box-on-map-card")).not.toBeInTheDocument();
  });
});
