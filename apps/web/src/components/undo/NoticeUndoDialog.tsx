"use client";

import { useTranslations } from "next-intl";

import type { UndoItem } from "@/api/undo";
import { Dialog, DialogButton } from "@/components/ui/Dialog";
import { useUndoItemText } from "@/components/undo/staff-undo-context";

/**
 * ADR-860 (pick 6): members were already told about the action and its 5″
 * have passed, so undoing it sends them a short correction. Asks first.
 */
export function NoticeUndoDialog({
  item,
  busy,
  onConfirm,
  onClose,
}: {
  item: UndoItem;
  busy: boolean;
  onConfirm: () => void;
  onClose: () => void;
}) {
  const t = useTranslations("StaffUndo");
  const describe = useUndoItemText();

  // The standard modal layer: equal layers stack in the order they opened
  // (globals.css layering scale), so it sits above a class sheet left open.
  return (
    <Dialog
      onClose={onClose}
      title={t("undoAria", { item: describe(item) })}
      size="sm"
      variant="center"
      dismissible={!busy}
      testId="notice-undo-dialog"
      footer={
        <>
          <DialogButton onClick={onClose} disabled={busy} testId="notice-undo-cancel">
            {t("noticeCancel")}
          </DialogButton>
          <DialogButton tone="primary" onClick={onConfirm} disabled={busy} testId="notice-undo-confirm">
            {t("noticeConfirm")}
          </DialogButton>
        </>
      }
    >
      <p className="text-sm leading-6" style={{ color: "var(--text-soft)" }}>
        {t("noticeBody")}
      </p>
    </Dialog>
  );
}
