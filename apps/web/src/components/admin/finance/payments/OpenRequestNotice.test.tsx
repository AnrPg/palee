import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import { beforeEach, describe, expect, it, vi } from "vitest";

import el from "../../../../../messages/el.json";

import { declinePackageRequest, fetchDeskPackageRequests } from "@/api/package-requests";
import { useSelectedMembershipRole } from "@/lib/membership-role";

import { DeskPackageRequestRows, OpenRequestNotice } from "./DeskPackageRequests";

vi.mock("@/api/package-requests", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/api/package-requests")>()),
  fetchDeskPackageRequests: vi.fn(),
  declinePackageRequest: vi.fn(),
}));
vi.mock("@/components/session-provider", () => ({ useSession: () => ({ tokens: { access_token: "t" } }) }));
vi.mock("@/lib/organization-slug", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/lib/organization-slug")>()),
  useOrganizationSlug: () => "kypseli",
}));
vi.mock("@/lib/membership-role", () => ({ useSelectedMembershipRole: vi.fn() }));

const request = {
  id: "r1",
  user_id: "u1",
  package_id: "p-monthly",
  package_name: "Μηνιαίο",
  price_cents: 7000,
  currency: "EUR",
  status: "pending",
  source: "member",
  requested_at: "2026-11-27T10:00:00Z",
  hold_until: "2026-12-11",
  hold_days: 14,
  days_left: 12,
  holds_package: { subscription_id: "s1", package_name: "10 επισκέψεις" },
  person: { user_id: "u1", display_name: "Μαρία", handle: null, avatar_url: null },
};

function wrap(node: React.ReactNode) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(
    <QueryClientProvider client={client}>
      <NextIntlClientProvider locale="el" messages={el} timeZone="Europe/Athens">
        {node}
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
}

describe("a «Το θέλω» answered with another package", () => {
  beforeEach(() => {
    vi.mocked(useSelectedMembershipRole).mockReturnValue({ membership: { capabilities: { take_payments: true } } } as never);
    vi.mocked(fetchDeskPackageRequests).mockResolvedValue({ requests: [request, { ...request, id: "r2", user_id: "u2", holds_package: null }] } as never);
    vi.mocked(declinePackageRequest).mockResolvedValue({ request: { ...request, status: "declined" } } as never);
  });

  it("shows on the ledger row and declines with the reason already written", async () => {
    wrap(<OpenRequestNotice userId="u1" />);
    expect(await screen.findByText("Ανοιχτό αίτημα για «Μηνιαίο»")).toBeInTheDocument();
    fireEvent.click(screen.getByTestId("open-request-decline-r1"));
    const reason = await screen.findByTestId("desk-decline-reason");
    expect(reason).toHaveValue("Σου δώσαμε το «10 επισκέψεις» αντί για το «Μηνιαίο».");
    fireEvent.click(screen.getByTestId("desk-decline-confirm"));
    await waitFor(() =>
      expect(declinePackageRequest).toHaveBeenCalledWith("t", "kypseli", "r1", { reason: "Σου δώσαμε το «10 επισκέψεις» αντί για το «Μηνιαίο»." }),
    );
    // The queue is read again and the dialog closes.
    await waitFor(() => expect(screen.queryByTestId("desk-decline-reason")).not.toBeInTheDocument());
    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 0));
    });
  });

  it("stays out of rows whose request is still unanswered, and from staff who cannot take payments", async () => {
    wrap(<OpenRequestNotice userId="u2" />);
    await waitFor(() => expect(fetchDeskPackageRequests).toHaveBeenCalled());
    // Let the queue answer before looking.
    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 0));
    });
    expect(screen.queryByText(/Ανοιχτό αίτημα/)).not.toBeInTheDocument();

    vi.mocked(fetchDeskPackageRequests).mockClear();
    vi.mocked(useSelectedMembershipRole).mockReturnValue({ membership: { capabilities: {} } } as never);
    wrap(<OpenRequestNotice userId="u1" />);
    expect(fetchDeskPackageRequests).not.toHaveBeenCalled();
  });

  it("tells the desk what the person already holds", () => {
    wrap(<DeskPackageRequestRows rows={[request as never]} />);
    expect(screen.getByTestId("desk-holds-other-r1")).toHaveTextContent("Έχει ήδη: 10 επισκέψεις");
  });
});
