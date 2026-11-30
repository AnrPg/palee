import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import { beforeEach, describe, expect, it, vi } from "vitest";

import el from "../../../../messages/el.json";

import { decideRelationRequest, fetchStaffRelationRequests } from "@/api/box-relations";

import { RelationRequestsCard } from "./RelationRequestsCard";

vi.mock("@/components/session-provider", () => ({ useSession: () => ({ tokens: { access_token: "access" } }) }));
vi.mock("@/api/box-relations", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/api/box-relations")>()),
  fetchStaffRelationRequests: vi.fn(),
  decideRelationRequest: vi.fn(),
}));

const row = {
  id: "r1",
  status: "requested",
  from_relation: "member",
  to_relation: "athlete",
  requested_at: "2026-11-07T10:00:00Z",
  starts_on: null,
  decided_at: null,
  person: { id: "u1", nickname: "Μαρία", handle: "maria", avatar_url: null },
};

function renderCard(providerKind: string | null = "box", onDecided = vi.fn()) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  render(
    <QueryClientProvider client={client}>
      <NextIntlClientProvider locale="el" messages={el}>
        <RelationRequestsCard providerKind={providerKind} onDecided={onDecided} />
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
  return onDecided;
}

describe("RelationRequestsCard (ADR-871)", () => {
  beforeEach(() => {
    vi.mocked(decideRelationRequest).mockReset();
    vi.mocked(decideRelationRequest).mockResolvedValue({ request: { ...row, status: "applied" } } as never);
  });

  it("is not shown while nobody waits", async () => {
    vi.mocked(fetchStaffRelationRequests).mockResolvedValue([]);
    renderCard();
    await waitFor(() => expect(fetchStaffRelationRequests).toHaveBeenCalled());
    expect(screen.queryByTestId("relation-requests")).toBeNull();
  });

  it("lists who asks for which change and accepts them", async () => {
    vi.mocked(fetchStaffRelationRequests).mockResolvedValue([row] as never);
    const onDecided = renderCard();
    expect(await screen.findByText("1 άτομο ζητά άλλη σχέση")).toBeInTheDocument();
    expect(screen.getByText("Μέλος box → Online αθλητής")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Μαρία: αποδοχή αιτήματος" }));
    await waitFor(() => expect(decideRelationRequest).toHaveBeenCalledWith("access", "r1", "accept"));
    await waitFor(() => expect(onDecided).toHaveBeenCalled());
  });

  it("declines, with the coach words at an independent coach", async () => {
    vi.mocked(fetchStaffRelationRequests).mockResolvedValue([{ ...row, from_relation: null, to_relation: "member" }] as never);
    const onDecided = renderCard("coach");
    expect(await screen.findByText("Θέλει «Από κοντά»")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Μαρία: απόρριψη αιτήματος" }));
    await waitFor(() => expect(decideRelationRequest).toHaveBeenCalledWith("access", "r1", "decline"));
    await waitFor(() => expect(onDecided).toHaveBeenCalled());
  });
});
