import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import type { ReactNode } from "react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { ApiError } from "@/api/client";
import { fetchClassFeel, fetchExecutionClassFeel, putClassFeel, putExecutionClassFeel } from "@/api/class-moments";

import { ClassFeelRow, ClassFeelStep, StarterChips } from "./ClassFeel";

vi.mock("next-intl", () => ({ useTranslations: () => (key: string) => key }));
vi.mock("@/components/session-provider", () => ({ useSession: () => ({ tokens: { access_token: "t" } }) }));
vi.mock("@/api/class-moments", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/api/class-moments")>()),
  fetchClassFeel: vi.fn(),
  putClassFeel: vi.fn(),
  fetchExecutionClassFeel: vi.fn(),
  putExecutionClassFeel: vi.fn(),
}));

function wrap(children: ReactNode) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return <QueryClientProvider client={client}>{children}</QueryClientProvider>;
}

const answer = (feel: number | null) => ({ feel, note_id: feel ? "n-1" : null, scheduled_class_id: "c-1" });

describe("ADR-850 «Πώς πήγε;»", () => {
  beforeEach(() => vi.clearAllMocks());

  it("the finish wizard's step saves with one tap and goes on", async () => {
    vi.mocked(fetchExecutionClassFeel).mockResolvedValue(answer(null));
    vi.mocked(putExecutionClassFeel).mockResolvedValue(answer(3));
    const onDone = vi.fn();
    render(wrap(<ClassFeelStep executionId="e-1" onDone={onDone} />));

    fireEvent.click(await screen.findByRole("radio", { name: /feel.great/ }));
    await waitFor(() => expect(onDone).toHaveBeenCalledTimes(1));
    expect(putExecutionClassFeel).toHaveBeenCalledWith("t", "e-1", 3);
  });

  it("a run that is not of a class, or already answered, goes straight on", async () => {
    vi.mocked(fetchExecutionClassFeel).mockRejectedValueOnce(new ApiError(404, "Not found", {} as never));
    const notClass = vi.fn();
    render(wrap(<ClassFeelStep executionId="e-2" onDone={notClass} />));
    await waitFor(() => expect(notClass).toHaveBeenCalledTimes(1));

    vi.mocked(fetchExecutionClassFeel).mockResolvedValueOnce(answer(2));
    const answered = vi.fn();
    render(wrap(<ClassFeelStep executionId="e-3" onDone={answered} />));
    await waitFor(() => expect(answered).toHaveBeenCalledTimes(1));
    expect(putExecutionClassFeel).not.toHaveBeenCalled();
  });

  it("the class's entry shows the answer and changes it", async () => {
    vi.mocked(fetchClassFeel).mockResolvedValue(answer(1));
    vi.mocked(putClassFeel).mockResolvedValue(answer(2));
    render(wrap(<ClassFeelRow token="t" classId="c-1" />));

    await waitFor(() => expect(screen.getByRole("radio", { name: /feel.tough/ })).toHaveAttribute("aria-checked", "true"));
    fireEvent.click(screen.getByRole("radio", { name: /feel.good/ }));
    await waitFor(() => expect(screen.getByRole("radio", { name: /feel.good/ })).toHaveAttribute("aria-checked", "true"));
    expect(putClassFeel).toHaveBeenCalledWith("t", "c-1", 2);
  });

  it("offers the four starters", () => {
    const onPick = vi.fn();
    render(<StarterChips onPick={onPick} />);
    const chips = screen.getAllByRole("button");
    expect(chips).toHaveLength(4);
    fireEvent.click(chips[0]);
    expect(onPick).toHaveBeenCalledWith("starters.wentWell");
  });
});
