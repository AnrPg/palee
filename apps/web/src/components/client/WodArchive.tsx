"use client";

import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import { fetchWorkoutAt } from "@/api/workouts";
import { ACCOUNT_VAULT_KEY, asTrainingHistoryPage, fetchAccountHistory, fetchAccountVault } from "@/api/account-training";
import {
  createWodArchiveFolder,
  deleteWodArchiveFolder,
  fetchWodArchive,
  hideWodArchiveItems,
  placeWodArchiveItems,
  unplaceWodArchiveItems,
  updateWodArchiveFolder,
  WOD_ARCHIVE_KEY,
  type WodArchive as WodArchiveData,
  type WodArchiveArrangement,
} from "@/api/wod-archive";
import { VaultGroupCard } from "@/components/client/AccountVault";
import { ClientPage, EmptyLine, LoadingLine, QueryProblem } from "@/components/client/ClientPage";
import { clientErrorMessage } from "@/components/client/errors";
import { ExecutionPerformanceModal } from "@/components/client/ExecutionPerformanceModal";
import { useRepeatWorkout } from "@/components/client/use-repeat-workout";
import { FilterChipRow } from "@/components/filters/FilterChipRow";
import { FilterPage, FilterSection } from "@/components/filters/FilterPage";
import { TrainingHistory } from "@/components/history/TrainingHistory";
import { HistoryExportButton } from "@/components/member-app/progress/HistoryExportButton";
import { useSession } from "@/components/session-provider";
import { DateInput } from "@/components/ui/DateInput";
import { Dialog, DialogButton } from "@/components/ui/Dialog";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { Popover } from "@/components/ui/Popover";
import { WorkoutContentBlock } from "@/components/workouts/WorkoutContent";
import { WorkoutPreviewDetail } from "@/components/workouts/WorkoutPreviewDetail";
import { LibraryItemMenu, type LibraryMenuAction } from "@/components/workouts/library/LibraryItemMenu";
import { LibraryTransferDialog } from "@/components/workouts/library/LibraryTransferDialog";
import { ICON_CHOICES, resolveWorkoutIcon, ruleIcon } from "@/components/workouts/library/library-folders";
import { useWorkoutTypeLabels } from "@/components/workouts/WorkoutTypeSelect";
import { useUiLocale } from "@/i18n/use-ui-locale";
import { useUiTranslations } from "@/i18n/ui";
import { withClock } from "@/lib/clock";
import { defaultHistoryKind } from "@/lib/training-history";
import {
  ARCHIVE_VIEW_MODES,
  archiveFiles,
  archiveFilterCount,
  archiveFolders,
  archiveTrail,
  EMPTY_ARCHIVE_FILTER,
  matchesArchiveFilter,
  ownSubtree,
  type ArchiveFile,
  type ArchiveFilter,
  type ArchiveFolder,
  type ArchiveViewMode,
} from "@/lib/wod-archive";
import { WORKOUT_TYPE_FAMILIES } from "@/lib/workout-types";

const VIEW_KEY = "palee.wod-archive.view";
const FILTER_KEY = "palee.wod-archive.filter";

function stored<T>(key: string, parse: (value: string) => T | null, fallback: T): T {
  try {
    const value = window.localStorage.getItem(key);
    return value ? (parse(value) ?? fallback) : fallback;
  } catch {
    return fallback;
  }
}

function remember(key: string, value: string) {
  try {
    window.localStorage.setItem(key, value);
  } catch {
    // A private window keeps the choice for this visit only.
  }
}

function parseFilter(value: string): ArchiveFilter | null {
  try {
    return { ...EMPTY_ARCHIVE_FILTER, ...(JSON.parse(value) as Partial<ArchiveFilter>) };
  } catch {
    return null;
  }
}

type Dialogs =
  | { kind: "folder"; folder: ArchiveFolder | null }
  | { kind: "transfer"; mode: "move" | "copy"; file: ArchiveFile }
  | { kind: "moveFolder"; folder: ArchiveFolder }
  | { kind: "deleteFolder"; folder: ArchiveFolder }
  | { kind: "file"; file: ArchiveFile }
  | null;

/**
 * Ημερολόγιο › «Αρχείο» (ADR-920): the person's «Αρχείο WOD». Every WOD
 * their coach and their classes gave them, and every workout they did, as
 * files in folders (the coach's library, made for one person): automatic
 * folders by provider and month, their own folders, move, copy, icon and
 * hide. Filters on their own page with checkbox groups; one «Διάταξη ▾»
 * button switches Φάκελοι · Κάρτες · Λίστα.
 */
export function WodArchive() {
  const t = useTranslations("WodArchive");
  const tp = useTranslations("Providers");
  const i18n = useUiTranslations();
  const { tokens, currentUser } = useSession();
  const token = tokens?.access_token ?? null;
  const queryClient = useQueryClient();

  const archive = useQuery({ queryKey: WOD_ARCHIVE_KEY, enabled: Boolean(token), queryFn: () => fetchWodArchive(token!) });
  const vault = useQuery({
    queryKey: [...ACCOUNT_VAULT_KEY, "archive"],
    enabled: Boolean(token),
    queryFn: () => fetchAccountVault(token!, { disciplines: [], sources: [] }),
  });

  const [view, setView] = useState<ArchiveViewMode>("folders");
  const [filter, setFilterState] = useState<ArchiveFilter>(EMPTY_ARCHIVE_FILTER);
  const [filtersOpen, setFiltersOpen] = useState(false);
  const [path, setPath] = useState<string[]>([]);
  const [dialog, setDialog] = useState<Dialogs>(null);
  const [menu, setMenu] = useState<string | null>(null);
  const [performance, setPerformance] = useState<{ id: string; title: string | null } | null>(null);
  const { repeat, pendingId, error: repeatError } = useRepeatWorkout();

  useEffect(() => {
    queueMicrotask(() => {
      setView(stored(VIEW_KEY, (value) => (ARCHIVE_VIEW_MODES.includes(value as ArchiveViewMode) ? (value as ArchiveViewMode) : null), "folders"));
      setFilterState(stored(FILTER_KEY, parseFilter, EMPTY_ARCHIVE_FILTER));
    });
  }, []);

  const setFilter = (next: ArchiveFilter) => {
    setFilterState(next);
    remember(FILTER_KEY, JSON.stringify(next));
  };
  const chooseView = (next: ArchiveViewMode) => {
    setView(next);
    remember(VIEW_KEY, next);
  };

  const data = archive.data;
  const providers = useMemo(() => new Map((data?.providers ?? []).map((provider) => [provider.organization_id, provider])), [data]);
  const sourceName = (source: string) => {
    if (source === "freeform") return tp("source.freeform");
    if (source === "device") return tp("source.device");
    const provider = providers.get(source);
    if (!provider) return tp("source.unknown");
    return provider.former ? tp("source.former", { name: provider.name }) : provider.name;
  };

  const files = useMemo(() => (data ? archiveFiles(data, vault.data?.groups ?? []) : []), [data, vault.data]);
  const hidden = useMemo(() => new Set(data?.hidden ?? []), [data]);
  const roots = useMemo(
    () => (data ? archiveFolders(files, data, sourceName) : []),
    // sourceName only reads `providers`, which follows `data`.
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [files, data],
  );

  const arrangementChanged = (arrangement: WodArchiveArrangement) =>
    queryClient.setQueryData<WodArchiveData>(WOD_ARCHIVE_KEY, (current) => (current ? { ...current, ...arrangement } : current));
  const refresh = () => queryClient.invalidateQueries({ queryKey: WOD_ARCHIVE_KEY });

  const action = useMutation({
    mutationFn: async (run: () => Promise<unknown>) => run(),
    onSuccess: () => setDialog(null),
  });

  const run = (work: () => Promise<WodArchiveArrangement | unknown>, arrangement = false) =>
    action.mutate(async () => {
      const result = await work();
      if (arrangement) arrangementChanged(result as WodArchiveArrangement);
      else await refresh();
    });

  const filterCount = archiveFilterCount(filter);
  const filtered = filterCount > 0 ? files.filter((file) => matchesArchiveFilter(file, filter, hidden)) : [];

  const ownOptions = (exclude?: Set<string>) => [
    { id: null as string | null, label: t("automaticFolder") },
    ...(data?.folders ?? []).map((folder) => ({ id: folder.id, label: folder.name, disabled: exclude?.has(folder.id) })),
  ];

  const fileActions = (file: ArchiveFile, inFolder: ArchiveFolder | null): LibraryMenuAction[] => {
    const isHidden = hidden.has(file.key);
    return [
      { key: "move", icon: "📂", label: t("moveTo"), onSelect: () => setDialog({ kind: "transfer", mode: "move", file }) },
      { key: "copy", icon: "📑", label: t("copyTo"), onSelect: () => setDialog({ kind: "transfer", mode: "copy", file }) },
      ...(inFolder?.ownId
        ? [{ key: "uncopy", icon: "↩", label: t("removeFromFolder"), onSelect: () => run(() => unplaceWodArchiveItems(token!, [file.key], inFolder.ownId!), true) }]
        : []),
      {
        key: "hide",
        icon: isHidden ? "👁" : "🙈",
        label: isHidden ? t("unhide") : t("hide"),
        onSelect: () => run(() => hideWodArchiveItems(token!, [file.key], !isHidden), true),
      },
    ];
  };

  const folderActions = (folder: ArchiveFolder): LibraryMenuAction[] =>
    folder.ownId
      ? [
          { key: "rename", icon: "✏️", label: t("renameFolder"), onSelect: () => setDialog({ kind: "folder", folder }) },
          { key: "move", icon: "📂", label: t("moveFolder"), onSelect: () => setDialog({ kind: "moveFolder", folder }) },
          { key: "delete", icon: "🗑", label: t("deleteFolder"), danger: true, onSelect: () => setDialog({ kind: "deleteFolder", folder }) },
        ]
      : [];

  const fileRow = (file: ArchiveFile, inFolder: ArchiveFolder | null) => (
    <FileRow
      key={`${inFolder?.id ?? "all"}:${file.key}`}
      file={file}
      hidden={hidden.has(file.key)}
      sourceName={sourceName(file.source)}
      menuOpen={menu === `${inFolder?.id ?? "all"}:${file.key}`}
      onMenu={(open) => setMenu(open ? `${inFolder?.id ?? "all"}:${file.key}` : null)}
      actions={fileActions(file, inFolder)}
      onOpen={() => setDialog({ kind: "file", file })}
    />
  );

  const folderTile = (folder: ArchiveFolder, onOpen: () => void) => (
    <FolderTile
      key={folder.id}
      folder={folder}
      menuOpen={menu === folder.id}
      onMenu={(open) => setMenu(open ? folder.id : null)}
      actions={folderActions(folder)}
      onOpen={onOpen}
    />
  );

  let body: ReactNode;
  if (archive.isPending) body = <LoadingLine />;
  else if (archive.isError) body = <QueryProblem error={archive.error} onRetry={() => void archive.refetch()} />;
  else if (files.length === 0) body = <EmptyLine>{t("empty")}</EmptyLine>;
  else if (filterCount > 0)
    body = (
      <div className="flex flex-col gap-2" data-testid="wod-archive-results">
        <p className="text-xs font-semibold" style={{ color: "var(--dim)" }}>{t("resultCount", { count: filtered.length })}</p>
        {filtered.length ? <ul className="flex flex-col gap-2">{filtered.map((file) => fileRow(file, null))}</ul> : <EmptyLine>{t("noMatch")}</EmptyLine>}
      </div>
    );
  else if (view === "list") body = <TreeView roots={roots} fileRow={fileRow} label={t("title")} />;
  else {
    const trail = archiveTrail(roots, path);
    const current = trail.at(-1) ?? null;
    const folders = current ? current.folders : roots;
    const here = current?.files ?? [];
    body = (
      <div className="flex flex-col gap-3" data-testid={`wod-archive-${view}`}>
        {trail.length > 0 ? (
          <nav aria-label={t("path")} className="flex flex-wrap items-center gap-1 text-sm">
            <button type="button" onClick={() => setPath([])} className="min-h-11 font-semibold" style={{ color: "var(--primary-strong, var(--primary))" }}>
              {t("all")}
            </button>
            {trail.map((folder, index) => (
              <span key={folder.id} className="flex items-center gap-1">
                <span aria-hidden="true" style={{ color: "var(--dim)" }}>›</span>
                {index === trail.length - 1 ? (
                  <span aria-current="location" className="font-semibold" style={{ color: "var(--text)" }}>
                    <FolderName folder={folder} />
                  </span>
                ) : (
                  <button type="button" onClick={() => setPath(path.slice(0, index + 1))} className="min-h-11 font-semibold" style={{ color: "var(--primary-strong, var(--primary))" }}>
                    <FolderName folder={folder} />
                  </button>
                )}
              </span>
            ))}
          </nav>
        ) : null}
        {folders.length > 0 ? (
          <ul className="grid grid-cols-2 gap-2 sm:grid-cols-3">
            {folders.map((folder) => folderTile(folder, () => setPath([...trail.map((item) => item.id), folder.id])))}
          </ul>
        ) : null}
        {here.length > 0 ? (
          view === "tiles" ? (
            <ul className="grid grid-cols-2 gap-2 sm:grid-cols-3">
              {here.map((file) => (
                <FileCard key={file.key} file={file} sourceName={sourceName(file.source)} onOpen={() => setDialog({ kind: "file", file })} />
              ))}
            </ul>
          ) : (
            <ul className="flex flex-col gap-2">{here.map((file) => fileRow(file, current))}</ul>
          )
        ) : current && folders.length === 0 ? (
          <EmptyLine>{t("emptyFolder")}</EmptyLine>
        ) : null}
      </div>
    );
  }

  return (
    <ClientPage title={t("title")} intro={t("intro")}>
      <div className="flex flex-wrap items-center gap-2">
        <div className="min-w-0 flex-1">
          <FilterChipRow
            ariaLabel={t("filtersTitle")}
            activeCount={filterCount}
            onOpenFilters={() => setFiltersOpen(true)}
            onClear={() => setFilter(EMPTY_ARCHIVE_FILTER)}
            chips={[]}
          />
        </div>
        <ViewMenu view={view} onChange={chooseView} />
        <button
          type="button"
          onClick={() => setDialog({ kind: "folder", folder: null })}
          className="min-h-10 rounded-full px-3.5 text-sm font-semibold"
          style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
        >
          + {t("newFolder")}
        </button>
      </div>

      {action.error || repeatError ? <ErrorNotice>{clientErrorMessage(action.error ?? repeatError, i18n)}</ErrorNotice> : null}

      {body}

      {filtersOpen && data ? (
        <ArchiveFilters
          filter={filter}
          onChange={setFilter}
          onClose={() => setFiltersOpen(false)}
          files={files}
          hiddenCount={hidden.size}
          sourceName={sourceName}
          resultCount={files.filter((file) => matchesArchiveFilter(file, filter, hidden)).length}
        />
      ) : null}

      {dialog?.kind === "folder" ? (
        <FolderDialog
          folder={dialog.folder}
          busy={action.isPending}
          error={action.error ? clientErrorMessage(action.error, i18n) : null}
          onCancel={() => setDialog(null)}
          onSave={({ name, icon }) =>
            run(() =>
              dialog.folder?.ownId
                ? updateWodArchiveFolder(token!, dialog.folder.ownId, { name, icon })
                : createWodArchiveFolder(token!, { name, icon, parent_id: archiveTrail(roots, path).at(-1)?.ownId ?? null }),
            )
          }
        />
      ) : null}

      {dialog?.kind === "transfer" ? (
        <LibraryTransferDialog
          title={dialog.mode === "move" ? t("moveTo") : t("copyTo")}
          confirmLabel={dialog.mode === "move" ? t("move") : t("copy")}
          options={dialog.mode === "copy" ? ownOptions().filter((option) => option.id !== null) : ownOptions()}
          initialFolderId={dialog.mode === "copy" ? data?.folders[0]?.id ?? null : null}
          busy={action.isPending}
          onCancel={() => setDialog(null)}
          onConfirm={(folderId) => run(() => placeWodArchiveItems(token!, [dialog.file.key], folderId, dialog.mode), true)}
        />
      ) : null}

      {dialog?.kind === "moveFolder" && dialog.folder.ownId ? (
        <LibraryTransferDialog
          title={t("moveFolder")}
          confirmLabel={t("move")}
          options={[
            { id: null, label: t("all") },
            ...ownOptions(ownSubtree(data?.folders ?? [], dialog.folder.ownId)).filter((option) => option.id !== null),
          ]}
          initialFolderId={data?.folders.find((folder) => folder.id === dialog.folder.ownId)?.parent_id ?? null}
          busy={action.isPending}
          onCancel={() => setDialog(null)}
          onConfirm={(parentId) => run(() => updateWodArchiveFolder(token!, dialog.folder.ownId!, { parent_id: parentId }))}
        />
      ) : null}

      {dialog?.kind === "deleteFolder" && dialog.folder.ownId ? (
        <Dialog
          onClose={() => setDialog(null)}
          title={t("deleteFolderTitle", { name: dialog.folder.name })}
          size="md"
          variant="center"
          footer={
            <div className="flex w-full flex-wrap justify-end gap-2">
              <DialogButton onClick={() => setDialog(null)}>{i18n("cancel77dfd21")}</DialogButton>
              <DialogButton tone="danger" disabled={action.isPending} onClick={() => run(() => deleteWodArchiveFolder(token!, dialog.folder.ownId!))}>
                {t("deleteFolder")}
              </DialogButton>
            </div>
          }
        >
          <p className="text-sm" style={{ color: "var(--text-soft)" }}>{t("deleteFolderBody")}</p>
        </Dialog>
      ) : null}

      {dialog?.kind === "file" ? (
        <FileDialog
          file={dialog.file}
          sourceName={sourceName(dialog.file.source)}
          providerSlug={providers.get(dialog.file.source)?.slug ?? null}
          onClose={() => setDialog(null)}
          renderGroup={(group) => (
            <ul>
              <VaultGroupCard
                group={group}
                onPerformance={(attempt) => setPerformance({ id: attempt.id, title: group.title })}
                onRepeat={(attempt) =>
                  attempt.master_workout_id
                    ? void repeat({ id: attempt.id, master_workout_id: attempt.master_workout_id, scale_level_slug: attempt.scale_level_slug })
                    : undefined
                }
                pendingId={pendingId}
              />
            </ul>
          )}
        />
      ) : null}

      {token && currentUser ? (
        <TrainingHistory
          id="history"
          queryKey={["me", "account", currentUser.id]}
          fetchPage={async (kind, offset) => asTrainingHistoryPage(await fetchAccountHistory(token, { kind, offset, limit: 10 }))}
          defaultKind={defaultHistoryKind(currentUser.role)}
          footer={<HistoryExportButton />}
          presentation="sheet"
        />
      ) : null}

      {performance ? (
        <ExecutionPerformanceModal executionId={performance.id} workoutTitle={performance.title} onClose={() => setPerformance(null)} />
      ) : null}
    </ClientPage>
  );
}

/** One icon with ▾ (ANR 2026-12-01, icon «Διάταξη»): Φάκελοι · Κάρτες · Λίστα. */
function ViewMenu({ view, onChange }: { view: ArchiveViewMode; onChange: (view: ArchiveViewMode) => void }) {
  const t = useTranslations("WodArchive");
  const anchor = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const labels: Record<ArchiveViewMode, string> = { folders: t("viewFolders"), tiles: t("viewTiles"), list: t("viewList") };
  return (
    <>
      <button
        ref={anchor}
        type="button"
        aria-haspopup="menu"
        aria-expanded={open}
        aria-label={`${t("layout")}: ${labels[view]}`}
        title={t("layout")}
        onClick={() => setOpen((value) => !value)}
        className="inline-flex min-h-10 items-center gap-1 rounded-full px-3 text-sm font-semibold"
        style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
        data-testid="wod-archive-layout"
      >
        <LayoutIcon />
        <span aria-hidden="true" className="text-xs">▾</span>
      </button>
      <Popover
        anchorRef={anchor}
        open={open}
        onClose={() => setOpen(false)}
        align="end"
        width={200}
        role="menu"
        ariaLabel={t("layout")}
        className="rounded-xl py-1 shadow-2xl"
        style={{ background: "var(--panel-raised)", border: "1px solid var(--border-strong)" }}
      >
        {ARCHIVE_VIEW_MODES.map((mode) => (
          <button
            key={mode}
            type="button"
            role="menuitemradio"
            aria-checked={mode === view}
            onClick={() => {
              onChange(mode);
              setOpen(false);
            }}
            className="flex w-full items-center gap-3 px-3 py-2 text-start text-sm hover:bg-[var(--panel-muted)]"
            style={{ color: mode === view ? "var(--text)" : "var(--text-soft)", fontWeight: mode === view ? 700 : 500 }}
          >
            <span aria-hidden="true" className="w-4">{mode === view ? "✓" : ""}</span>
            {labels[mode]}
          </button>
        ))}
      </Popover>
    </>
  );
}

/** «Διάταξη»: tiles and lines, the layout being chosen. */
function LayoutIcon() {
  return (
    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <rect x="3" y="3" width="7" height="7" rx="1.5" />
      <rect x="3" y="14" width="7" height="7" rx="1.5" />
      <path d="M14 5h7M14 9h5M14 16h7M14 20h5" />
    </svg>
  );
}

function FolderName({ folder }: { folder: ArchiveFolder }) {
  const locale = useUiLocale();
  if (folder.kind !== "month" || !folder.month) return <>{folder.name}</>;
  const [year, month] = folder.month.split("-").map(Number);
  const text = new Intl.DateTimeFormat(locale, { month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(Date.UTC(year, month - 1, 15)));
  return <>{text.charAt(0).toLocaleUpperCase(locale) + text.slice(1)}</>;
}

function folderEmoji(folder: ArchiveFolder) {
  if (folder.kind === "own") return folder.icon || ruleIcon(folder.name) || "📁";
  if (folder.kind === "source") return folder.source === "freeform" ? "✍️" : folder.source === "device" ? "⌚" : "🏠";
  return "🗂️";
}

function FolderTile({
  folder,
  onOpen,
  actions,
  menuOpen,
  onMenu,
}: {
  folder: ArchiveFolder;
  onOpen: () => void;
  actions: LibraryMenuAction[];
  menuOpen: boolean;
  onMenu: (open: boolean) => void;
}) {
  const t = useTranslations("WodArchive");
  return (
    <li className="relative">
      <button
        type="button"
        onClick={onOpen}
        className="flex min-h-20 w-full flex-col items-start justify-between gap-2 rounded-2xl p-3 text-start"
        style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
        data-testid="wod-archive-folder"
      >
        <span aria-hidden="true" className="text-xl">{folderEmoji(folder)}</span>
        <span className="w-full truncate pe-7 text-sm font-bold">
          <FolderName folder={folder} />
        </span>
        <span className="text-xs" style={{ color: "var(--dim)" }}>{t("count", { count: folder.count })}</span>
      </button>
      {actions.length ? (
        <LibraryItemMenu className="absolute end-2 top-2" label={t("actionsFor", { name: folder.name })} actions={actions} open={menuOpen} onOpenChange={onMenu} />
      ) : null}
    </li>
  );
}

function useFileFacts(file: ArchiveFile) {
  const t = useTranslations("WodArchive");
  const locale = useUiLocale();
  const day = new Intl.DateTimeFormat(locale, { weekday: "short", day: "numeric", month: "short" }).format(new Date(file.at));
  const today = new Date().toDateString() === new Date(file.at).toDateString();
  let badge: { text: string; tone: "done" | "lock" | "new" | "today" | "plain" };
  if (file.reveal?.state === "locked") {
    const time = file.reveal.opens_at
      ? new Intl.DateTimeFormat(locale, withClock(locale, { weekday: "short", hour: "2-digit", minute: "2-digit" })).format(new Date(file.reveal.opens_at))
      : null;
    badge = { text: file.reveal.reason === "access" ? t("lockedAccess") : time ? t("opensAt", { time }) : t("locked"), tone: "lock" };
  } else if (file.done) badge = { text: t("badgeDone"), tone: "done" };
  else if (today) badge = { text: t("badgeToday"), tone: "today" };
  else if (new Date(file.at) > new Date()) badge = { text: t("badgeNew"), tone: "new" };
  else badge = { text: t("badgeNotDone"), tone: "plain" };
  return { day, badge };
}

const BADGE_STYLE = {
  done: { background: "color-mix(in srgb, var(--success, var(--primary)) 16%, var(--panel))", color: "var(--text)" },
  lock: { background: "var(--panel-muted)", color: "var(--text-soft)", border: "1px dashed var(--border-strong)" },
  new: { background: "color-mix(in srgb, var(--primary) 16%, var(--panel))", color: "var(--text)" },
  today: { background: "var(--spark)", color: "var(--spark-contrast)" },
  plain: { background: "var(--panel-muted)", color: "var(--dim)" },
} as const;

function fileIcon(file: ArchiveFile) {
  return resolveWorkoutIcon({ icon: file.icon, title: file.title, type: file.type, types: file.types, families: file.families } as never);
}

function FileRow({
  file,
  hidden,
  sourceName,
  actions,
  menuOpen,
  onMenu,
  onOpen,
}: {
  file: ArchiveFile;
  hidden: boolean;
  sourceName: string;
  actions: LibraryMenuAction[];
  menuOpen: boolean;
  onMenu: (open: boolean) => void;
  onOpen: () => void;
}) {
  const t = useTranslations("WodArchive");
  const { day, badge } = useFileFacts(file);
  const title = file.title || t("untitled");
  return (
    <li
      className="flex items-center gap-3 rounded-2xl p-3"
      style={{ background: "var(--panel)", border: "1px solid var(--border)", opacity: hidden ? 0.6 : 1 }}
      data-testid="wod-archive-file"
      data-key={file.key}
    >
      <button type="button" onClick={onOpen} className="flex min-w-0 flex-1 items-center gap-3 text-start">
        <span aria-hidden="true" className="text-xl">{fileIcon(file)}</span>
        <span className="min-w-0 flex-1">
          <span className="block truncate text-sm font-bold" style={{ color: "var(--text)" }}>{title}</span>
          <span className="block truncate text-xs" style={{ color: "var(--dim)" }}>
            {[day, file.className ?? file.classTypeName, sourceName].filter(Boolean).join(" · ")}
          </span>
        </span>
        <span className="shrink-0 rounded-full px-2 py-0.5 text-[11px] font-semibold" style={BADGE_STYLE[badge.tone]} data-testid="wod-archive-badge">
          {badge.text}
        </span>
        {file.pr ? (
          <span className="shrink-0 rounded-full px-2 py-0.5 text-[11px] font-bold" style={BADGE_STYLE.today}>PR</span>
        ) : null}
      </button>
      <LibraryItemMenu label={t("actionsFor", { name: title })} actions={actions} open={menuOpen} onOpenChange={onMenu} />
    </li>
  );
}

function FileCard({ file, sourceName, onOpen }: { file: ArchiveFile; sourceName: string; onOpen: () => void }) {
  const t = useTranslations("WodArchive");
  const { day, badge } = useFileFacts(file);
  return (
    <li>
      <button
        type="button"
        onClick={onOpen}
        className="flex min-h-28 w-full flex-col items-start gap-2 rounded-2xl p-3 text-start"
        style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
        data-testid="wod-archive-card"
      >
        <span aria-hidden="true" className="text-2xl">{fileIcon(file)}</span>
        <span className="w-full truncate text-sm font-bold">{file.title || t("untitled")}</span>
        <span className="w-full truncate text-xs" style={{ color: "var(--dim)" }}>{[day, sourceName].join(" · ")}</span>
        <span className="rounded-full px-2 py-0.5 text-[11px] font-semibold" style={BADGE_STYLE[badge.tone]}>{badge.text}</span>
      </button>
    </li>
  );
}

function TreeView({
  roots,
  fileRow,
  label,
}: {
  roots: ArchiveFolder[];
  fileRow: (file: ArchiveFile, folder: ArchiveFolder | null) => ReactNode;
  label: string;
}) {
  const [open, setOpen] = useState<Set<string>>(new Set());
  const toggle = (id: string) =>
    setOpen((current) => {
      const next = new Set(current);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });

  function level(folders: ArchiveFolder[], depth: number): ReactNode {
    return folders.map((folder) => {
      const expanded = open.has(folder.id);
      return (
        <li key={folder.id} role="treeitem" aria-expanded={expanded} aria-selected={false}>
          <button
            type="button"
            onClick={() => toggle(folder.id)}
            className="flex min-h-11 w-full items-center gap-2 rounded-xl pe-2 text-start text-sm font-semibold"
            style={{ paddingInlineStart: `${depth * 1.25 + 0.5}rem`, color: "var(--text)" }}
          >
            <span aria-hidden="true" className="w-3 text-xs" style={{ color: "var(--dim)" }}>{expanded ? "▾" : "▸"}</span>
            <span aria-hidden="true">{folderEmoji(folder)}</span>
            <span className="min-w-0 grow truncate">
              <FolderName folder={folder} />
            </span>
            <span className="text-xs tabular-nums" style={{ color: "var(--dim)" }}>{folder.count}</span>
          </button>
          {expanded ? (
            <ul role="group">
              {level(folder.folders, depth + 1)}
              {folder.files.length > 0 ? (
                <li role="none" style={{ paddingInlineStart: `${(depth + 1) * 1.25 + 0.5}rem` }} className="py-2">
                  <ul className="flex flex-col gap-2">{folder.files.map((file) => fileRow(file, folder))}</ul>
                </li>
              ) : null}
            </ul>
          ) : null}
        </li>
      );
    });
  }

  return (
    <ul role="tree" aria-label={label} className="rounded-2xl p-1" style={{ background: "var(--panel)", border: "1px solid var(--border)" }} data-testid="wod-archive-list">
      {level(roots, 0)}
    </ul>
  );
}

function Checks<T extends string>({
  options,
  selected,
  onChange,
  label,
}: {
  options: Array<{ value: T; label: string }>;
  selected: T[];
  onChange: (values: T[]) => void;
  label: string;
}) {
  return (
    <div role="group" aria-label={label} className="flex flex-col">
      {options.map((option) => {
        const on = selected.includes(option.value);
        return (
          <label key={option.value} className="flex min-h-11 cursor-pointer items-center gap-3 text-sm" style={{ color: "var(--text)" }}>
            <input
              type="checkbox"
              checked={on}
              onChange={() => onChange(on ? selected.filter((value) => value !== option.value) : [...selected, option.value])}
              className="h-5 w-5 shrink-0"
              style={{ accentColor: "var(--primary)" }}
            />
            {option.label}
          </label>
        );
      })}
    </div>
  );
}

/** ANR pick 3: every filter, on its own page, as checkbox groups. */
function ArchiveFilters({
  filter,
  onChange,
  onClose,
  files,
  hiddenCount,
  sourceName,
  resultCount,
}: {
  filter: ArchiveFilter;
  onChange: (filter: ArchiveFilter) => void;
  onClose: () => void;
  files: ArchiveFile[];
  hiddenCount: number;
  sourceName: (source: string) => string;
  resultCount: number;
}) {
  const t = useTranslations("WodArchive");
  const typeLabels = useWorkoutTypeLabels();
  const set = (patch: Partial<ArchiveFilter>) => onChange({ ...filter, ...patch });
  const sources = [...new Set(files.map((file) => file.source))].map((value) => ({ value, label: sourceName(value) }));
  const classTypes = [...new Set(files.map((file) => file.classTypeName).filter((name): name is string => Boolean(name)))].map((value) => ({
    value,
    label: value,
  }));
  const families = WORKOUT_TYPE_FAMILIES.map(({ family }) => ({ value: family as string, label: typeLabels.family(family) }));
  type Flag = "week" | "benchmark" | "hidden";
  const flags = (keys: Flag[]) => keys.filter((key) => filter[key]);
  const setFlags = (keys: Flag[], values: Flag[]) => set(Object.fromEntries(keys.map((key) => [key, values.includes(key)])) as Partial<ArchiveFilter>);

  return (
    <FilterPage title={t("filtersTitle")} resultCount={resultCount} onClose={onClose} onClear={() => onChange(EMPTY_ARCHIVE_FILTER)}>
      <FilterSection label={t("groupWhen")}>
        <Checks label={t("groupWhen")} options={[{ value: "week" as Flag, label: t("thisWeek") }]} selected={flags(["week"])} onChange={(values) => setFlags(["week"], values)} />
        <div className="mt-2 grid grid-cols-2 gap-3">
          {(["from", "to"] as const).map((key) => (
            <label key={key} className="flex flex-col gap-1 text-xs font-semibold" style={{ color: "var(--dim)" }}>
              {key === "from" ? t("from") : t("to")}
              <DateInput
                value={filter[key] ?? ""}
                min={key === "to" ? filter.from ?? undefined : undefined}
                max={key === "from" ? filter.to ?? undefined : undefined}
                onValueChange={(value) => set({ [key]: value || null })}
                className="min-h-11 rounded-2xl px-3 text-sm outline-none"
                style={{ background: "var(--panel)", border: "1px solid var(--border)", color: "var(--text)" }}
              />
            </label>
          ))}
        </div>
      </FilterSection>
      <FilterSection label={t("groupStatus")}>
        <Checks
          label={t("groupStatus")}
          options={[
            { value: "todo" as const, label: t("statusTodo") },
            { value: "done" as const, label: t("statusDone") },
            { value: "pr" as const, label: t("statusPr") },
          ]}
          selected={filter.status}
          onChange={(status) => set({ status })}
        />
      </FilterSection>
      {sources.length > 1 ? (
        <FilterSection label={t("groupSource")}>
          <Checks label={t("groupSource")} options={sources} selected={filter.sources} onChange={(values) => set({ sources: values })} />
        </FilterSection>
      ) : null}
      {classTypes.length ? (
        <FilterSection label={t("groupClassType")}>
          <Checks label={t("groupClassType")} options={classTypes} selected={filter.classTypes} onChange={(values) => set({ classTypes: values })} />
        </FilterSection>
      ) : null}
      <FilterSection label={t("groupType")}>
        <Checks label={t("groupType")} options={families} selected={filter.families} onChange={(values) => set({ families: values })} />
      </FilterSection>
      <FilterSection label={t("groupOther")}>
        <Checks
          label={t("groupOther")}
          options={[
            { value: "benchmark" as Flag, label: t("benchmarks") },
            ...(hiddenCount > 0 ? [{ value: "hidden" as Flag, label: t("withHidden", { count: hiddenCount }) }] : []),
          ]}
          selected={flags(["benchmark", "hidden"])}
          onChange={(values) => setFlags(["benchmark", "hidden"], values)}
        />
      </FilterSection>
    </FilterPage>
  );
}

function FolderDialog({
  folder,
  busy,
  error,
  onCancel,
  onSave,
}: {
  folder: ArchiveFolder | null;
  busy: boolean;
  error: string | null;
  onCancel: () => void;
  onSave: (value: { name: string; icon: string | null }) => void;
}) {
  const t = useTranslations("WodArchive");
  const i18n = useUiTranslations();
  const [name, setName] = useState(folder?.name ?? "");
  const [icon, setIcon] = useState<string | null>(folder?.icon ?? null);
  const title = folder ? t("renameFolder") : t("newFolder");
  return (
    <Dialog
      onClose={onCancel}
      title={title}
      ariaLabel={title}
      size="md"
      variant="center"
      onSubmit={(event) => {
        event.preventDefault();
        if (name.trim()) onSave({ name: name.trim(), icon });
      }}
      footer={
        <div className="flex w-full flex-wrap justify-end gap-2">
          <DialogButton onClick={onCancel}>{i18n("cancel77dfd21")}</DialogButton>
          <DialogButton type="submit" tone="primary" disabled={busy || !name.trim()}>
            {folder ? t("save") : t("create")}
          </DialogButton>
        </div>
      }
    >
      <label className="block text-sm font-semibold" style={{ color: "var(--muted)" }}>
        {t("folderName")}
        <input
          autoFocus
          value={name}
          maxLength={80}
          onChange={(event) => setName(event.target.value)}
          className="mt-2 min-h-11 w-full rounded-xl px-3 text-sm"
          style={{ background: "var(--panel-muted)", border: "1px solid var(--border)", color: "var(--text)" }}
        />
      </label>
      <p className="mt-4 text-sm font-semibold" style={{ color: "var(--muted)" }}>{t("folderIcon")}</p>
      <div role="radiogroup" aria-label={t("folderIcon")} className="mt-2 flex flex-wrap gap-1.5">
        {[null, ...ICON_CHOICES].map((choice) => (
          <button
            key={choice ?? "auto"}
            type="button"
            role="radio"
            aria-checked={icon === choice}
            aria-label={choice ?? t("iconAuto")}
            onClick={() => setIcon(choice)}
            className="grid h-10 min-w-10 place-items-center rounded-xl px-2 text-lg"
            style={{
              background: icon === choice ? "color-mix(in srgb, var(--primary) 18%, var(--panel))" : "var(--panel-muted)",
              border: `1px solid ${icon === choice ? "var(--primary)" : "var(--border)"}`,
              color: "var(--text)",
            }}
          >
            {choice ?? <span className="text-xs font-semibold">{t("iconAuto")}</span>}
          </button>
        ))}
      </div>
      {error ? <ErrorNotice variant="field" className="mt-3">{error}</ErrorNotice> : null}
    </Dialog>
  );
}

function FileDialog({
  file,
  sourceName,
  providerSlug,
  onClose,
  renderGroup,
}: {
  file: ArchiveFile;
  sourceName: string;
  /** The provider the WOD came from; its content is read there. */
  providerSlug: string | null;
  onClose: () => void;
  renderGroup: (group: NonNullable<ArchiveFile["group"]>) => ReactNode;
}) {
  const t = useTranslations("WodArchive");
  const { day, badge } = useFileFacts(file);
  const title = file.title || t("untitled");
  const locked = file.reveal?.state === "locked";
  return (
    <Dialog onClose={onClose} title={title} ariaLabel={title} size="md" testId="wod-archive-file-dialog">
      <p className="text-sm" style={{ color: "var(--dim)" }}>
        {[day, file.className ?? file.classTypeName, sourceName].filter(Boolean).join(" · ")}
      </p>
      <p className="mt-3">
        <span className="rounded-full px-2 py-0.5 text-xs font-semibold" style={BADGE_STYLE[badge.tone]}>{badge.text}</span>
      </p>
      {locked ? (
        <p className="mt-3 text-sm" style={{ color: "var(--text-soft)" }} data-testid="wod-archive-locked">
          {file.reveal?.reason === "access" ? t("lockedAccessBody") : t("lockedBody")}
        </p>
      ) : file.workoutId && providerSlug ? (
        <ArchiveWodContent workoutId={file.workoutId} providerSlug={providerSlug} />
      ) : null}
      {file.group ? <div className="mt-4">{renderGroup(file.group)}</div> : null}
    </Dialog>
  );
}

/**
 * The WOD itself, inside the file's dialog: read at the provider that gave
 * it, so it opens whichever box is selected (there is no standalone
 * `/workouts/:id` page for members).
 */
function ArchiveWodContent({ workoutId, providerSlug }: { workoutId: string; providerSlug: string }) {
  const { tokens } = useSession();
  const token = tokens?.access_token;
  const workout = useQuery({
    queryKey: ["wod-archive", "workout", providerSlug, workoutId],
    enabled: Boolean(token),
    queryFn: () => fetchWorkoutAt(token!, providerSlug, workoutId),
  });
  if (workout.isPending) return <div className="mt-4"><LoadingLine /></div>;
  if (workout.isError) {
    return (
      <div className="mt-4">
        <QueryProblem error={workout.error} onRetry={() => void workout.refetch()} />
      </div>
    );
  }
  const record = workout.data;
  return (
    <div className="mt-4 flex flex-col gap-3" data-testid="wod-archive-wod">
      <WorkoutContentBlock entries={record.content} />
      <WorkoutPreviewDetail
        sections={record.sections as Parameters<typeof WorkoutPreviewDetail>[0]["sections"]}
        authoringMode={record.authoring_mode}
        freeTextBody={record.free_text_body}
        freeTextDocument={record.free_text_document}
      />
    </div>
  );
}
