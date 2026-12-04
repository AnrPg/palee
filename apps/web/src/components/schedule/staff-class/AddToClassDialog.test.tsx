import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { NextIntlClientProvider } from "next-intl";
import { beforeEach, describe, expect, it, vi } from "vitest";

import el from "../../../../messages/el.json";

import type { ScheduleSlot } from "@/api/schedule";

import { AddToClassDialog } from "./AddToClassDialog";

const api = vi.hoisted(() => ({
  place: vi.fn(),
  waitlist: vi.fn(),
}));

vi.mock("@/api/assigned-workouts", () => ({
  listAthletes: () => Promise.resolve([{ id: "member-1", nickname: "Μαρία", role: "member" }]),
}));

vi.mock("@/api/admin-users", () => ({
  fetchClassPlacementOptions: (_token: string, _userId: string, slotId: string) =>
    Promise.resolve({
      timezone: "Europe/Athens",
      lookahead_days: 30,
      bookings: [],
      classes: [{ slot_id: slotId, blocked_reason: null, waitlist: false, waitlist_place: null }],
    }),
  placeAdminUserInClass: (...args: unknown[]) => api.place(...args),
  placeAdminUserOnWaitlist: (...args: unknown[]) => api.waitlist(...args),
}));

function slotAt(scheduledAt: string, durationMinutes = 60) {
  return {
    id: "slot-1",
    scheduled_at: scheduledAt,
    duration_minutes: durationMinutes,
    class_type: { name: "WOD" },
    bookings: [],
  } as unknown as ScheduleSlot;
}

function renderDialog(slot: ScheduleSlot, onAdded = vi.fn()) {
  render(
    <NextIntlClientProvider locale="el" messages={el} timeZone="Europe/Athens">
      <AddToClassDialog slot={slot} accessToken="token" onClose={vi.fn()} onAdded={onAdded} />
    </NextIntlClientProvider>,
  );
  return { onAdded };
}

// The search waits 250 ms before asking the server, and a cold first render on
// a loaded CI runner can take a few seconds more: the 1 s findBy default is too
// tight there, so every wait below allows 5 s.
const WAIT = { timeout: 5_000 };

async function pickMaria() {
  fireEvent.change(screen.getByTestId("add-to-class-search"), { target: { value: "Μαρ" } });
  fireEvent.click(await screen.findByRole("button", { name: "Μαρία" }, WAIT));
}

describe("AddToClassDialog: staff add a member at any time (ANR 2026-12-02)", () => {
  beforeEach(() => {
    api.place.mockReset();
    api.place.mockResolvedValue({ booking: { id: "booking-1" }, previous_booking_id: null });
    api.waitlist.mockReset();
  });

  it("books a member into a class that has already ended and says it is logged as important", async () => {
    const ended = slotAt(new Date(Date.now() - 3 * 3_600_000).toISOString());
    const { onAdded } = renderDialog(ended);

    await pickMaria();

    expect(await screen.findByTestId("add-to-class-ended", {}, WAIT)).toHaveTextContent(el.StaffWaitlist.endedHint);
    const confirm = screen.getByTestId("add-to-class-confirm");
    await waitFor(() => expect(confirm).toBeEnabled(), WAIT);
    fireEvent.click(confirm);

    await waitFor(() => expect(onAdded).toHaveBeenCalled(), WAIT);
    expect(api.place).toHaveBeenCalledWith("token", "member-1", { slot_id: "slot-1", from_booking_id: null });
    expect(api.waitlist).not.toHaveBeenCalled();
  }, 20_000);

  it("keeps the usual hint for a class that has not ended", async () => {
    renderDialog(slotAt(new Date(Date.now() + 3 * 3_600_000).toISOString()));

    await pickMaria();

    expect(await screen.findByText(el.StaffWaitlist.bookHint, {}, WAIT)).toBeInTheDocument();
    expect(screen.queryByTestId("add-to-class-ended")).not.toBeInTheDocument();
  }, 20_000);
});
