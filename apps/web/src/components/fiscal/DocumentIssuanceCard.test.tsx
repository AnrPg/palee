import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import { beforeEach, describe, expect, it, vi } from "vitest";

import en from "../../../messages/en.json";

// ADR-830 (mockup 2A): «Τι παραστατικό εκδίδει το box».

const api = vi.hoisted(() => ({ fetchFiscalIdentity: vi.fn(), saveFiscalIdentity: vi.fn() }));
vi.mock("@/api/fiscal", async (original) => ({ ...(await original<object>()), ...api }));
vi.mock("@/components/session-provider", () => ({ useSession: () => ({ tokens: { access_token: "token" } }) }));
vi.mock("@/lib/organization-slug", () => ({ useOrganizationSlug: () => null, adminHref: (href: string) => href }));

import { DocumentIssuanceCard } from "./DocumentIssuanceCard";

const status = (fields: Record<string, unknown> | null) => ({
  identity: fields ? { id: "i1", country_code: "GR", currency: "EUR", vat_scheme: "standard", branch_code: 0, fiscal_year_start_month: 1, ...fields } : null,
  profile: null,
  missing: [],
  complete: false,
});

function wrap() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={client}>
      <NextIntlClientProvider locale="en" messages={en}>
        <DocumentIssuanceCard />
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
}

describe("DocumentIssuanceCard", () => {
  beforeEach(() => Object.values(api).forEach((mock) => mock.mockReset()));

  it("points to the billing details before the box has a country", async () => {
    api.fetchFiscalIdentity.mockResolvedValue(status(null));
    wrap();
    expect(await screen.findByTestId("document-issuance-needs-identity")).toBeInTheDocument();
  });

  it("picks nothing for a box that has not chosen, says so, and saves the choice (ζ)", async () => {
    api.fetchFiscalIdentity.mockResolvedValue(status({ document_issuance: null }));
    api.saveFiscalIdentity.mockResolvedValue(status({ document_issuance: "receipts_and_invoices" }));
    wrap();
    expect(await screen.findByTestId("document-issuance-unset")).toHaveTextContent(en.Invoicing.issuanceUnset);
    expect(screen.getByText(en.Invoicing.issuanceIntroGreece)).toBeInTheDocument();
    const radios = screen.getAllByRole("radio");
    expect(radios).toHaveLength(4);
    radios.forEach((radio) => expect(radio).not.toBeChecked());

    fireEvent.click(screen.getByLabelText(new RegExp(en.Invoicing.issuance.receipts_and_invoices)));
    await waitFor(() => expect(api.saveFiscalIdentity).toHaveBeenCalledWith("token", { document_issuance: "receipts_and_invoices" }));
    await waitFor(() => expect(screen.queryByTestId("document-issuance-unset")).not.toBeInTheDocument());
  });
});
