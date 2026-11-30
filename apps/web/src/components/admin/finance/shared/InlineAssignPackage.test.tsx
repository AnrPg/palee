import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import { describe, expect, it, vi } from "vitest";

vi.mock("@/components/session-provider", () => ({
  useSession: () => ({ status: "authenticated", tokens: { access_token: "token" } }),
}));
vi.mock("@/api/settings", () => ({ fetchAdminSettings: vi.fn().mockResolvedValue({ finance: {} }) }));

import { ApiError } from "@/api/client";
import en from "../../../../../messages/en.json";

import { InlineAssignPackage } from "./InlineAssignPackage";

// ADR-660: the ledger's package menu. For a member who already holds a
// package, picking another one changes it (after a confirm) instead of
// quietly adding a second package that keeps billing beside it.

// Free packages: no «Τα X €;» money step (ADR-795) between pick and assign.
const packages = [
  { id: "p1", name: "Monthly", active: true, base_price_cents: 0 },
  { id: "p2", name: "Free", active: true, base_price_cents: 0 },
];

function menu(props: Partial<Parameters<typeof InlineAssignPackage>[0]> = {}) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={client}>
    <NextIntlClientProvider locale="en" messages={en}>
      <InlineAssignPackage
        userId="u1"
        currentCode={null}
        currentLabel={null}
        packages={packages}
        pending={false}
        onAssign={vi.fn().mockResolvedValue({})}
        {...props}
      />
    </NextIntlClientProvider>
    </QueryClientProvider>,
  );
}

async function pick(label: string) {
  fireEvent.click(screen.getByRole("combobox"));
  const option = await screen.findByRole("option", { name: label });
  fireEvent.click(option);
}

describe("InlineAssignPackage", () => {
  it("assigns straight away when the member holds no package", async () => {
    const onAssign = vi.fn().mockResolvedValue({});
    const onChange = vi.fn();
    const { container } = menu({ onAssign, onChange });

    fireEvent.click(container.querySelector("button")!);
    await pick("Free");
    expect(screen.queryByTestId("package-change-open")).toBeNull();
    fireEvent.click(screen.getByTestId("package-activate-next"));

    await waitFor(() => expect(onAssign).toHaveBeenCalledWith("p2"));
    expect(onChange).not.toHaveBeenCalled();
  });

  it("changes the held package, and adds a second one only when asked", async () => {
    const onAssign = vi.fn().mockResolvedValue({});
    const onChange = vi.fn();
    menu({ currentLabel: "Monthly", onAssign, onChange, onRemove: vi.fn() });

    fireEvent.click(screen.getByRole("button", { name: /Monthly/ }));
    await pick("Free");
    fireEvent.click(screen.getByTestId("package-change-open"));

    expect(onChange).toHaveBeenCalledWith({ id: "p2", name: "Free" });
    expect(onAssign).not.toHaveBeenCalled();

    fireEvent.click(screen.getByRole("button", { name: /Monthly/ }));
    await pick("Free");
    fireEvent.click(screen.getByTestId("package-add-alongside"));
    await waitFor(() => expect(onAssign).toHaveBeenCalledWith("p2"));
  });
  // ADR-098 + ADR-214: an add-on for a member without a membership. The
  // package field turns red and says who, which package and what to do.
  it("marks the package field and explains an add-on without a membership", async () => {
    const refusal = new ApiError(422, "add-on", {
      code: "add_on_base_required",
      params: { field: "membership_package_id", member_name: "Maria", package_name: "Free" },
    });
    const onAssign = vi.fn().mockRejectedValue(refusal);
    const { container } = menu({ onAssign });

    fireEvent.click(container.querySelector("button")!);
    await pick("Free");
    fireEvent.click(screen.getByTestId("package-activate-next"));

    const reason = await screen.findByTestId("package-activate-field-error");
    expect(reason.textContent).toContain("Maria has no active membership");
    expect(reason.textContent).toContain("“Free” is an add-on");
    expect(reason.textContent).not.toContain("highlighted");
    expect(screen.getByTestId("package-activate-select").getAttribute("aria-invalid")).toBe("true");

    // Picking another package clears the reason that belonged to the first.
    await pick("Monthly");
    expect(screen.queryByTestId("package-activate-field-error")).toBeNull();
    expect(screen.getByTestId("package-activate-select").getAttribute("aria-invalid")).toBeNull();
  });
});
