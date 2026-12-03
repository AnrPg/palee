import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { NextIntlClientProvider } from "next-intl";
import { beforeEach, describe, expect, it, vi } from "vitest";

import en from "../../../messages/en.json";

const state = vi.hoisted(() => ({
  saved: { disciplines: [] as Array<{ key: string; level: string | null }>, others: [] as Array<{ name: string; group: string | null; level: string | null }> },
  popular: ["crossfit", "yoga"] as string[],
  save: vi.fn(),
}));

vi.mock("@/components/session-provider", () => ({
  useSession: () => ({ tokens: { access_token: "tok" }, currentUser: { id: "u1" } }),
}));
vi.mock("@/api/interests", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/api/interests")>()),
  fetchMyInterests: () => Promise.resolve(state.saved),
  fetchInterestsCatalogue: () =>
    Promise.resolve({
      groups: [
        { key: "functional", items: ["crossfit", "hyrox"] },
        { key: "mind_body", items: ["yoga", "pilates"] },
        { key: "aquatic", items: ["swimming"] },
        { key: "outdoor", items: ["padel_tennis"] },
      ],
      additions: [{ key: "padel_tennis", family: "outdoor", labels: { en: "Padel", el: "Πάντελ" } }],
      popular: state.popular,
    }),
  saveMyInterests: (_token: string, body: unknown) => {
    state.save(body);
    return Promise.resolve(body);
  },
}));

import { InterestsEditor } from "./InterestsEditor";

function renderEditor(onSaved = vi.fn()) {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } })}>
      <NextIntlClientProvider locale="en" messages={en}>
        <InterestsEditor onSaved={onSaved} renderActions={({ save }) => <button type="button" onClick={save}>save-picks</button>} />
      </NextIntlClientProvider>
    </QueryClientProvider>,
  );
  return onSaved;
}

// The popular sports show once the catalogue query resolves. The file's first render is cold
// (jsdom, React Query, next-intl), and on a loaded CI runner it can take longer than findBy's 1 s.
const catalogueShown = () => screen.findByRole("button", { name: en.BoxTags.discipline.crossfit }, { timeout: 5_000 });

const search = () => screen.getByRole("combobox", { name: en.FirstRun.searchLabel });

beforeEach(() => {
  state.saved = { disciplines: [], others: [] };
  state.popular = ["crossfit", "yoga"];
  state.save.mockReset();
});

describe("InterestsEditor (ADR-950)", () => {
  it("finds a sport in another language, picks several, each with its own level", async () => {
    renderEditor();
    await catalogueShown();

    fireEvent.change(search(), { target: { value: "natation" } });
    fireEvent.click(await screen.findByRole("option", { name: new RegExp(en.BoxTags.discipline.swimming) }));
    fireEvent.click(screen.getByRole("button", { name: en.BoxTags.discipline.crossfit }));

    const swimming = screen.getByRole("group", { name: "Level in Swimming" });
    fireEvent.click(within(swimming).getByRole("button", { name: en.Partners.level_advanced }));

    fireEvent.click(screen.getByRole("button", { name: "save-picks" }));
    await waitFor(() =>
      expect(state.save).toHaveBeenCalledWith({
        disciplines: [
          { key: "swimming", level: "advanced" },
          { key: "crossfit", level: null },
        ],
        others: [],
      }),
    );
  });

  it("Enter picks the first suggestion and Backspace in an empty field removes the last pick", async () => {
    renderEditor();
    await catalogueShown();

    fireEvent.change(search(), { target: { value: "yog" } });
    await screen.findByRole("option", { name: new RegExp(en.BoxTags.discipline.yoga) });
    fireEvent.keyDown(search(), { key: "Enter" });
    expect(screen.getByRole("group", { name: "Level in Yoga" })).toBeTruthy();

    fireEvent.keyDown(search(), { key: "Backspace" });
    expect(screen.queryByRole("group", { name: "Level in Yoga" })).toBeNull();
  });

  it("a name the list lacks becomes «Other», with a group only if the person picks one", async () => {
    renderEditor();
    await catalogueShown();

    fireEvent.change(search(), { target: { value: "underwater hockey" } });
    expect(await screen.findByText(en.FirstRun.noMatch)).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: en.BoxTags.group.aquatic }));

    fireEvent.change(search(), { target: { value: "sumo" } });
    fireEvent.click(await screen.findByRole("button", { name: "Add “sumo”" }));

    expect(screen.getByText("Other: underwater hockey · Water")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "save-picks" }));
    await waitFor(() =>
      expect(state.save).toHaveBeenCalledWith({
        disciplines: [],
        others: [
          { name: "underwater hockey", group: "aquatic", level: null },
          { name: "sumo", group: null, level: null },
        ],
      }),
    );
  });

  it("the Palee team's additions are named and found by their own labels", async () => {
    renderEditor();
    fireEvent.click(await screen.findByRole("button", { name: /All sports \(6\)/ }));
    expect(screen.getByRole("button", { name: "Padel" })).toBeTruthy();

    fireEvent.change(search(), { target: { value: "πάντελ" } });
    expect(await screen.findByRole("option", { name: /Padel/ })).toBeTruthy();
  });

  it("shows the whole list when nothing is popular yet, and saves nothing when nothing changed", async () => {
    state.popular = [];
    const onSaved = renderEditor();
    expect(await screen.findByRole("button", { name: en.BoxTags.discipline.hyrox })).toBeTruthy();
    expect(screen.queryByRole("button", { name: /All sports/ })).toBeNull();

    fireEvent.click(screen.getByRole("button", { name: "save-picks" }));
    expect(onSaved).toHaveBeenCalled();
    expect(state.save).not.toHaveBeenCalled();
  });
});
