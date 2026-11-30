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

const staffConsole = vi.hoisted(() => ({ token: "token" as string | null }));
vi.mock("@/components/undo/use-staff-console", () => ({ useStaffConsoleToken: () => staffConsole.token }));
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
    staffConsole.token = "token";
  });

  it("adds no status region for someone not on the staff (a public page keeps its own)", () => {
    staffConsole.token = null;
    wrap();
    expect(screen.queryByTestId("undo-live")).not.toBeInTheDocument();
    expect(screen.queryByRole("status")).not.toBeInTheDocument();
  });

  it("shows «✓ action · label» for 5″, and pointer on it stops the time until it leaves", () => {
    vi.useFakeTimers();
    wrap();
    offer(came);
    const bar = screen.getByTestId("undo-snackbar");
    expect(bar).toHaveTextContent("✓ Recorded attendance · Maria K.");
    // The live region was there before the first words, so they are heard.
    const live = screen.getByTestId("undo-live");
    expect(live).toHaveAttribute("role", "status");
    expect(live).toHaveAttribute("aria-live", "polite");
    expect(live).toHaveTextContent("✓ Recorded attendance · Maria K.");
    expect(screen.getByRole("button", { name: "Undo: Recorded attendance · Maria K." })).toBeInTheDocument();

    act(() => vi.advanceTimersByTime(4_000));
    fireEvent.pointerEnter(bar, { pointerType: "mouse" });
    expect(screen.getByTestId("undo-snackbar-time")).toHaveAttribute("data-paused", "true");
    act(() => vi.advanceTimersByTime(20_000));
    expect(screen.getByTestId("undo-snackbar")).toBeInTheDocument();

    fireEvent.pointerLeave(bar, { pointerType: "mouse" });
    act(() => vi.advanceTimersByTime(900));
    expect(screen.getByTestId("undo-snackbar")).toBeInTheDocument();
    act(() => vi.advanceTimersByTime(200));
    expect(screen.queryByTestId("undo-snackbar")).toBeNull();
  });

  it("is not held for good by a tap on a phone (its mouse events and focus)", () => {
    vi.useFakeTimers();
    wrap();
    offer(came);
    const bar = screen.getByTestId("undo-snackbar");
    fireEvent.touchStart(bar);
    fireEvent.touchEnd(bar);
    fireEvent.pointerEnter(bar, { pointerType: "touch" });
    expect(screen.getByTestId("undo-snackbar-time")).toHaveAttribute("data-paused", "false");
    act(() => vi.advanceTimersByTime(5_100));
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
    expect(api.undoLast).toHaveBeenCalledWith("token", { expect_id: "u1" });
    expect(invalidate).toHaveBeenCalledWith();

    fireEvent.click(screen.getByRole("button", { name: "Redo: Recorded attendance · Maria K." }));
    await waitFor(() => expect(api.redoLast).toHaveBeenCalledWith("token", { expect_id: "u1" }));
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
    await waitFor(() => expect(api.undoLast).toHaveBeenCalledWith("token", { skip_finance: true, expect_id: "u1" }));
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
    expect(api.undoLast).toHaveBeenNthCalledWith(1, "token", { expect_id: "u1" });

    fireEvent.click(screen.getByTestId("notice-undo-confirm"));
    await waitFor(() => expect(api.undoLast).toHaveBeenNthCalledWith(2, "token", { expect_id: "u1", confirm_notice: true }));
    await waitFor(() => expect(screen.queryByTestId("notice-undo-dialog")).toBeNull());
    expect(screen.getByTestId("undo-snackbar")).toHaveTextContent("Undone: Recorded attendance · Maria K.");
  });

  it("sends one request for a double tap and ignores a held key", async () => {
    let finish: (value: unknown) => void = () => undefined;
    api.fetchUndoState.mockResolvedValue({ ...empty, undo: came });
    api.undoLast.mockImplementation(() => new Promise((resolve) => (finish = resolve)));
    wrap(<UndoBarIcons />);
    const undo = await screen.findByTestId("undo-bar-undo");
    await waitFor(() => expect(undo).toBeEnabled());

    // The guard is set before the request leaves, so the second tap and the key, in the same tick, send nothing.
    fireEvent.click(undo);
    fireEvent.click(undo);
    ctrlZ();
    await waitFor(() => expect(api.undoLast).toHaveBeenCalledWith("token", { expect_id: "u1" }));
    await act(async () => undefined);
    expect(api.undoLast).toHaveBeenCalledTimes(1);

    await act(async () => finish({ state: { ...empty, undo: came }, done: came }));
    await waitFor(() => expect(screen.getByTestId("undo-snackbar")).toHaveTextContent("Undone"));
    fireEvent.keyDown(document.body, { key: "z", ctrlKey: true, repeat: true });
    await act(async () => undefined);
    expect(api.undoLast).toHaveBeenCalledTimes(1);
    ctrlZ();
    await waitFor(() => expect(api.undoLast).toHaveBeenCalledTimes(2));
  });

  it("leaves Ctrl+Z to an open dialog", async () => {
    api.fetchUndoState.mockResolvedValue({ ...empty, undo: came });
    wrap(
      <div role="dialog" aria-modal="true" aria-label="Edit class">
        <button type="button">Save</button>
      </div>,
    );
    await waitFor(() => expect(api.fetchUndoState).toHaveBeenCalled());
    await act(async () => undefined);
    ctrlZ(screen.getByRole("button", { name: "Save" }));
    ctrlZ();
    expect(api.undoLast).not.toHaveBeenCalled();
  });

  it.each([
    ["forbidden", "You no longer have the right to this action, so it is not undone."],
    ["not_found", "What you changed no longer exists."],
    ["invalid", "This action can no longer be undone."],
  ])("says why an entry that can never run was refused (%s) and refreshes the state", async (reason, words) => {
    api.fetchUndoState.mockResolvedValue({ ...empty, undo: came });
    api.undoLast.mockRejectedValue(
      new ApiError(409, "Refused", { code: "undo_refused", details: { entry: came, state: empty, reason } }),
    );
    wrap(<UndoBarIcons />);
    const undo = await screen.findByTestId("undo-bar-undo");
    await waitFor(() => expect(undo).toBeEnabled());
    const reads = api.fetchUndoState.mock.calls.length;

    fireEvent.click(undo);
    await waitFor(() => expect(screen.getByTestId("undo-snackbar")).toHaveTextContent(words));
    await waitFor(() => expect(api.fetchUndoState.mock.calls.length).toBeGreaterThan(reads));
  });

  it("says the history moved in another tab when the entry is no longer on top", async () => {
    const other = { ...came, id: "u9", label: "Nikos K." };
    api.fetchUndoState.mockResolvedValue({ ...empty, undo: came });
    api.redoLast.mockRejectedValue(new ApiError(409, "Not on top", { code: "not_on_top", details: { state: { ...empty, undo: other } } }));
    api.undoLast.mockResolvedValue({ state: { ...empty, redo: came }, done: came });
    wrap();
    offer(came);
    api.fetchUndoState.mockResolvedValue({ ...empty, redo: came });
    fireEvent.click(screen.getByTestId("undo-snackbar-undo"));
    const redo = await screen.findByTestId("undo-snackbar-redo");

    fireEvent.click(redo);
    await waitFor(() => expect(api.redoLast).toHaveBeenCalledWith("token", { expect_id: "u1" }));
    await waitFor(() =>
      expect(screen.getByTestId("undo-snackbar")).toHaveTextContent("The action changed in another tab. See the menu for the latest one."),
    );
  });

  it("names the newest action and its age under the menu buttons", async () => {
    api.fetchUndoState.mockResolvedValue({ ...empty, undo: { ...came, at: new Date(Date.now() - 3 * 60_000).toISOString() } });
    wrap(<UndoMenuButtons onDone={() => undefined} />);
    await waitFor(() => expect(screen.getByTestId("undo-menu")).toHaveTextContent("Last: Recorded attendance · Maria K. · 3 min ago"));
    expect(screen.getByTestId("undo-menu-redo")).toBeDisabled();
  });
});
