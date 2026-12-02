import { apiRequest } from "@/api/client";

/**
 * ADR-920: the person's «Αρχείο WOD» across every box and coach
 * (`GET /me/wod-archive`) and their own arrangement of it.
 */
export type WodArchiveReveal = {
  state: "open" | "locked" | "revoked";
  /** When a locked class WOD opens (the end of free cancellation); null with no time. */
  opens_at: string | null;
  /** `access`: the person's access at that provider closed (ADR-551). */
  reason: "access" | null;
};

export type WodArchiveItem = {
  key: string;
  kind: "class" | "assigned";
  at: string;
  provider_id: string;
  workout: {
    id: string;
    title: string | null;
    type: string | null;
    types: string[];
    families: string[];
    icon: string | null;
  };
  benchmark: string | null;
  class: {
    id: string;
    name: string | null;
    class_type_id: string | null;
    class_type_name: string | null;
    cancelled: boolean;
  } | null;
  reveal: WodArchiveReveal;
  done: boolean;
  pr: boolean;
};

export type WodArchiveProvider = {
  organization_id: string;
  /** Where the page reads a WOD's content: `/org/:slug/workouts/:id`. */
  slug: string;
  name: string;
  kind: string;
  logo_url: string | null;
  primary_color: string | null;
  former: boolean;
};

export type WodArchiveFolder = {
  id: string;
  parent_id: string | null;
  name: string;
  icon: string | null;
  position: number;
};

export type WodArchivePlacement = { item_key: string; folder_id: string | null };

export type WodArchiveArrangement = {
  folders: WodArchiveFolder[];
  placements: WodArchivePlacement[];
  hidden: string[];
};

export type WodArchive = WodArchiveArrangement & {
  items: WodArchiveItem[];
  providers: WodArchiveProvider[];
};

type RawArrangement = Omit<WodArchiveArrangement, "hidden"> & { hidden: Array<{ item_key: string } | string> };

export const WOD_ARCHIVE_KEY = ["my", "wod-archive"] as const;

function arrangement(raw: RawArrangement): WodArchiveArrangement {
  return { ...raw, hidden: raw.hidden.map((entry) => (typeof entry === "string" ? entry : entry.item_key)) };
}

export function fetchWodArchive(token: string) {
  return apiRequest<WodArchive>("/me/wod-archive", { token, scope: "account" });
}

export function createWodArchiveFolder(token: string, body: { name: string; icon?: string | null; parent_id?: string | null }) {
  return apiRequest<WodArchiveFolder>("/me/wod-archive/folders", { token, scope: "account", method: "POST", body });
}

export function updateWodArchiveFolder(
  token: string,
  id: string,
  body: { name?: string; icon?: string | null; parent_id?: string | null },
) {
  return apiRequest<WodArchiveFolder>(`/me/wod-archive/folders/${id}`, { token, scope: "account", method: "PATCH", body });
}

export function deleteWodArchiveFolder(token: string, id: string) {
  return apiRequest<void>(`/me/wod-archive/folders/${id}`, { token, scope: "account", method: "DELETE" });
}

/** Move (default) or copy items into a folder; null puts them back in their automatic folder. */
export async function placeWodArchiveItems(token: string, keys: string[], folderId: string | null, mode: "move" | "copy" = "move") {
  return arrangement(
    await apiRequest<RawArrangement>("/me/wod-archive/place", {
      token,
      scope: "account",
      method: "POST",
      body: { keys, folder_id: folderId, mode },
    }),
  );
}

/** Takes copies out of one folder. */
export async function unplaceWodArchiveItems(token: string, keys: string[], folderId: string) {
  return arrangement(
    await apiRequest<RawArrangement>("/me/wod-archive/unplace", {
      token,
      scope: "account",
      method: "POST",
      body: { keys, folder_id: folderId },
    }),
  );
}

export async function hideWodArchiveItems(token: string, keys: string[], hidden: boolean) {
  return arrangement(
    await apiRequest<RawArrangement>("/me/wod-archive/hide", {
      token,
      scope: "account",
      method: "POST",
      body: { keys, hidden },
    }),
  );
}
