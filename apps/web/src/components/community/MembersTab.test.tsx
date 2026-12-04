import { render, screen } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { beforeEach, describe, expect, it, vi } from "vitest";

import type { ClubMembersResponse } from "@/api/community";

import { MembersTab } from "./MembersTab";

const fetchClubMembers = vi.fn();

vi.mock("next-intl", () => ({
  useTranslations: () => (key: string, values?: Record<string, unknown>) =>
    values ? `${key}:${Object.values(values).join(",")}` : key,
}));
vi.mock("@/components/session-provider", () => ({ useSession: () => ({ tokens: { access_token: "tok" } }) }));
vi.mock("@/components/social/PersonAvatar", () => ({ PersonAvatar: () => null }));
vi.mock("@/api/community", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/api/community")>()),
  fetchClubMembers: (...args: unknown[]) => fetchClubMembers(...args),
}));

const eleni = { id: "member-2", nickname: "Eleni", avatar_url: null, coach: false, following: true };

function answer(overrides: Partial<ClubMembersResponse>): ClubMembersResponse {
  return { club_id: "club-1", count: null, scope: "all", members: [], ...overrides };
}

function renderTab() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={client}>
      <MembersTab club={{ id: "club-1" }} />
    </QueryClientProvider>,
  );
}

describe("MembersTab (ADR-1010)", () => {
  beforeEach(() => fetchClubMembers.mockReset());

  it("a hidden member count with nobody you follow says so, never «no one here»", async () => {
    fetchClubMembers.mockResolvedValue(answer({ scope: "followed" }));
    renderTab();
    expect(await screen.findByTestId("club-members-empty")).toHaveTextContent("membersNoneFollowed");
    expect(screen.queryByText("membersEmpty")).toBeNull();
  });

  it("a hidden member count lists the people you follow under a quiet note", async () => {
    fetchClubMembers.mockResolvedValue(answer({ scope: "followed", members: [eleni] }));
    renderTab();
    expect(await screen.findByText("Eleni")).toBeVisible();
    expect(screen.getByTestId("club-members-followed-only")).toHaveTextContent("membersFollowedOnly");
    expect(screen.getByText("membersTitle")).toBeVisible();
  });

  it("the whole list carries no note and shows the count when the box shows it", async () => {
    fetchClubMembers.mockResolvedValue(answer({ count: 1, members: [eleni] }));
    renderTab();
    expect(await screen.findByText("Eleni")).toBeVisible();
    expect(screen.queryByTestId("club-members-followed-only")).toBeNull();
    expect(screen.getByText("membersCount:1")).toBeVisible();
  });

  it("the whole list, empty, still says no one else is here", async () => {
    fetchClubMembers.mockResolvedValue(answer({}));
    renderTab();
    expect(await screen.findByTestId("club-members-empty")).toHaveTextContent("membersEmpty");
  });
});
