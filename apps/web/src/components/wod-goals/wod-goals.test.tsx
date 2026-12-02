import { act, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import en from "../../../messages/en.json";
import type { MemberWorkoutGoals, StaffWorkoutGoalsResponse } from "@/api/wod-goals";

import { FeltStep } from "./FeltStep";
import { FeltSummaryView } from "./FeltSummaryCard";
import { WodGoalsDefaultSetting } from "./WodGoalsDefaultSetting";
import { applyPick, cycleEntry } from "./MusclePickerSheet";
import { WodGoalsEditorPanel } from "./WodGoalsEditorPanel";
import { WodGoalsStripView } from "./WodGoalsStrip";

const apiRequest = vi.fn();
vi.mock("@/api/client", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/api/client")>()),
  apiRequest: (...args: unknown[]) => apiRequest(...args),
}));
const push = vi.fn();
vi.mock("next/navigation", () => ({ useRouter: () => ({ push, replace: vi.fn() }) }));
vi.mock("@/components/session-provider", () => ({ useSession: () => ({ tokens: { access_token: "token" } }) }));
vi.mock("@/lib/anatomy/renderer/figure-controller", () => ({ createFigure: () => new Promise(() => undefined) }));
vi.mock("@/lib/anatomy/renderer/thumbs", () => ({ renderThumb: () => new Promise(() => undefined) }));

function wrap(ui: React.ReactNode) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={client}>
      <NextIntlClientProvider locale="en" messages={en}>
        {ui}
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
}

const muscles = [
  { id: "quadriceps", role: "primary" as const },
  { id: "glutes", role: "secondary" as const },
];

function staffResponse(saved = false): StaffWorkoutGoalsResponse {
  return {
    goals: {
      workout_id: "w-1",
      saved,
      inherited_from: null,
      muscles,
      qualities: ["stamina"],
      stimulus: null,
      visible_to_members: false,
      source: "suggested",
      taxonomy_version: 1,
      updated_by_id: null,
      updated_at: null,
    },
    suggestion: { muscles, qualities: ["stamina"], matched_exercises: 3, unmatched_exercises: 1, taxonomy_version: 1 },
  };
}

beforeEach(() => apiRequest.mockReset());
afterEach(() => vi.useRealTimers());

describe("WodGoalsEditorPanel", () => {
  it("shows the suggestion, saves edits, cycles roles and resets to the suggestion", async () => {
    const puts: unknown[] = [];
    apiRequest.mockImplementation(async (path: string, options?: { method?: string; body?: unknown }) => {
      if (options?.method === "PUT") {
        puts.push(options.body);
        return { ...staffResponse(true), goals: { ...staffResponse(true).goals, ...(options.body as object) } };
      }
      return staffResponse();
    });
    wrap(<WodGoalsEditorPanel workoutId="w-1" timeDomainSeconds={420} />);

    expect(await screen.findByText("Suggested from 3 exercises · 1 exercise not matched")).toBeInTheDocument();
    expect(screen.queryByText(/not saved yet/)).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Reset to suggestion" })).toBeDisabled();
    expect(apiRequest).toHaveBeenCalledWith("/admin/workouts/w-1/goals", { token: "token" });

    // Tapping a chip cycles its role: primary → secondary.
    fireEvent.click(screen.getByRole("button", { name: "Quadriceps, Primary. Tap to change the role." }));
    expect(screen.getByRole("button", { name: "Quadriceps, Secondary. Tap to change the role." })).toBeInTheDocument();
    await waitFor(() => expect(puts).toHaveLength(1), { timeout: 3000 });
    expect(puts[0]).toEqual({
      muscles: [
        { id: "quadriceps", role: "secondary" },
        { id: "glutes", role: "secondary" },
      ],
      qualities: ["stamina"],
      stimulus: null,
      visible_to_members: false,
    });

    fireEvent.click(screen.getByRole("button", { name: "Reset to suggestion" }));
    expect(screen.getByRole("button", { name: "Quadriceps, Primary. Tap to change the role." })).toBeInTheDocument();

    fireEvent.click(screen.getByRole("checkbox", { name: "Show goals to box members" }));
    fireEvent.click(screen.getByRole("button", { name: "7′" }));
    await waitFor(() => expect(puts).toHaveLength(2), { timeout: 3000 });
    expect(puts[1]).toMatchObject({ muscles, visible_to_members: true, stimulus: "7′" });
  });

  it("asks for a draft first", () => {
    wrap(<WodGoalsEditorPanel workoutId={null} />);
    expect(screen.getByText("Goals appear once the draft is saved.")).toBeInTheDocument();
  });
});

describe("WodGoalsStripView", () => {
  const goals: MemberWorkoutGoals = {
    workout_id: "w-1",
    muscles: [...muscles, { id: "erector-spinae", role: "stabilizer" }],
    qualities: ["stamina", "power"],
    stimulus: "fast, unbroken",
    taxonomy_version: 1,
    updated_at: "2026-10-21T10:00:00Z",
  };

  it("renders nothing without goals", () => {
    const { container } = wrap(<WodGoalsStripView goals={null} />);
    expect(container).toBeEmptyDOMElement();
  });

  it("shows one quiet row per kind and opens the sheet with every role", async () => {
    // The atlas step reads the box's exercises of the muscle opened.
    apiRequest.mockImplementation(async (path?: string) => (String(path).startsWith("/anatomy/nodes/") ? { node_id: "glutes", videos_included: true, exercises: [] } : {}));
    wrap(<WodGoalsStripView goals={goals} />);
    const block = screen.getByTestId("wod-goals-strip");
    expect(block).toHaveAccessibleName("Goals");
    // ADR-731: every muscle, one dropdown per role under the atlas; the lists stay closed.
    expect(within(block).queryByText("Quadriceps")).toBeNull();
    const primary = within(block).getByTestId("wod-goals-role-primary");
    expect(primary).toHaveTextContent("Primary");
    expect(primary).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(primary);
    expect(primary).toHaveAttribute("aria-expanded", "true");
    expect(screen.getByRole("dialog", { name: "Primary" })).toHaveTextContent("Quadriceps");
    // Another chip closes the first and opens its own list.
    const stabilizer = within(block).getByTestId("wod-goals-role-stabilizer");
    fireEvent.pointerDown(stabilizer);
    fireEvent.click(stabilizer);
    expect(screen.queryByRole("dialog", { name: "Primary" })).toBeNull();
    expect(screen.getByRole("dialog", { name: "Stabilizing" })).toHaveTextContent("Erector spinae");
    fireEvent.click(stabilizer);
    expect(screen.queryByRole("dialog", { name: "Stabilizing" })).toBeNull();
    expect(screen.getByText("Qualities").nextElementSibling).toHaveTextContent("Stamina · Power");
    expect(screen.getByText("Stimulus").nextElementSibling).toHaveTextContent("fast, unbroken");
    fireEvent.click(screen.getByRole("button", { name: "See the goals" }));
    const sheet = screen.getByRole("dialog", { name: "Workout goals" });
    expect(sheet).toHaveTextContent("Erector spinae");
    expect(sheet).toHaveTextContent("Stabilizing");
    // ADR-670: the atlas opens inside the same sheet, never another page.
    fireEvent.click(screen.getByTestId("wod-goals-atlas-link"));
    const atlas = await screen.findByRole("dialog", { name: "Anatomy atlas" });
    expect(push).not.toHaveBeenCalled();
    expect(within(atlas).getByTestId("wod-atlas-title")).toHaveTextContent("Muscles in this WOD");
    const list = within(atlas).getByTestId("atlas-wod-muscles");
    expect(list).toHaveTextContent("Quadriceps");
    expect(list).toHaveTextContent("Glutes");
    expect(list).toHaveTextContent("Erector spinae");
    // A member's sheet links to their own atlas in the Ημερολόγιο, with the WOD.
    expect(within(atlas).getByTestId("wod-atlas-full")).toHaveAttribute(
      "href",
      "/journal/atlas?primary=quadriceps&secondary=glutes&stabilizer=erector-spinae",
    );
    fireEvent.click(within(atlas).getByTestId("wod-goals-atlas-back"));
    // A muscle opens the atlas on it.
    fireEvent.click(await screen.findByRole("button", { name: "Open Glutes in the atlas" }));
    const opened = await screen.findByRole("dialog", { name: "Anatomy atlas" });
    expect(within(opened).getByTestId("wod-atlas-title")).toHaveTextContent("Glutes");
    expect(within(opened).getByTestId("atlas-wod-role")).toHaveTextContent("In this WOD: Secondary");
    // The thumbnail turns visible in a microtask; let it inside act.
    await act(async () => {});
  });

  it("leaves out a row without a value, and the figure without muscles", () => {
    wrap(<WodGoalsStripView goals={{ ...goals, muscles: [], qualities: [], stimulus: "steady" }} />);
    expect(screen.queryByText("Muscles")).toBeNull();
    expect(screen.queryByText("Qualities")).toBeNull();
    expect(screen.getByText("steady")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "See the goals" })).toBeNull();
  });
});

describe("FeltStep", () => {
  it("saves what the member felt", async () => {
    const saved: unknown[] = [];
    apiRequest.mockImplementation(async (path: string, options?: { method?: string; body?: unknown }) => {
      if (options?.method === "PUT") {
        saved.push([path, options.body]);
        return {};
      }
      return {
        entry_kind: "execution",
        entry_id: "e-1",
        voided: false,
        goals: { workout_id: "w-1", muscles, qualities: ["stamina"], stimulus: null, taxonomy_version: 1, updated_at: "2026-10-21T10:00:00Z" },
        feedback: null,
      };
    });
    const onDone = vi.fn();
    wrap(<FeltStep entryKind="execution" entryId="e-1" layout="inline" onDone={onDone} />);

    fireEvent.click(await screen.findByRole("button", { name: "Glutes" }));
    fireEvent.click(screen.getByRole("button", { name: "Stamina" }));
    expect(screen.getByRole("button", { name: /Glutes/ })).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(screen.getByRole("button", { name: "Save" }));

    await waitFor(() => expect(onDone).toHaveBeenCalledWith(true));
    expect(saved).toEqual([["/me/goal-feedback/execution/e-1", { felt_muscles: ["glutes"], felt_qualities: ["stamina"] }]]);
  });

  function noGoals(feltPrompt: boolean) {
    apiRequest.mockImplementation(async (path: string) =>
      path === "/me/body/settings"
        ? { settings: { felt_prompt_without_goals: feltPrompt }, catalog: [] }
        : { entry_kind: "training_log", entry_id: "l-1", voided: false, goals: null, feedback: null },
    );
  }

  it("offers the body alone when the workout has no goals, and skips", async () => {
    noGoals(true);
    const onDone = vi.fn();
    wrap(<FeltStep entryKind="training_log" entryId="l-1" layout="inline" onDone={onDone} />);
    expect(await screen.findByText("Optional: mark on the body where you felt it.")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "+ Something else" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Skip" }));
    expect(onDone).toHaveBeenCalledWith(false);
  });

  it("skips a workout without goals when the member turned the prompt off", async () => {
    noGoals(false);
    const onDone = vi.fn();
    wrap(<FeltStep entryKind="training_log" entryId="l-1" layout="inline" onDone={onDone} />);
    await waitFor(() => expect(onDone).toHaveBeenCalledWith(false));
    expect(screen.queryByText("Optional: mark on the body where you felt it.")).not.toBeInTheDocument();
  });
});

describe("FeltSummaryView", () => {
  const base = { workout_id: "w-1", entries: 2, shown: false, felt_muscles: [], felt_qualities: [], goals_not_felt: [] };

  it("keeps counts back below three entries", () => {
    wrap(<FeltSummaryView summary={base} />);
    expect(screen.getByText("2 entries")).toBeInTheDocument();
    expect(screen.getByText("Shown from 3 entries.")).toBeInTheDocument();
  });

  it("lists felt groups and qualities with counts and the goals nobody felt", () => {
    wrap(
      <FeltSummaryView
        summary={{
          ...base,
          entries: 12,
          shown: true,
          felt_muscles: [{ id: "latissimus-dorsi", count: 9 }],
          felt_qualities: [{ id: "stamina", count: 4 }],
          goals_not_felt: ["glutes", "hamstrings"],
        }}
      />,
    );
    const card = screen.getByRole("region", { name: "What they felt" });
    expect(card).toHaveTextContent("12 entries");
    expect(card).toHaveTextContent("Latissimus dorsi9");
    expect(card).toHaveTextContent("Stamina4");
    expect(card).toHaveTextContent("Goals nobody felt: Glutes and Hamstrings");
  });
});

describe("inherited goals", () => {
  it("notes goals from the base workout and keeps them off the suggestion", async () => {
    apiRequest.mockImplementation(async () => ({
      ...staffResponse(false),
      goals: { ...staffResponse(false).goals, inherited_from: "base-1", visible_to_members: true },
    }));
    wrap(<WodGoalsEditorPanel workoutId="variant-1" />);
    expect(await screen.findByText("From the base workout")).toBeInTheDocument();
    expect(screen.queryByText(/not saved yet/)).not.toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Show goals to box members" })).toBeChecked();
  });
});

describe("WodGoalsDefaultSetting", () => {
  it("saves the gym default", async () => {
    apiRequest.mockImplementation(async (_path: string, options?: { method?: string; body?: { workouts: { wod_goals_visible_by_default: boolean } } }) => ({
      workouts: { wod_goals_visible_by_default: options?.method === "PATCH" ? options.body!.workouts.wod_goals_visible_by_default : false },
    }));
    wrap(<WodGoalsDefaultSetting token="token" />);
    const toggle = await screen.findByRole("switch", { name: /Goals visible by default/ });
    expect(toggle).not.toBeChecked();
    fireEvent.click(toggle);
    await waitFor(() => expect(toggle).toBeChecked());
    expect(apiRequest).toHaveBeenCalledWith("/admin/settings", { method: "PATCH", token: "token", body: { workouts: { wod_goals_visible_by_default: true } } });
  });
});

describe("picker taps", () => {
  const roles = ["primary", "secondary", "stabilizer"] as const;

  it("adds a group, refines it to a head and cycles on long press", () => {
    let entries = applyPick([], [...roles], "deltoid", "group", false);
    expect(entries).toEqual([{ id: "deltoid", role: "primary" }]);
    entries = applyPick([{ id: "deltoid", role: "secondary" }], [...roles], "deltoid-anterior", "head", false);
    expect(entries).toEqual([{ id: "deltoid-anterior", role: "secondary" }]);
    entries = applyPick(entries, [...roles], "deltoid-anterior", "head", true);
    expect(entries).toEqual([{ id: "deltoid-anterior", role: "stabilizer" }]);
    expect(applyPick(entries, [...roles], "deltoid-anterior", "head", true)).toEqual([]);
    expect(cycleEntry(["felt"], "felt")).toBeNull();
  });
});
