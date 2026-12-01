import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import type { ReactNode } from "react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import en from "../../../../../messages/en.json";
import type { PackageUsage } from "@/api/finance";

// ADR-920 (2A, β): «Διαγραφή πακέτου…»: delete for good, or say who keeps it.

const api = vi.hoisted(() => ({
  fetchFinancePackageUsage: vi.fn(),
  deleteFinancePackage: vi.fn(),
  fetchFinanceMembers: vi.fn(),
}));

vi.mock("@/api/finance", async (original) => ({ ...(await original<object>()), ...api }));

import { PackageDeleteDialog, usageRows } from "./PackageDeleteDialog";

function usage(overrides: Partial<PackageUsage> = {}): PackageUsage {
  return {
    deletable: true,
    current_count: 0,
    past_count: 0,
    invoice_count: 0,
    request_count: 0,
    corporate_count: 0,
    season_count: 0,
    current_people: [],
    ...overrides,
  };
}

function wrap(ui: ReactNode) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={client}>
      <NextIntlClientProvider locale="en" messages={en}>
        {ui}
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
}

const pkg = { id: "p1", name: "Monthly", active: true };

describe("PackageDeleteDialog", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    api.fetchFinanceMembers.mockResolvedValue({ members: [] });
  });

  it("deletes a package nobody ever held after a confirmation that names it", async () => {
    api.fetchFinancePackageUsage.mockResolvedValue({ usage: usage() });
    api.deleteFinancePackage.mockResolvedValue({ deleted: { id: "p1", name: "Monthly", code: "MONTHLY" } });
    const onDeleted = vi.fn().mockResolvedValue(undefined);
    const onClose = vi.fn();
    wrap(<PackageDeleteDialog token="t" pkg={pkg} packages={[pkg]} onClose={onClose} onDeleted={onDeleted} onRetired={async () => {}} />);

    await screen.findByText(/Nobody holds it/);
    fireEvent.click(screen.getByTestId("package-delete-confirm"));
    await waitFor(() => expect(onDeleted).toHaveBeenCalled());
    expect(api.deleteFinancePackage).toHaveBeenCalledWith("t", "p1");
    expect(onClose).toHaveBeenCalled();
  });

  it("says who holds it and offers retire and move instead", async () => {
    api.fetchFinancePackageUsage.mockResolvedValue({
      usage: usage({
        deletable: false,
        current_count: 3,
        past_count: 1,
        invoice_count: 4,
        current_people: [{ id: "u1", nickname: "Eleni", avatar_url: null }],
      }),
    });
    wrap(<PackageDeleteDialog token="t" pkg={pkg} packages={[pkg]} onClose={() => {}} onDeleted={async () => {}} onRetired={async () => {}} />);

    expect(await screen.findByText("“Monthly” can't be deleted")).toBeTruthy();
    expect(screen.getByText("3 members hold it now")).toBeTruthy();
    expect(screen.getByText("Eleni")).toBeTruthy();
    expect(screen.getByText("and 2 more")).toBeTruthy();
    expect(screen.getByTestId("package-delete-retire").textContent).toBe("Retire and move…");
    expect(screen.queryByTestId("package-delete-confirm")).toBeNull();
  });

  it("offers plain retire when only history remains", async () => {
    api.fetchFinancePackageUsage.mockResolvedValue({ usage: usage({ deletable: false, past_count: 2 }) });
    wrap(<PackageDeleteDialog token="t" pkg={pkg} packages={[pkg]} onClose={() => {}} onDeleted={async () => {}} onRetired={async () => {}} />);

    expect((await screen.findByTestId("package-delete-retire")).textContent).toBe("Retire");
  });

  it("lists only what keeps the package", () => {
    expect(usageRows(usage({ deletable: false, invoice_count: 2, season_count: 1 }))).toEqual([
      { key: "usageInvoices", count: 2 },
      { key: "usageSeasons", count: 1 },
    ]);
  });
});
