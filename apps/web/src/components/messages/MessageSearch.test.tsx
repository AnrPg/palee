import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import type { ReactNode } from "react";
import { describe, expect, it, vi } from "vitest";

import { MessageSearch, type SearchHit } from "./MessageSearch";

vi.mock("next-intl", () => ({
  useLocale: () => "en",
  useTranslations: () => (key: string, values?: Record<string, unknown>) =>
    values ? `${key}:${Object.values(values).join(",")}` : key,
}));
vi.mock("@/i18n/ui", () => ({ useUiTranslations: () => (key: string) => key }));

const hit = (id: string, words: string): SearchHit => ({
  message_id: id,
  mine: id === "m2",
  created_at: "2026-12-05T10:00:00Z",
  field: "body",
  snippet: [
    { text: "Πάμε για ", match: false },
    { text: words, match: true },
  ],
});

function wrap(children: ReactNode) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return <QueryClientProvider client={client}>{children}</QueryClientProvider>;
}

describe("MessageSearch (ADR-1090)", () => {
  it("lists matches with the typed text marked, jumps to one and steps through the rest", async () => {
    const search = vi.fn(async (_text: string, cursor: string | null) =>
      cursor ? { results: [hit("m3", "dead")], next_cursor: null } : { results: [hit("m1", "Dead"), hit("m2", "DEAD")], next_cursor: "c1" },
    );
    const onJump = vi.fn();
    render(
      wrap(
        <MessageSearch
          queryKey={["search-test"]}
          search={search}
          onJump={onJump}
          onClose={() => undefined}
          nameOf={(item) => (item.mine ? "You" : "Άννα")}
          time={() => "10:00"}
        />,
      ),
    );

    fireEvent.change(screen.getByRole("searchbox"), { target: { value: "dea" } });
    const results = await screen.findAllByTestId("message-search-hit", {}, { timeout: 3000 });
    expect(results).toHaveLength(2);
    expect(search).toHaveBeenCalledWith("dea", null, expect.anything());
    expect(screen.getByText("Dead").tagName).toBe("MARK");

    fireEvent.click(results[0]);
    expect(onJump).toHaveBeenLastCalledWith(expect.objectContaining({ message_id: "m1" }));
    expect(screen.getByRole("status")).toHaveTextContent("searchPosition:1,2+");

    fireEvent.click(screen.getByRole("button", { name: "searchOlder" }));
    expect(onJump).toHaveBeenLastCalledWith(expect.objectContaining({ message_id: "m2" }));

    // Past the loaded results, the next page loads.
    await act(async () => {
      fireEvent.click(screen.getByRole("button", { name: "searchOlder" }));
    });
    await waitFor(() => expect(onJump).toHaveBeenLastCalledWith(expect.objectContaining({ message_id: "m3" })));
    expect(screen.getByRole("button", { name: "searchOlder" })).toBeDisabled();

    fireEvent.click(screen.getByRole("button", { name: "searchNewer" }));
    expect(onJump).toHaveBeenLastCalledWith(expect.objectContaining({ message_id: "m2" }));
  });

  it("asks for two characters before searching", async () => {
    const search = vi.fn();
    render(wrap(<MessageSearch queryKey={["s2"]} search={search} onJump={vi.fn()} onClose={vi.fn()} nameOf={() => ""} time={() => ""} />));
    fireEvent.change(screen.getByRole("searchbox"), { target: { value: "a" } });
    expect(await screen.findByText("searchMin:2")).toBeInTheDocument();
    expect(search).not.toHaveBeenCalled();
  });
});
