import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import type { ReactNode } from "react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import en from "../../../messages/en.json";
import { ApiError, UNDO_OFFERED_EVENT } from "@/api/client";
import type { UndoItem, UndoState } from "@/api/undo";

const api = vi.hoisted(() => ({
  fetchUndoState: vi.fn(),
  undoLast: vi.fn(),
  redoLast: vi.fn(),
}));

vi.mock("@/components/undo/use-staff-console", () => ({ useStaffConsoleToken: () => "token" }));
vi.mock("@/lib/organization-slug", () => ({
  useOrganizationSlug: () => "box",
  adminHref: (href: string, slug: string | null) => (slug ? `/org/${slug}${href}` : href),
}));
vi.mock("@/api/undo", async (original) => ({
  ...(await original<object>()),
  fetchUndoState: api.fetchUndoState,
  undoLast: api.undoLast,
  redoLast: api.redoLast,
}));

import { StaffUndoProvider } from "./StaffUndoProvider";
import { UndoBarIcons } from "./UndoBarIcons";
import { UndoMenuButtons } from "./UndoMenuButtons";

const came: UndoItem = {
  id: "u1",
  action: "attendance.record",
  kind: "reversible",
  label: "Maria K.",
  person_user_id: "p1",
  at: new Date().toISOString(),
};
const paid: UndoItem = { ...came, id: "u2", action: "payment.record", kind: "finance", label: "€40 · Maria K." };
const empty: UndoState = { undo: null, redo: null, finance: null };

function wrap(ui: ReactNode = null) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  const invalidate = vi.spyOn(client, "invalidateQueries");
  render(
    <QueryClientProvider client={client}>
      <NextIntlClientProvider locale="en" messages={en} timeZone="UTC">
        <StaffUndoProvider>
          <input aria-label="Notes" />
          {ui}
        </StaffUndoProvider>
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
  return { invalidate };
}

function offer(item: UndoItem) {
  act(() => {
    window.dispatchEvent(new CustomEvent(UNDO_OFFERED_EVENT, { detail: item }));
  });
}

const ctrlZ = (target: Element = document.body) => fireEvent.keyDown(target, { key: "z", ctrlKey: true });

describe("StaffUndoProvider (ADR-860)", () => {
  beforeEach(() => {
    api.fetchUndoState.mockReset().mockResolvedValue(empty);
    api.undoLast.mockReset();
    api.redoLast.mockReset();
  });
  afterEach(() => {
    vi.useRealTimers();
  });

  it("shows «✓ action · label» for 5″, and pointer on it stops the time until it leaves", () => {
    vi.useFakeTimers();
    wrap();
    offer(came);
    const bar = screen.getByTestId("undo-snackbar");
    expect(bar).toHaveAttribute("role", "status");
    expect(bar).toHaveAttribute("aria-live", "polite");
    expect(bar).toHaveTextContent("✓ Recorded attendance · Maria K.");
    expect(screen.getByRole("button", { name: "Undo: Recorded attendance · Maria K." })).toBeInTheDocument();

    act(() => vi.advanceTimersByTime(4_000));
    fireEvent.mouseEnter(bar);
    expect(screen.getByTestId("undo-snackbar-time")).toHaveAttribute("data-paused", "true");
    act(() => vi.advanceTimersByTime(20_000));
    expect(screen.getByTestId("undo-snackbar")).toBeInTheDocument();

    fireEvent.mouseLeave(bar);
    act(() => vi.advanceTimersByTime(900));
    expect(screen.getByTestId("undo-snackbar")).toBeInTheDocument();
    act(() => vi.advanceTimersByTime(200));
    expect(screen.queryByTestId("undo-snackbar")).toBeNull();
  });

  it("undoes from the snackbar, says «Undone», offers redo and refreshes every screen", async () => {
    api.undoLast.mockResolvedValue({ state: { undo: null, redo: came, finance: null }, done: came });
    api.redoLast.mockResolvedValue({ state: { undo: came, redo: null, finance: null }, done: came });
    const { invalidate } = wrap();
    offer(came);

    // The server's state after the undo, as the refetch reads it.
    api.fetchUndoState.mockResolvedValue({ undo: null, redo: came, finance: null });
    fireEvent.click(screen.getByTestId("undo-snackbar-undo"));
    await waitFor(() => expect(screen.getByTestId("undo-snackbar")).toHaveTextContent("Undone: Recorded attendance · Maria K."));
    expect(api.undoLast).toHaveBeenCalledWith("token", {});
    expect(invalidate).toHaveBeenCalledWith();

    fireEvent.click(screen.getByRole("button", { name: "Redo: Recorded attendance · Maria K." }));
    await waitFor(() => expect(api.redoLast).toHaveBeenCalledWith("token"));
    await waitFor(() => expect(screen.getByTestId("undo-snackbar")).toHaveTextContent("✓ Recorded attendance · Maria K."));
  });

  it("leaves Ctrl+Z to text fields and undoes with it elsewhere", async () => {
    api.fetchUndoState.mockResolvedValue({ ...empty, undo: came });
    api.undoLast.mockResolvedValue({ state: empty, done: came });
    wrap();
    await waitFor(() => expect(api.fetchUndoState).toHaveBeenCalled());

    ctrlZ(screen.getByLabelText("Notes"));
    expect(api.undoLast).not.toHaveBeenCalled();

    await waitFor(() => {
      ctrlZ();
      expect(api.undoLast).toHaveBeenCalledTimes(1);
    });
  });

  it("opens the money popup on 🔒 instead of undoing, and «Undo the one before» skips the money action", async () => {
    api.fetchUndoState.mockResolvedValue({ undo: came, redo: null, finance: paid });
    api.undoLast.mockResolvedValue({ state: empty, done: came });
    wrap(<UndoBarIcons />);

    const undo = await screen.findByTestId("undo-bar-undo");
    await waitFor(() => expect(undo).toBeEnabled());
    expect(undo).toHaveTextContent("🔒");
    fireEvent.click(undo);

    const dialog = await screen.findByTestId("finance-undo-dialog");
    expect(dialog).toHaveTextContent("Payments aren't undone from here");
    expect(dialog).toHaveTextContent("“Recorded a payment · €40 · Maria K.” was recorded in the till");
    expect(screen.getByTestId("finance-undo-open")).toHaveAttribute("href", "/org/box/admin/users/p1?tab=finance");
    expect(api.undoLast).not.toHaveBeenCalled();

    fireEvent.click(screen.getByTestId("finance-undo-previous"));
    await waitFor(() => expect(api.undoLast).toHaveBeenCalledWith("token", { skip_finance: true }));
    expect(screen.queryByTestId("finance-undo-dialog")).toBeNull();
  });

  it("names who changed the thing in the meantime when the server refuses", async () => {
    api.undoLast.mockRejectedValue(
      new ApiError(409, "Changed since by someone else", {
        code: "undo_conflict",
        details: { entry: came, by_name: "Giorgos P.", state: empty },
      }),
    );
    wrap();
    offer(came);

    fireEvent.click(screen.getByTestId("undo-snackbar-undo"));
    await waitFor(() =>
      expect(screen.getByTestId("undo-snackbar")).toHaveTextContent("Not undone: Giorgos P. changed “Maria K.” in the meantime."),
    );
    expect(screen.queryByTestId("undo-snackbar-undo")).toBeNull();
  });

  it("asks before undoing an action members were told about, then sends confirm_notice", async () => {
    const told = { ...came, notice: true };
    api.fetchUndoState.mockResolvedValue({ ...empty, undo: told });
    api.undoLast
      .mockRejectedValueOnce(new ApiError(409, "Members heard of it already", { code: "notice_confirm_required", details: { entry: told } }))
      .mockResolvedValueOnce({ state: { ...empty, redo: told }, done: told });
    wrap(<UndoMenuButtons onDone={() => undefined} />);

    const undo = await screen.findByTestId("undo-menu-undo");
    await waitFor(() => expect(undo).toBeEnabled());
    fireEvent.click(undo);

    const dialog = await screen.findByTestId("notice-undo-dialog");
    expect(dialog).toHaveTextContent("Members have already been notified. Undoing will send them a short correction.");
    expect(api.undoLast).toHaveBeenNthCalledWith(1, "token", {});

    fireEvent.click(screen.getByTestId("notice-undo-confirm"));
    await waitFor(() => expect(api.undoLast).toHaveBeenNthCalledWith(2, "token", { confirm_notice: true }));
    await waitFor(() => expect(screen.queryByTestId("notice-undo-dialog")).toBeNull());
    expect(screen.getByTestId("undo-snackbar")).toHaveTextContent("Undone: Recorded attendance · Maria K.");
  });

  it("names the newest action and its age under the menu buttons", async () => {
    api.fetchUndoState.mockResolvedValue({ ...empty, undo: { ...came, at: new Date(Date.now() - 3 * 60_000).toISOString() } });
    wrap(<UndoMenuButtons onDone={() => undefined} />);
    await waitFor(() => expect(screen.getByTestId("undo-menu")).toHaveTextContent("Last: Recorded attendance · Maria K. · 3 min ago"));
    expect(screen.getByTestId("undo-menu-redo")).toBeDisabled();
  });
});
