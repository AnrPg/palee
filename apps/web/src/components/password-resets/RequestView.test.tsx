import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import type { ReactNode } from "react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { ApiError } from "@/api/client";
import {
  claimPasswordReset,
  fetchPasswordReset,
  reopenPasswordReset,
  takeOverPasswordReset,
  type PasswordResetRequest,
} from "@/api/password-resets";
import { RequestView } from "@/components/password-resets/RequestView";

vi.mock("next/navigation", () => ({ useRouter: () => ({ push: vi.fn() }) }));

vi.mock("next-intl", () => ({
  useLocale: () => "en",
  useTranslations: () => (key: string, values?: Record<string, string | number>) =>
    values ? `${key}(${Object.keys(values).sort().join(",")})` : key,
}));

vi.mock("@/components/session-provider", () => ({
  useSession: () => ({ tokens: { access_token: "tok" }, currentUser: { id: "u-me", nickname: "Me" } }),
}));

vi.mock("@/components/social/PersonAvatar", () => ({ PersonAvatar: () => null }));

vi.mock("@/api/password-resets", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/api/password-resets")>()),
  fetchPasswordReset: vi.fn(),
  claimPasswordReset: vi.fn(),
  takeOverPasswordReset: vi.fn(),
  reopenPasswordReset: vi.fn(),
}));

const anna = { user_id: "u-anna", handle: "anna", display_name: "Anna" };

function request(overrides: Partial<PasswordResetRequest> = {}): PasswordResetRequest {
  return {
    id: "r1",
    state: "open",
    person: { user_id: "u-p", handle: "lost", display_name: "Lost", email: "lost@example.com" },
    claimed_by: null,
    handling: null,
    can_take_over: false,
    archived: false,
    reopenable: false,
    unverified_email: null,
    closed: null,
    sources: ["box"],
    organizations: ["Box"],
    requested_at: new Date().toISOString(),
    ...overrides,
  } as PasswordResetRequest;
}

function renderView(node: ReactNode) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(<QueryClientProvider client={client}>{node}</QueryClientProvider>);
}

describe("RequestView (ADR-1030)", () => {
  beforeEach(() => vi.clearAllMocks());

  it("someone else's request says exactly what they did and offers Take over", async () => {
    const taken = request({
      state: "taken",
      claimed_by: anna,
      can_take_over: true,
      handling: { stage: "opened", by: anna, at: new Date().toISOString() },
    });
    vi.mocked(fetchPasswordReset).mockResolvedValue({ request: taken });
    vi.mocked(takeOverPasswordReset).mockResolvedValue({
      request: request({ state: "mine", claimed_by: { ...anna, user_id: "u-me" } }),
    });

    renderView(<RequestView id="r1" seed={null} />);

    expect(await screen.findByText("handlingOpened(name,time)")).toBeInTheDocument();
    expect(screen.getByText("handlingTakeOverHint")).toBeInTheDocument();
    expect(claimPasswordReset).not.toHaveBeenCalled();

    fireEvent.click(screen.getByRole("button", { name: "takeOver" }));
    await waitFor(() => expect(takeOverPasswordReset).toHaveBeenCalledWith("tok", "r1", "u-anna"));
  });

  it("a take-over that lost the race says the request changed hands", async () => {
    vi.mocked(fetchPasswordReset).mockResolvedValue({
      request: request({ state: "taken", claimed_by: anna, can_take_over: true, handling: { stage: "opened", by: anna } }),
    });
    vi.mocked(takeOverPasswordReset).mockRejectedValue(
      new ApiError(409, "changed", { code: "holder_changed" }),
    );

    renderView(<RequestView id="r1" seed={null} />);
    fireEvent.click(await screen.findByRole("button", { name: "takeOver" }));
    expect(await screen.findByText("takeOverChanged")).toBeInTheDocument();
  });

  it("shows the unconfirmed-email chip with its explanation", async () => {
    vi.mocked(fetchPasswordReset).mockResolvedValue({
      request: request({
        state: "taken",
        claimed_by: anna,
        unverified_email: { email: "lost@example.com", sent_at: new Date().toISOString() },
      }),
    });

    renderView(<RequestView id="r1" seed={null} />);
    expect(await screen.findByText("unverifiedChip")).toBeInTheDocument();
    expect(screen.getByText("unverifiedNotice(email,time)")).toBeInTheDocument();
  });

  it("an archived request is not claimed on opening and can be reopened", async () => {
    vi.mocked(fetchPasswordReset).mockResolvedValue({ request: request({ archived: true, reopenable: true }) });
    vi.mocked(reopenPasswordReset).mockResolvedValue({ request: request() });
    vi.mocked(claimPasswordReset).mockResolvedValue({ request: request({ state: "mine" }) });

    renderView(<RequestView id="r1" seed={null} />);
    expect(await screen.findByText("archivedNotice")).toBeInTheDocument();
    expect(claimPasswordReset).not.toHaveBeenCalled();

    fireEvent.click(screen.getByRole("button", { name: "reopen" }));
    await waitFor(() => expect(reopenPasswordReset).toHaveBeenCalledWith("tok", "r1"));
  });

  it("a closed request from the log says how it ended and shows its history", async () => {
    vi.mocked(fetchPasswordReset).mockResolvedValue({
      request: request({
        state: "closed",
        closed: { outcome: "rejected", at: new Date().toISOString(), by: anna },
        reopenable: true,
        history: [
          { id: "l1", event: "rejected", handler_handle: "anna", inserted_at: new Date().toISOString() },
          {
            id: "l2",
            event: "taken_over",
            handler_handle: "anna",
            previous_handler_handle: "bob",
            inserted_at: new Date().toISOString(),
          },
        ],
      }),
    });

    renderView(<RequestView id="r1" seed={null} fromLog />);
    expect(await screen.findByText("closed_rejected(name,time)")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "reopen" })).toBeInTheDocument();
    expect(screen.getByText("historyTitle")).toBeInTheDocument();
    expect(screen.getByText("logTookOverFrom(handle)")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "logTitle" })).toHaveAttribute("href", "/platform/password-resets");
  });
});
