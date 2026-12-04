import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import { beforeEach, describe, expect, it, vi } from "vitest";

import el from "../../../messages/el.json";

// ADR-890: whether visitors see how many clients the business has; off by default.

const state = vi.hoisted(() => ({ kind: "gym" as "gym" | "coach", show: false, followers: null as boolean | null }));

// ADR-1011: the followers switch follows the member count until it is set.
const publicPage = () => ({ show_member_count: state.show, show_follower_count: state.followers ?? state.show });

const settings = vi.hoisted(() => ({
  fetchAdminSettings: vi.fn(async () => ({
    provider: { kind: state.kind, editable: true },
    public_page: publicPage(),
  })),
  updateAdminSettings: vi.fn(
    async (_token: string, body: { public_page?: { show_member_count?: boolean; show_follower_count?: boolean } }) => {
      state.show = body.public_page?.show_member_count ?? state.show;
      state.followers = body.public_page?.show_follower_count ?? state.followers;
      return { provider: { kind: state.kind, editable: true }, public_page: publicPage() };
    },
  ),
}));

vi.mock("@/api/settings", async (original) => ({ ...(await original<object>()), ...settings }));

import { FollowerCountSetting, MemberCountSetting } from "./MemberCountSetting";

function renderSetting() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={client}>
      <NextIntlClientProvider locale="el" messages={el}>
        <MemberCountSetting token="token" />
        <FollowerCountSetting token="token" />
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
}

describe("MemberCountSetting", () => {
  beforeEach(() => {
    state.kind = "gym";
    state.show = false;
    state.followers = null;
    settings.updateAdminSettings.mockClear();
  });

  it("is off by default for a box and saves as soon as it is switched on", async () => {
    renderSetting();

    const toggle = await screen.findByRole("switch", { name: /Εμφάνιση αριθμού μελών box/ });
    expect(toggle).not.toBeChecked();

    fireEvent.click(toggle);

    await waitFor(() =>
      expect(settings.updateAdminSettings).toHaveBeenCalledWith("token", { public_page: { show_member_count: true } }),
    );
    await waitFor(() => expect(toggle).toBeChecked());
  });

  it("speaks of clients for an independent coach", async () => {
    state.kind = "coach";
    renderSetting();

    expect(await screen.findByRole("switch", { name: /Εμφάνιση αριθμού πελατών/ })).not.toBeChecked();
  });

  it("ADR-1011: the followers switch follows the member count until set, then keeps its own choice", async () => {
    renderSetting();
    const members = await screen.findByRole("switch", { name: /Εμφάνιση αριθμού μελών box/ });
    const followers = screen.getByRole("switch", { name: /Εμφάνιση αριθμού ακολούθων/ });
    expect(followers).not.toBeChecked();

    fireEvent.click(members);
    await waitFor(() => expect(followers).toBeChecked());

    fireEvent.click(followers);
    await waitFor(() =>
      expect(settings.updateAdminSettings).toHaveBeenLastCalledWith("token", { public_page: { show_follower_count: false } }),
    );
    await waitFor(() => expect(followers).not.toBeChecked());
    expect(members).toBeChecked();
  });
});
