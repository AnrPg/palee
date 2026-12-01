import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import { beforeEach, describe, expect, it, vi } from "vitest";

import el from "../../../messages/el.json";

// ADR-890: whether visitors see how many clients the business has; off by default.

const state = vi.hoisted(() => ({ kind: "gym" as "gym" | "coach", show: false }));

const settings = vi.hoisted(() => ({
  fetchAdminSettings: vi.fn(async () => ({
    provider: { kind: state.kind, editable: true },
    public_page: { show_member_count: state.show },
  })),
  updateAdminSettings: vi.fn(async (_token: string, body: { public_page?: { show_member_count?: boolean } }) => {
    state.show = body.public_page?.show_member_count ?? state.show;
    return { provider: { kind: state.kind, editable: true }, public_page: { show_member_count: state.show } };
  }),
}));

vi.mock("@/api/settings", async (original) => ({ ...(await original<object>()), ...settings }));

import { MemberCountSetting } from "./MemberCountSetting";

function renderSetting() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={client}>
      <NextIntlClientProvider locale="el" messages={el}>
        <MemberCountSetting token="token" />
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
}

describe("MemberCountSetting", () => {
  beforeEach(() => {
    state.kind = "gym";
    state.show = false;
    settings.updateAdminSettings.mockClear();
  });

  it("is off by default for a box and saves as soon as it is switched on", async () => {
    renderSetting();

    const toggle = await screen.findByRole("switch", { name: /Εμφάνιση αριθμού μελών box στη δημόσια σελίδα/ });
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

    expect(await screen.findByRole("switch", { name: /Εμφάνιση αριθμού πελατών στη δημόσια σελίδα/ })).not.toBeChecked();
  });
});
