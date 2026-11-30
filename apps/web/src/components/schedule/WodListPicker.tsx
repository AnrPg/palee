"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";

import { WodPicker } from "@/components/schedule/WodPicker";
import { SPARK_CREATE_STYLE } from "@/lib/spark";

/**
 * ADR-847: the WODs of a class or of a day, in order, in a form. The first
 * is the field it always was (the class's WOD); «+ WOD» adds another one
 * below, each with its own picker, ↑ ↓ to reorder and × to remove. With a
 * single WOD the form looks as before, plus the small «+ WOD». The green
 * «+ Νέο WOD» sits beside «+ WOD» for the list, and inside a field only
 * while it is empty, so a filled WOD's own controls only change or remove it.
 *
 * `onCreateNew(index)` leaves the form for «+ Νέο WOD»; the parent puts the
 * published WOD at that index (`values.length` = a new one at the end).
 */
export function WodListPicker({
  label,
  token,
  values,
  onChange,
  onCreateNew,
  date,
  classTypeId,
  noneHint,
  disabled = false,
  addLabel,
  testId = "wod-list",
}: {
  label: string;
  token: string;
  values: string[];
  onChange: (values: string[]) => void;
  onCreateNew: (index: number) => void;
  date: string | null;
  classTypeId?: string | null;
  noneHint?: string;
  disabled?: boolean;
  /** What «+ WOD» adds to, for screen readers (default: the class). */
  addLabel?: string;
  testId?: string;
}) {
  const t = useTranslations("ClassWods");
  const tSchedule = useTranslations("Schedule");
  // An empty picker under the list while a new WOD is being chosen.
  const [adding, setAdding] = useState(false);

  function setAt(index: number, workoutId: string | null) {
    if (!workoutId) {
      onChange(values.filter((_, at) => at !== index));
      return;
    }
    const next = index >= values.length ? [...values, workoutId] : values.map((id, at) => (at === index ? workoutId : id));
    // A WOD is in the list once: picking one already there keeps the first.
    onChange(next.filter((id, at) => next.indexOf(id) === at));
  }

  function move(index: number, step: -1 | 1) {
    const to = index + step;
    if (to < 0 || to >= values.length) return;
    const next = [...values];
    [next[index], next[to]] = [next[to]!, next[index]!];
    onChange(next);
  }

  const rows = adding ? [...values, null] : values.length ? values : [null];
  const several = values.length > 1;
  const control = "flex h-9 min-w-9 items-center justify-center rounded-full px-2 text-sm font-semibold disabled:opacity-40";

  return (
    <div className="space-y-3" data-testid={testId}>
      {rows.map((value, index) => (
        <div key={`${index}-${value ?? "new"}`} className="space-y-1" data-testid="wod-list-item">
          <WodPicker
            label={index === 0 && !several && !adding ? label : `${label} · ${t("listWodNumber", { number: index + 1 })}`}
            token={token}
            value={value}
            onChange={(workoutId) => {
              if (index >= values.length) setAdding(false);
              setAt(index, workoutId);
            }}
            onCreateNew={() => onCreateNew(index)}
            date={date}
            classTypeId={classTypeId}
            noneHint={noneHint}
            showCreate={!value}
          />
          {(several && index < values.length) || index >= values.length ? (
            <div className="flex justify-end gap-1">
              {several && index < values.length ? (
                <>
                  <button
                    type="button"
                    className={control}
                    style={{ color: "var(--text-soft)" }}
                    aria-label={t("moveEarlier")}
                    disabled={disabled || index === 0}
                    onClick={() => move(index, -1)}
                  >
                    ↑
                  </button>
                  <button
                    type="button"
                    className={control}
                    style={{ color: "var(--text-soft)" }}
                    aria-label={t("moveLater")}
                    disabled={disabled || index === values.length - 1}
                    onClick={() => move(index, 1)}
                  >
                    ↓
                  </button>
                </>
              ) : null}
              {index >= values.length ? (
                <button
                  type="button"
                  className={control}
                  style={{ color: "var(--text-soft)" }}
                  disabled={disabled}
                  onClick={() => setAdding(false)}
                  data-testid="wod-list-cancel-add"
                >
                  {t("listCancelAdd")}
                </button>
              ) : null}
            </div>
          ) : null}
        </div>
      ))}
      {values.length && !adding ? (
        <div className="flex flex-wrap gap-2" data-testid="wod-list-actions">
        <button
          type="button"
          disabled={disabled}
          data-testid="wod-list-add"
          aria-label={addLabel ?? t("addWod")}
          className="flex min-h-9 items-center rounded-full px-3.5 text-sm font-semibold disabled:opacity-60"
          style={{ border: "1px dashed var(--border-strong)", color: "var(--text-soft)" }}
          onClick={() => setAdding(true)}
        >
          {t("addWodChip")}
        </button>
        {/* ANR (2026-11-30): the green «+ Νέο WOD» on every surface, for the list. */}
        <button
          type="button"
          disabled={disabled}
          data-testid="wod-list-create-new"
          className="flex min-h-9 items-center rounded-full px-3.5 text-sm font-semibold disabled:opacity-60"
          style={SPARK_CREATE_STYLE}
          onClick={() => onCreateNew(values.length)}
        >
          + {tSchedule("wodPickerNew")}
        </button>
        </div>
      ) : null}
    </div>
  );
}
