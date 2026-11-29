import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import type { ReactNode } from "react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { PERSON_CARD_HOVER_MS, PERSON_CARD_LONG_PRESS_MS } from "./PersonCard";
import { PersonAvatar } from "./PersonAvatar";

const api = vi.hoisted(() => ({ fetchPerson: vi.fn(), fetchPersonCard: vi.fn() }));
const nav = vi.hoisted(() => ({ pathname: "/" }));

vi.mock("next-intl", () => {
  const t = (key: string, values?: Record<string, unknown>) => (values && Object.keys(values).length ? `${key}:${Object.values(values).join(",")}` : key);
  return { useTranslations: () => t, useLocale: () => "el" };
});
vi.mock("next/navigation", () => ({
  useRouter: () => ({ replace: vi.fn(), push: vi.fn() }),
  usePathname: () => nav.pathname,
  useSearchParams: () => new URLSearchParams(),
}));
vi.mock("@/components/session-provider", () => ({
  useSession: () => ({ status: "authenticated", tokens: { access_token: "tok" }, currentUser: { id: "me" } }),
}));
vi.mock("@/lib/organization-slug", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/lib/organization-slug")>()),
  useOrganizationMemberships: () => ({ data: [{ organization: { slug: "iron" } }] }),
  useOrganizationTimeZone: () => "Europe/Athens",
}));
vi.mock("@/api/social", async (importOriginal) => ({ ...(await importOriginal<typeof import("@/api/social")>()), fetchPerson: api.fetchPerson }));
vi.mock("@/api/admin-users", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/api/admin-users")>()),
  fetchPersonCard: api.fetchPersonCard,
}));

function wrap(children: ReactNode) {
  return render(<QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>{children}</QueryClientProvider>);
}

const avatar = () => wrap(<PersonAvatar name="Μαρία" url="https://cdn/maria.jpg" personId="p-1" />);
const trigger = () => document.querySelector("[data-person-card-trigger='p-1']") as HTMLElement;

beforeEach(() => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  nav.pathname = "/";
  api.fetchPerson.mockResolvedValue({
    id: "p-1",
    nickname: "Μαρία",
    handle: "maria",
    followers_count: 12,
    is_me: false,
    private: false,
    my_status: "none",
    follows_me: false,
    buddy: false,
    box: { name: "Iron Box", slug: "iron" },
  });
  api.fetchPersonCard.mockResolvedValue({
    person: { id: "p-1", nickname: "Μαρία", handle: "maria", avatar_url: null },
    directory: { roles: ["athlete"], member_since: "2026-03-01T10:00:00Z", last_visit_at: null },
    membership: null,
    contact: { email: "maria@example.test", phone_e164: "+306900000000" },
    finance_access: true,
  });
});
afterEach(() => {
  vi.useRealTimers();
  vi.clearAllMocks();
});

describe("PersonCardTrigger", () => {
  it("opens only after the pointer rests 0.4 s, and closes when it leaves", async () => {
    avatar();
    fireEvent.pointerEnter(trigger(), { pointerType: "mouse" });
    act(() => vi.advanceTimersByTime(PERSON_CARD_HOVER_MS - 50));
    expect(screen.queryByTestId("person-card")).not.toBeInTheDocument();
    act(() => vi.advanceTimersByTime(60));
    expect(screen.getByTestId("person-card")).toBeInTheDocument();

    fireEvent.pointerLeave(trigger(), { pointerType: "mouse" });
    act(() => vi.advanceTimersByTime(200));
    expect(screen.queryByTestId("person-card")).not.toBeInTheDocument();
  });

  it("passing over does not open it, nor fetch anything", () => {
    avatar();
    fireEvent.pointerEnter(trigger(), { pointerType: "mouse" });
    act(() => vi.advanceTimersByTime(100));
    fireEvent.pointerLeave(trigger(), { pointerType: "mouse" });
    act(() => vi.advanceTimersByTime(PERSON_CARD_HOVER_MS));
    expect(screen.queryByTestId("person-card")).not.toBeInTheDocument();
    expect(api.fetchPerson).not.toHaveBeenCalled();
  });

  it("outside the console it is the social card: @handle, followers, the box in common, «Ακολούθησε»", async () => {
    avatar();
    fireEvent.pointerEnter(trigger(), { pointerType: "mouse" });
    act(() => vi.advanceTimersByTime(PERSON_CARD_HOVER_MS));
    await waitFor(() => expect(screen.getByTestId("person-card-followers")).toHaveTextContent("cardFollowers:12"));
    expect(screen.getByText("@maria")).toBeInTheDocument();
    expect(screen.getByTestId("person-card-box")).toHaveTextContent("cardSharedBox:Iron Box");
    expect(screen.getByRole("link", { name: "avatarViewerProfile" })).toHaveAttribute("href", "/people/p-1");
    expect(api.fetchPersonCard).not.toHaveBeenCalled();
  });

  it("in the console it is the box's card, with contact and «Οικονομικά» for whoever may", async () => {
    nav.pathname = "/org/iron/admin/finance";
    avatar();
    fireEvent.pointerEnter(trigger(), { pointerType: "mouse" });
    act(() => vi.advanceTimersByTime(PERSON_CARD_HOVER_MS));
    await waitFor(() => expect(screen.getByTestId("person-card-contact")).toHaveTextContent("maria@example.test"));
    expect(screen.getByTestId("person-card-last-visit")).toHaveTextContent("cardLastVisitNever");
    expect(screen.getByTestId("person-card-finance")).toHaveAttribute("href", "/org/iron/admin/users/p-1?tab=finance");
    expect(screen.queryByTestId("person-card-package")).not.toBeInTheDocument();
    expect(api.fetchPerson).not.toHaveBeenCalled();
  });

  it("without the rights the card shows no money, contact or finance button", async () => {
    nav.pathname = "/org/iron/admin";
    api.fetchPersonCard.mockResolvedValue({
      person: { id: "p-1", nickname: "Μαρία", handle: null, avatar_url: null },
      directory: null,
      membership: null,
      contact: null,
      finance_access: false,
    });
    avatar();
    fireEvent.pointerEnter(trigger(), { pointerType: "mouse" });
    act(() => vi.advanceTimersByTime(PERSON_CARD_HOVER_MS));
    await waitFor(() => expect(api.fetchPersonCard).toHaveBeenCalled());
    await waitFor(() => expect(screen.queryByText("loading33ce417")).not.toBeInTheDocument());
    expect(screen.queryByTestId("person-card-contact")).not.toBeInTheDocument();
    expect(screen.queryByTestId("person-card-finance")).not.toBeInTheDocument();
  });

  it("on a phone a long press opens it as a sheet and the tap after it does not open the photo", async () => {
    avatar();
    fireEvent.pointerDown(trigger(), { pointerType: "touch", clientX: 10, clientY: 10 });
    act(() => vi.advanceTimersByTime(PERSON_CARD_LONG_PRESS_MS));
    expect(screen.getByTestId("person-card-sheet")).toBeInTheDocument();
    fireEvent.pointerUp(trigger(), { pointerType: "touch" });
    fireEvent.click(screen.getByTestId("avatar-button"));
    expect(screen.queryByTestId("avatar-viewer-photo")).not.toBeInTheDocument();
  });

  it("a short tap still opens the photo, and a moving finger (a scroll) opens nothing", () => {
    avatar();
    fireEvent.pointerDown(trigger(), { pointerType: "touch", clientX: 10, clientY: 10 });
    fireEvent.pointerMove(trigger(), { pointerType: "touch", clientX: 10, clientY: 40 });
    act(() => vi.advanceTimersByTime(PERSON_CARD_LONG_PRESS_MS));
    expect(screen.queryByTestId("person-card-sheet")).not.toBeInTheDocument();

    fireEvent.pointerDown(trigger(), { pointerType: "touch", clientX: 10, clientY: 10 });
    fireEvent.pointerUp(trigger(), { pointerType: "touch" });
    fireEvent.click(screen.getByTestId("avatar-button"));
    act(() => vi.advanceTimersByTime(PERSON_CARD_LONG_PRESS_MS));
    expect(screen.queryByTestId("person-card-sheet")).not.toBeInTheDocument();
    expect(screen.getByTestId("avatar-viewer-photo")).toBeInTheDocument();
  });

  it("on the person's own profile there is no card", () => {
    wrap(<PersonAvatar name="Μαρία" url="https://cdn/maria.jpg" personId="p-1" onProfile />);
    expect(trigger()).toBeNull();
  });
});
