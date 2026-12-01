import { describe, expect, it } from "vitest";

import type { VaultGroup } from "@/api/account-training";
import type { WodArchiveItem } from "@/api/wod-archive";
import { archiveFiles, archiveFilterCount, archiveFolders, EMPTY_ARCHIVE_FILTER, matchesArchiveFilter } from "@/lib/wod-archive";

const item = (key: string, workoutId: string, at: string, extra: Partial<WodArchiveItem> = {}): WodArchiveItem => ({
  key,
  kind: key.startsWith("class") ? "class" : "assigned",
  at,
  provider_id: "org-1",
  workout: { id: workoutId, title: workoutId, type: "crossfit", types: ["crossfit"], families: ["functional"], icon: null },
  benchmark: null,
  class: null,
  reveal: { state: "open", opens_at: null, reason: null },
  done: false,
  pr: false,
  ...extra,
});

const group = (identity: string, workoutId: string | null, lastAt: string) =>
  ({
    identity,
    title: identity,
    workout_type: "running",
    benchmark: null,
    sources: [{ kind: "freeform", organization_id: null, name: null, former: false }],
    attempts: [{ master_workout_id: workoutId, types: ["running"] }],
    attempt_count: 1,
    last_at: lastAt,
  }) as unknown as VaultGroup;

describe("WOD archive (ADR-920)", () => {
  it("keeps given WODs and adds done workouts that are none of them", () => {
    const files = archiveFiles({ items: [item("assigned:a1", "w1", "2026-11-02T00:00:00Z")] }, [
      group("fran", "w1", "2026-11-03T00:00:00Z"),
      group("park run", null, "2026-10-01T00:00:00Z"),
    ]);
    expect(files.map((file) => file.key)).toEqual(["assigned:a1", "done:park run"]);
    expect(files[0].group?.identity).toBe("fran");
  });

  it("files by provider then month, a move into an own folder, a copy in both", () => {
    const files = archiveFiles(
      { items: [item("assigned:a1", "w1", "2026-11-02T00:00:00Z"), item("assigned:a2", "w2", "2026-10-02T00:00:00Z")] },
      [],
    );
    const roots = archiveFolders(
      files,
      {
        folders: [{ id: "f1", parent_id: null, name: "Legs", icon: null, position: 0 }],
        placements: [
          { item_key: "assigned:a1", folder_id: "f1" },
          { item_key: "assigned:a2", folder_id: "f1" },
          { item_key: "assigned:a2", folder_id: null },
        ],
        hidden: [],
      },
      () => "Box",
    );
    expect(roots.map((folder) => folder.id)).toEqual(["own:f1", "auto:org-1"]);
    expect(roots[0].count).toBe(2);
    expect(roots[1].folders.map((folder) => folder.month)).toEqual(["2026-10"]);
  });

  it("leaves hidden files out of folders, and filters any box of a group, every group", () => {
    const files = archiveFiles(
      { items: [item("assigned:a1", "w1", "2026-11-02T00:00:00Z", { done: true }), item("assigned:a2", "w2", "2026-11-03T00:00:00Z")] },
      [],
    );
    const roots = archiveFolders(files, { folders: [], placements: [], hidden: ["assigned:a2"] }, () => "Box");
    expect(roots[0].count).toBe(1);

    const hidden = new Set(["assigned:a2"]);
    const done = { ...EMPTY_ARCHIVE_FILTER, status: ["done" as const] };
    expect(files.filter((file) => matchesArchiveFilter(file, done, hidden)).map((file) => file.key)).toEqual(["assigned:a1"]);
    const all = { ...EMPTY_ARCHIVE_FILTER, status: ["done" as const, "todo" as const], hidden: true };
    expect(files.filter((file) => matchesArchiveFilter(file, all, hidden))).toHaveLength(2);
    expect(archiveFilterCount(all)).toBe(3);
    const strength = { ...EMPTY_ARCHIVE_FILTER, families: ["strength"] };
    expect(files.filter((file) => matchesArchiveFilter(file, strength, hidden))).toHaveLength(0);
  });
});
