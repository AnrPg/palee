import type { VaultGroup } from "@/api/account-training";
import type { WodArchive, WodArchiveFolder, WodArchiveItem, WodArchiveReveal } from "@/api/wod-archive";
import { sourceToken } from "@/lib/provider-sources";
import { workoutTypeFamily } from "@/lib/workout-types";

/**
 * ADR-920: the «Αρχείο WOD» as files and folders (ANR picks 2026-12-01).
 *
 * One archive for everything (pick 1A): the WODs the person was given
 * (`class`, `assigned`) and the workouts they did that came from neither
 * (`done`, the Vault's groups). Folders: their own, then automatic ones by
 * provider, then month (pick 2A). Filters live on their own page in groups
 * of checkboxes: any box of a group matches, every group must match.
 */
export type ArchiveFile = {
  key: string;
  kind: "class" | "assigned" | "done";
  title: string | null;
  type: string | null;
  types: string[];
  families: string[];
  icon: string | null;
  /** ISO date-time the file belongs to (the class, the programme day, the last attempt). */
  at: string;
  /** A provider's organization id, or `freeform` / `device`. */
  source: string;
  classTypeName: string | null;
  className: string | null;
  benchmark: string | null;
  done: boolean;
  pr: boolean;
  reveal: WodArchiveReveal | null;
  workoutId: string | null;
  /** The attempts of this workout (a `done` file, or a given WOD done before). */
  group: VaultGroup | null;
};

export type ArchiveFolder = {
  /** `own:<id>`, `auto:<source>` or `auto:<source>/<yyyy-mm>`. */
  id: string;
  kind: "own" | "source" | "month";
  name: string;
  icon: string | null;
  /** The source of an automatic folder; the month as `yyyy-mm`. */
  source?: string;
  month?: string;
  ownId?: string;
  folders: ArchiveFolder[];
  files: ArchiveFile[];
  /** Files here and in every folder below. */
  count: number;
};

export type ArchiveViewMode = "folders" | "tiles" | "list";
export const ARCHIVE_VIEW_MODES: readonly ArchiveViewMode[] = ["folders", "tiles", "list"];

export type ArchiveFilter = {
  week: boolean;
  from: string | null;
  to: string | null;
  status: Array<"todo" | "done" | "pr">;
  sources: string[];
  classTypes: string[];
  families: string[];
  benchmark: boolean;
  hidden: boolean;
};

export const EMPTY_ARCHIVE_FILTER: ArchiveFilter = {
  week: false,
  from: null,
  to: null,
  status: [],
  sources: [],
  classTypes: [],
  families: [],
  benchmark: false,
  hidden: false,
};

export function archiveFilterCount(filter: ArchiveFilter) {
  return (
    Number(filter.week) +
    Number(Boolean(filter.from)) +
    Number(Boolean(filter.to)) +
    filter.status.length +
    filter.sources.length +
    filter.classTypes.length +
    filter.families.length +
    Number(filter.benchmark) +
    Number(filter.hidden)
  );
}

function fromItem(item: WodArchiveItem, group: VaultGroup | null): ArchiveFile {
  return {
    key: item.key,
    kind: item.kind,
    title: item.workout.title,
    type: item.workout.type,
    types: item.workout.types,
    families: item.workout.families,
    icon: item.workout.icon,
    at: item.at,
    source: item.provider_id,
    classTypeName: item.class?.class_type_name ?? null,
    className: item.class?.name ?? null,
    benchmark: item.benchmark,
    done: item.done,
    pr: item.pr,
    reveal: item.reveal,
    workoutId: item.workout.id,
    group,
  };
}

function fromGroup(group: VaultGroup): ArchiveFile {
  const source = group.sources[0];
  return {
    key: `done:${group.identity}`,
    kind: "done",
    title: group.title,
    type: group.workout_type ?? null,
    types: group.workout_type ? [group.workout_type] : [],
    families: [],
    icon: null,
    at: group.last_at,
    source: source ? sourceToken(source) : "freeform",
    classTypeName: null,
    className: null,
    benchmark: group.benchmark ?? null,
    done: true,
    pr: false,
    reveal: null,
    workoutId: null,
    group,
  };
}

/** Every file of the archive: given WODs, then done workouts that are not one of them. */
export function archiveFiles(archive: Pick<WodArchive, "items">, groups: VaultGroup[]): ArchiveFile[] {
  const groupOfWorkout = new Map<string, VaultGroup>();
  for (const group of groups)
    for (const attempt of group.attempts)
      if (attempt.master_workout_id && !groupOfWorkout.has(attempt.master_workout_id)) groupOfWorkout.set(attempt.master_workout_id, group);

  const given = archive.items.map((item) => fromItem(item, groupOfWorkout.get(item.workout.id) ?? null));
  const givenWorkouts = new Set(archive.items.map((item) => item.workout.id));
  const doneOnly = groups
    .filter((group) => !group.attempts.some((attempt) => attempt.master_workout_id && givenWorkouts.has(attempt.master_workout_id)))
    .map(fromGroup);
  return [...given, ...doneOnly].sort((a, b) => b.at.localeCompare(a.at));
}

function monthOf(at: string) {
  return at.slice(0, 7);
}

function familiesOf(file: ArchiveFile) {
  if (file.families.length) return file.families;
  return [...new Set(file.types.map((type) => workoutTypeFamily(type)).filter((family): family is NonNullable<typeof family> => Boolean(family)))];
}

function startOfWeek(now: Date) {
  const day = new Date(Date.UTC(now.getFullYear(), now.getMonth(), now.getDate()));
  const offset = (day.getUTCDay() + 6) % 7;
  day.setUTCDate(day.getUTCDate() - offset);
  return day.toISOString().slice(0, 10);
}

/** Whether a file passes the filter: any box of a group, every group (hidden files only with «Κρυμμένα»). */
export function matchesArchiveFilter(file: ArchiveFile, filter: ArchiveFilter, hidden: ReadonlySet<string>, now = new Date()) {
  if (hidden.has(file.key) && !filter.hidden) return false;
  const day = file.at.slice(0, 10);
  if (filter.week) {
    const start = startOfWeek(now);
    const end = new Date(`${start}T00:00:00Z`);
    end.setUTCDate(end.getUTCDate() + 7);
    if (day < start || day >= end.toISOString().slice(0, 10)) return false;
  }
  if (filter.from && day < filter.from) return false;
  if (filter.to && day > filter.to) return false;
  if (
    filter.status.length &&
    !filter.status.some((status) => (status === "done" ? file.done : status === "todo" ? !file.done : file.pr))
  )
    return false;
  if (filter.sources.length && !filter.sources.includes(file.source)) return false;
  if (filter.classTypes.length && !(file.classTypeName && filter.classTypes.includes(file.classTypeName))) return false;
  if (filter.families.length && !familiesOf(file).some((family) => filter.families.includes(family))) return false;
  if (filter.benchmark && !file.benchmark) return false;
  return true;
}

/**
 * The folder tree: the person's own folders first (nested), then one folder
 * per provider with its months, newest first. A file the person moved sits
 * in their folder; a copy also stays in its automatic folder. Hidden files
 * are left out.
 */
export function archiveFolders(
  files: ArchiveFile[],
  arrangement: { folders: WodArchiveFolder[]; placements: Array<{ item_key: string; folder_id: string | null }>; hidden: string[] },
  sourceName: (source: string) => string,
): ArchiveFolder[] {
  const hidden = new Set(arrangement.hidden);
  const placed = new Map<string, Array<string | null>>();
  for (const placement of arrangement.placements) placed.set(placement.item_key, [...(placed.get(placement.item_key) ?? []), placement.folder_id]);

  const own = new Map<string, ArchiveFolder>(
    arrangement.folders.map((folder) => [
      folder.id,
      { id: `own:${folder.id}`, kind: "own", name: folder.name, icon: folder.icon, ownId: folder.id, folders: [], files: [], count: 0 },
    ]),
  );
  const sources = new Map<string, ArchiveFolder>();

  for (const file of files) {
    if (hidden.has(file.key)) continue;
    const places = placed.get(file.key) ?? [null];
    const ownPlaces = places.filter((place): place is string => Boolean(place) && own.has(place!));
    for (const place of ownPlaces) own.get(place)!.files.push(file);
    if (ownPlaces.length === 0 || places.includes(null)) {
      const sourceId = `auto:${file.source}`;
      const source =
        sources.get(sourceId) ??
        ({ id: sourceId, kind: "source", name: sourceName(file.source), icon: null, source: file.source, folders: [], files: [], count: 0 } satisfies ArchiveFolder);
      sources.set(sourceId, source);
      const month = monthOf(file.at);
      let monthFolder = source.folders.find((folder) => folder.month === month);
      if (!monthFolder) {
        monthFolder = { id: `${sourceId}/${month}`, kind: "month", name: month, icon: null, source: file.source, month, folders: [], files: [], count: 0 };
        source.folders.push(monthFolder);
      }
      monthFolder.files.push(file);
    }
  }

  const roots: ArchiveFolder[] = [];
  const byPosition = [...arrangement.folders].sort((a, b) => a.position - b.position || a.name.localeCompare(b.name));
  for (const folder of byPosition) {
    const node = own.get(folder.id)!;
    const parent = folder.parent_id ? own.get(folder.parent_id) : undefined;
    if (parent) parent.folders.push(node);
    else roots.push(node);
  }

  const providers = [...sources.values()];
  for (const provider of providers) provider.folders.sort((a, b) => (b.month ?? "").localeCompare(a.month ?? ""));
  providers.sort((a, b) => a.name.localeCompare(b.name));

  const all = [...roots, ...providers];
  const count = (folder: ArchiveFolder): number => {
    folder.count = folder.files.length + folder.folders.reduce((sum, child) => sum + count(child), 0);
    return folder.count;
  };
  all.forEach(count);
  return all;
}

/** The folders along a path of ids, outermost first; stops at the first id that is gone. */
export function archiveTrail(roots: ArchiveFolder[], path: string[]): ArchiveFolder[] {
  const trail: ArchiveFolder[] = [];
  let level = roots;
  for (const id of path) {
    const folder = level.find((candidate) => candidate.id === id);
    if (!folder) break;
    trail.push(folder);
    level = folder.folders;
  }
  return trail;
}

/** Own folder ids of a folder and every folder below it (a folder never moves into these). */
export function ownSubtree(folders: WodArchiveFolder[], id: string) {
  const ids = new Set([id]);
  let grew = true;
  while (grew) {
    grew = false;
    for (const folder of folders)
      if (folder.parent_id && ids.has(folder.parent_id) && !ids.has(folder.id)) {
        ids.add(folder.id);
        grew = true;
      }
  }
  return ids;
}

/** «Ανοίγει στις …» is shown for a locked file with a time; a locked file without one says why. */
export function isLocked(file: Pick<ArchiveFile, "reveal">) {
  return file.reveal?.state === "locked";
}
