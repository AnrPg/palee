import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { NextIntlClientProvider } from "next-intl";
import { beforeEach, describe, expect, it, vi } from "vitest";

import el from "../../../../messages/el.json";

import { ApiError } from "@/api/client";
import type { CancellationWindow, ScheduleBooking } from "@/api/schedule";

import { CancelBookingDialog, cutoffUnit } from "./CancelBookingDialog";

const api = vi.hoisted(() => ({
  window: null as CancellationWindow | null,
  cancel: vi.fn(),
}));

vi.mock("@/api/schedule", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@/api/schedule")>();
  return {
    ...actual,
    staffCancellationWindow: () => Promise.resolve(api.window),
    staffCancelBooking: (...args: unknown[]) => api.cancel(...args),
  };
});

const booking = {
  id: "booking-1",
  user_id: "member-1",
  status: "approved",
} as ScheduleBooking;

function renderDialog(onCancelled = vi.fn(), onClose = vi.fn()) {
  render(
    <NextIntlClientProvider locale="el" messages={el} timeZone="Europe/Athens">
      <CancelBookingDialog
        booking={booking}
        name="Μαρία"
        accessToken="token"
        timeZone="Europe/Athens"
        onClose={onClose}
        onCancelled={onCancelled}
      />
    </NextIntlClientProvider>,
  );
  return { onCancelled, onClose };
}

describe("CancelBookingDialog (ADR-904)", () => {
  beforeEach(() => {
    api.cancel.mockReset();
    api.cancel.mockResolvedValue({ deadlineOverridden: false });
  });

  it("before the cutoff asks once and cancels without an override", async () => {
    api.window = {
      late: false,
      cutoff_minutes: 120,
      deadline: "2026-12-01T16:00:00Z",
    };
    const { onCancelled, onClose } = renderDialog();

    expect(await screen.findByText("Να ακυρωθεί η κράτηση: Μαρία;")).toBeTruthy();
    expect(screen.queryByTestId("class-cancel-booking-late")).toBeNull();
    fireEvent.click(screen.getByTestId("class-cancel-booking-confirm"));

    await waitFor(() => expect(onCancelled).toHaveBeenCalled());
    expect(api.cancel).toHaveBeenCalledWith("token", "booking-1", false);
    expect(onClose).toHaveBeenCalled();
  });

  it("past the cutoff names the rule and asks to override it", async () => {
    api.window = {
      late: true,
      cutoff_minutes: 120,
      deadline: "2026-12-01T16:00:00Z",
    };
    renderDialog();

    const rule = await screen.findByTestId("class-cancel-booking-late");
    expect(rule.textContent).toContain("Οι ακυρώσεις δεν επιτρέπονται 2 ώρες πριν από την έναρξη");
    expect(rule.textContent).toContain("18:00");
    expect(screen.getByText("Θέλεις να παρακάμψεις τον κανόνα και να ακυρώσεις την κράτηση: Μαρία;")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Παράκαμψη και ακύρωση" }));

    await waitFor(() => expect(api.cancel).toHaveBeenCalledWith("token", "booking-1", true));
  });

  it("turns into the override question when the cutoff passes meanwhile", async () => {
    api.window = {
      late: false,
      cutoff_minutes: 30,
      deadline: "2026-12-01T17:30:00Z",
    };
    api.cancel.mockRejectedValueOnce(
      new ApiError(409, "late", {
        code: "cancellation_deadline_passed",
        details: {
          late: true,
          cutoff_minutes: 30,
          deadline: "2026-12-01T17:30:00Z",
        },
      }),
    );
    const { onCancelled } = renderDialog();

    fireEvent.click(await screen.findByTestId("class-cancel-booking-confirm"));
    expect((await screen.findByTestId("class-cancel-booking-late")).textContent).toContain("30 λεπτά");
    expect(onCancelled).not.toHaveBeenCalled();
  });

  it("says the cutoff in hours when whole, else in minutes", () => {
    expect(cutoffUnit(720)).toEqual({ unit: "hours", count: 12 });
    expect(cutoffUnit(90)).toEqual({ unit: "minutes", count: 90 });
  });
});
