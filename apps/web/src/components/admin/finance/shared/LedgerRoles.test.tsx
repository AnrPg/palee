import { act, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import { beforeEach, describe, expect, it, vi } from "vitest";

import el from "../../../../../messages/el.json";

import { changeClientRoles, previewClientRoles } from "@/api/roles";
import { RolesCell } from "./LedgerRoles";
import { memberRoles, roleRank } from "./ledger-roles";

const state = vi.hoisted(() => ({ actorRoles: ["owner"] as string[], grant: true }));

vi.mock("@/components/session-provider", () => ({
  useSession: () => ({ tokens: { access_token: "access" }, currentUser: { id: "me" }, status: "authenticated" }),
}));
vi.mock("@/lib/membership-role", () => ({
  useSelectedMembershipRole: () => ({
    membership: {
      role: state.actorRoles[0],
      roles: state.actorRoles,
      capabilities: state.grant ? { grant_staff_roles: "all" } : {},
    },
  }),
}));
vi.mock("@/api/roles", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/api/roles")>()),
  previewClientRoles: vi.fn(),
  changeClientRoles: vi.fn(),
}));

function wrap(node: React.ReactNode) {
  return render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <NextIntlClientProvider locale="el" messages={el} timeZone="Europe/Athens">
        {node}
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
}

const nikos = { id: "u1", nickname: "Νίκος", roles: ["coach", "member"], identity_role: "member" };

beforeEach(() => {
  state.actorRoles = ["owner"];
  state.grant = true;
  vi.mocked(previewClientRoles).mockReset();
  vi.mocked(changeClientRoles).mockReset();
});

describe("ledger roles (ADR-812)", () => {
  it("lists every role, client roles first, and sorts by the first", () => {
    expect(memberRoles(nikos)).toEqual(["member", "coach"]);
    expect(memberRoles({ identity_role: "athlete" })).toEqual(["athlete"]);
    expect(roleRank({ roles: ["athlete"] })).toBeGreaterThan(roleRank({ roles: ["member"] }));
  });

  it("shows the roles as chips, short names, only to someone without the right to change roles", () => {
    state.actorRoles = ["accountant"];
    state.grant = false;
    wrap(<RolesCell member={{ ...nikos, roles: ["athlete", "member"] }} />);
    const chips = screen.getByTestId("ledger-role-chips");
    expect(within(chips).getByText("Αθλητής")).toBeTruthy();
    expect(within(chips).getByText("Μέλος box")).toBeTruthy();
    expect(screen.queryByTestId("ledger-roles-button")).toBeNull();
  });

  it("says what changes and what it does, and the button names the change", async () => {
    vi.mocked(previewClientRoles).mockResolvedValue([
      { user_id: "u1", status: "preview", roles: ["guest", "coach"], impact: { future_bookings: 3, kept_package: { name: "12 επισκέψεις", ends_on: "2026-12-12" } } },
    ]);
    vi.mocked(changeClientRoles).mockResolvedValue([{ user_id: "u1", status: "changed", roles: ["coach", "guest"] }]);
    wrap(<RolesCell member={nikos} />);

    fireEvent.click(screen.getByTestId("ledger-roles-button"));
    const options = screen.getByTestId("ledger-roles-options");
    const save = () => screen.getByTestId("ledger-roles-save") as HTMLButtonElement;
    expect(save().textContent).toBe("Καμία αλλαγή");

    fireEvent.click(within(options).getByRole("checkbox", { name: /Μέλος box/ }));
    // A client role always stays.
    expect(screen.getByText(/Κράτα τουλάχιστον έναν ρόλο πελάτη/)).toBeTruthy();
    expect(save().disabled).toBe(true);

    fireEvent.click(within(options).getByRole("checkbox", { name: /Επισκέπτης/ }));
    const summary = screen.getByTestId("ledger-roles-summary");
    expect(summary.textContent).toContain("− Μέλος box");
    expect(summary.textContent).toContain("+ Επισκέπτης");
    const impact = await screen.findByTestId("ledger-roles-impact");
    expect(impact.textContent).toContain("Θα ακυρωθούν 3 μελλοντικές κρατήσεις.");
    expect(impact.textContent).toMatch(/«12 επισκέψεις» μένει ενεργό μέχρι .*12/);
    expect(save().textContent).toBe("Αποθήκευση 2 αλλαγών");

    await waitFor(() => expect(save().disabled).toBe(false));
    fireEvent.click(save());
    await waitFor(() =>
      expect(changeClientRoles).toHaveBeenCalledWith("access", { user_ids: ["u1"], add: ["guest"], remove: ["member"] }),
    );
    // Bookings were cancelled, so no undo: it would not bring them back.
    expect(await screen.findByTestId("ledger-roles-toast")).toBeTruthy();
    expect(screen.queryByTestId("ledger-roles-undo")).toBeNull();
  });

  it("closes after saving and «Αναίρεση» puts the roles back", async () => {
    vi.mocked(previewClientRoles).mockResolvedValue([
      { user_id: "u1", status: "preview", roles: ["member", "athlete", "coach"], impact: { future_bookings: 0, kept_package: null } },
    ]);
    vi.mocked(changeClientRoles).mockResolvedValue([{ user_id: "u1", status: "changed", roles: ["member", "athlete", "coach"] }]);
    wrap(<RolesCell member={nikos} />);

    fireEvent.click(screen.getByTestId("ledger-roles-button"));
    fireEvent.click(within(screen.getByTestId("ledger-roles-options")).getByRole("checkbox", { name: /Αθλητής/ }));
    const save = screen.getByTestId("ledger-roles-save") as HTMLButtonElement;
    expect(save.textContent).toBe("Προσθήκη: Αθλητής");
    await waitFor(() => expect(save.disabled).toBe(false));
    fireEvent.click(save);

    const undo = await screen.findByTestId("ledger-roles-undo");
    expect(screen.queryByTestId("ledger-roles-options")).toBeNull();
    await act(async () => {
      fireEvent.click(undo);
    });
    expect(changeClientRoles).toHaveBeenLastCalledWith("access", { user_ids: ["u1"], add: [], remove: ["athlete"] });
  });
});
