import { describe, expect, it } from "vitest";

import {
  actionMessageKey,
  composeItemText,
  financePath,
  isTextEntryTarget,
  isUndoShortcut,
  minutesSince,
  shortcutLabel,
  undoShortcutOf,
} from "@/lib/staff-undo";

const press = (key: string, extra: Partial<Parameters<typeof undoShortcutOf>[0]> = {}) => ({
  key,
  ctrlKey: false,
  metaKey: false,
  shiftKey: false,
  altKey: false,
  target: document.body,
  ...extra,
});

describe("staff undo helpers (ADR-860)", () => {
  it("names an action by its activity-log key and joins the label with a middle dot", () => {
    expect(actionMessageKey("attendance.record")).toBe("actions.attendance.record");
    expect(actionMessageKey("undo.undo")).toBe("actions.undo.undo");
    expect(actionMessageKey("bad key")).toBeNull();
    expect(actionMessageKey("a.b.c")).toBeNull();
    expect(composeItemText("Κατέγραψε παρουσία", "Μαρία Κ.")).toBe("Κατέγραψε παρουσία · Μαρία Κ.");
    expect(composeItemText("Κατέγραψε παρουσία", "  ")).toBe("Κατέγραψε παρουσία");
    expect(composeItemText("Κατέγραψε παρουσία", null)).toBe("Κατέγραψε παρουσία");
  });

  it("counts whole minutes since an action", () => {
    const now = Date.parse("2026-11-30T10:10:30Z");
    expect(minutesSince("2026-11-30T10:00:00Z", now)).toBe(10);
    expect(minutesSince("2026-11-30T10:11:00Z", now)).toBe(0);
    expect(minutesSince("not a date", now)).toBeNull();
  });

  it("reads Ctrl/⌘+Z as undo and Ctrl/⌘+Shift+Z or Ctrl+Y as redo", () => {
    expect(undoShortcutOf(press("z", { ctrlKey: true }))).toBe("undo");
    expect(undoShortcutOf(press("z", { metaKey: true }))).toBe("undo");
    expect(undoShortcutOf(press("Z", { ctrlKey: true, shiftKey: true }))).toBe("redo");
    expect(undoShortcutOf(press("z", { metaKey: true, shiftKey: true }))).toBe("redo");
    expect(undoShortcutOf(press("y", { ctrlKey: true }))).toBe("redo");
    expect(undoShortcutOf(press("z"))).toBeNull();
    expect(undoShortcutOf(press("z", { ctrlKey: true, altKey: true }))).toBeNull();
    expect(undoShortcutOf(press("x", { ctrlKey: true }))).toBeNull();
    expect(isUndoShortcut(press("z", { ctrlKey: true, defaultPrevented: true }))).toBe(false);
  });

  it("leaves Ctrl+Z to text fields, selects and editable regions", () => {
    const input = document.createElement("input");
    const textarea = document.createElement("textarea");
    const select = document.createElement("select");
    const editable = document.createElement("div");
    editable.setAttribute("contenteditable", "true");
    const inside = document.createElement("span");
    editable.appendChild(inside);
    for (const target of [input, textarea, select, inside]) {
      expect(isTextEntryTarget(target)).toBe(true);
      expect(undoShortcutOf(press("z", { ctrlKey: true, target }))).toBeNull();
    }
    expect(isTextEntryTarget(document.createElement("button"))).toBe(false);
    expect(isTextEntryTarget(null)).toBe(false);
  });

  it("shows the platform's shortcut and links money actions to the member's finance", () => {
    expect(shortcutLabel("undo", false)).toBe("Ctrl+Z");
    expect(shortcutLabel("redo", false)).toBe("Ctrl+Shift+Z");
    expect(shortcutLabel("undo", true)).toBe("⌘Z");
    expect(shortcutLabel("redo", true)).toBe("⇧⌘Z");
    expect(financePath({ person_user_id: "u 1" })).toBe("/admin/users/u%201?tab=finance");
    expect(financePath({ person_user_id: null })).toBe("/admin/finance");
    expect(financePath(null)).toBe("/admin/finance");
  });
});
