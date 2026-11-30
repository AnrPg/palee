"use client";

import { useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { useLocale, useTranslations } from "next-intl";

import { dayWorkoutWods, removeDayWorkout, setDayWorkout, type DayWorkout } from "@/api/day-workouts";
import type { ClassTypeRecord, ScheduleLocation, ScheduleSlot } from "@/api/schedule";
import {
  ALL_CLASSES,
  DayWorkoutPreviewNote,
  DayWorkoutScopeFields,
  scopeIsComplete,
  scopeRequest,
  type DayWorkoutScopeValue,
} from "@/components/schedule/DayWorkoutFields";
import { dayLabel, dayWorkoutScope, dayWorkoutsOn, inheritedFrom } from "@/components/schedule/day-workouts";
import { WodListPicker } from "@/components/schedule/WodListPicker";
import { WodPickerDialog, useWodSuggestions } from "@/components/schedule/WodPicker";
import { SPARK_CREATE_STYLE } from "@/lib/spark";
import { Dialog, DialogButton } from "@/components/ui/Dialog";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { ContextualWorkoutCreator } from "@/components/workouts/creation/ContextualWorkoutCreator";
import { WorkoutPreviewDetail } from "@/components/workouts/WorkoutPreviewDetail";
import { localizeError } from "@/i18n/presentation";
import { useUiTranslations } from "@/i18n/ui";

/** ADR-847: `workoutIds` are the day's WODs in order (the first is the day's WOD). */
type RuleTarget = { rule: DayWorkout; index: number };

/** ADR-847: a day WOD's WODs in order (the first is its `master_workout_id`). */
const ruleIds = (rule: DayWorkout) => [rule.master_workout_id, ...(rule.additional_workout_ids ?? [])];

type Editing = { rule: DayWorkout | null; workoutIds: string[]; scope: DayWorkoutScopeValue; replaceOwn: boolean };

/**
 * ADR-230: the WOD of one day, opened from the day's strip in the schedule.
 * Lists the day's WODs (each for every class or for some class types) and
 * edits one: the WOD (suggestions, search, «+ Νέο WOD» that comes back
 * filled in), which classes it is for, and a preview of what it changes.
 *
 * ADR-847: a day may hold several WODs («+ WOD»), like a class; the classes
 * that inherit take them all, in order.
 */
export function DayWorkoutDialog({
  token,
  date,
  timeZone,
  dayWorkouts,
  slots,
  classTypes,
  locations = [],
  onClose,
  onChanged,
}: {
  token: string;
  /** The gym's date, YYYY-MM-DD. */
  date: string;
  timeZone: string | null;
  dayWorkouts: DayWorkout[];
  /** The schedule's classes (to count what each day WOD reaches). */
  slots: ScheduleSlot[];
  classTypes: ClassTypeRecord[];
  locations?: ScheduleLocation[];
  onClose: () => void;
  onChanged: () => void;
}) {
  const t = useTranslations("Schedule");
  const tWods = useTranslations("ClassWods");
  const i18n = useUiTranslations();
  const locale = useLocale();
  const queryClient = useQueryClient();
  const rules = dayWorkoutsOn(dayWorkouts, date, classTypes);
  const [editing, setEditing] = useState<Editing | null>(() =>
    rules.length ? null : { rule: null, workoutIds: [], scope: ALL_CLASSES, replaceOwn: false },
  );
  const [confirmRemove, setConfirmRemove] = useState<string | null>(null);
  // ADR-847: in the list, which day WOD's WOD is being changed (index < its
  // length) or added (index = its length), from the library or «+ Νέο WOD».
  const [picking, setPicking] = useState<RuleTarget | null>(null);
  const [creatingFor, setCreatingFor] = useState<RuleTarget | null>(null);
  const suggestions = useWodSuggestions(token, date, picking?.rule.class_type_id ?? null);
  // ADR-847: «+ Νέο WOD» fills the WOD at this index (the list's length: a new one).
  const [creatingWod, setCreatingWod] = useState<number | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const dateLabel = dayLabel(date, locale);
  const scopeName = (rule: Pick<DayWorkout, "class_type_id" | "location_id">) =>
    dayWorkoutScope(rule, {
      allClasses: t("dayWodScopeAll"),
      classType: (id) => classTypes.find((type) => type.id === id)?.name,
      location: (id) => locations.find((location) => location.id === id)?.name,
    });

  const request =
    editing?.workoutIds.length && scopeIsComplete(editing.scope)
      ? {
          date,
          master_workout_id: editing.workoutIds[0]!,
          additional_workout_ids: editing.workoutIds.slice(1),
          ...scopeRequest(editing.scope),
        }
      : null;

  async function done() {
    await queryClient.invalidateQueries({ queryKey: ["day-workout-preview"] });
    onChanged();
  }

  async function save() {
    if (!request || !editing) return;
    setBusy(true);
    setError(null);
    try {
      await setDayWorkout(token, { ...request, replace_own: editing.replaceOwn });
      await done();
      onClose();
    } catch (saveError) {
      setError(localizeError(saveError, i18n));
    } finally {
      setBusy(false);
    }
  }

  /**
   * ADR-847: saves one day WOD with a new list of WODs, right from the list
   * («Αλλαγή» or «Αφαίρεση» of one WOD, «+ WOD», «+ Νέο WOD»). Its scope stays.
   */
  async function saveList(rule: DayWorkout, ids: string[]) {
    const unique = ids.filter((id, at) => ids.indexOf(id) === at);
    if (!unique.length) return;
    setBusy(true);
    setError(null);
    try {
      await setDayWorkout(token, {
        date,
        master_workout_id: unique[0]!,
        additional_workout_ids: unique.slice(1),
        class_type_ids: rule.class_type_id ? [rule.class_type_id] : [],
        location_id: rule.location_id,
      });
      await done();
    } catch (saveError) {
      setError(localizeError(saveError, i18n));
    } finally {
      setBusy(false);
    }
  }

  function placeAt(rule: DayWorkout, index: number, workoutId: string) {
    const ids = ruleIds(rule);
    return saveList(rule, index < ids.length ? ids.map((id, at) => (at === index ? workoutId : id)) : [...ids, workoutId]);
  }

  /** «Αφαίρεση» of one WOD; the last one asks first, since it removes the day WOD. */
  function removeWod(rule: DayWorkout, workoutId: string) {
    const ids = ruleIds(rule);
    if (ids.length <= 1) {
      setConfirmRemove(rule.id);
      return;
    }
    void saveList(rule, ids.filter((id) => id !== workoutId));
  }

  async function remove(rule: DayWorkout) {
    setBusy(true);
    setError(null);
    try {
      await removeDayWorkout(token, rule.id);
      setConfirmRemove(null);
      await done();
      if (rules.length <= 1) onClose();
    } catch (removeError) {
      setError(localizeError(removeError, i18n));
    } finally {
      setBusy(false);
    }
  }

  return (
    <>
      <Dialog
        onClose={onClose}
        dismissible={!busy}
        eyebrow={dateLabel}
        title={t("dayWodTitle")}
        description={t("dayWodIntro")}
        size="lg"
        variant="center"
        testId="day-wod-dialog"
        footer={
          editing ? (
            <>
              <DialogButton tone="ghost" onClick={() => (rules.length ? setEditing(null) : onClose())} disabled={busy}>
                {rules.length ? t("dayWodBackToList") : i18n("cancel77dfd21")}
              </DialogButton>
              <DialogButton tone="primary" onClick={() => void save()} disabled={busy || !request} testId="day-wod-save">
                {t("dayWodSave")}
              </DialogButton>
            </>
          ) : (
            <>
              <DialogButton tone="ghost" onClick={onClose} disabled={busy}>
                {i18n("closefeb3e25")}
              </DialogButton>
              <DialogButton
                tone="secondary"
                onClick={() => setEditing({ rule: null, workoutIds: [], scope: { ...ALL_CLASSES, mode: "types" }, replaceOwn: false })}
                disabled={busy}
              >
                {t("dayWodAddScope")}
              </DialogButton>
            </>
          )
        }
      >
        <div className="space-y-4">
          {editing ? (
            <>
              <WodListPicker
                label={editing.rule ? `${t("dayWodWorkoutLabel")} · ${scopeName(editing.rule)}` : t("dayWodWorkoutLabel")}
                token={token}
                values={editing.workoutIds}
                onChange={(workoutIds) => setEditing((current) => (current ? { ...current, workoutIds } : current))}
                onCreateNew={(index) => setCreatingWod(index)}
                date={date}
                classTypeId={editing.scope.mode === "types" ? editing.scope.classTypeIds[0] ?? null : null}
                addLabel={tWods("addWodToDay")}
                disabled={busy}
                testId="day-wod-list-picker"
              />
              {editing.rule ? null : (
                <DayWorkoutScopeFields
                  value={editing.scope}
                  onChange={(scope) => setEditing((current) => (current ? { ...current, scope } : current))}
                  classTypes={classTypes}
                  locations={locations}
                  disabled={busy}
                />
              )}
              <DayWorkoutPreviewNote
                token={token}
                request={request}
                replaceOwn={editing.replaceOwn}
                onReplaceOwnChange={(replaceOwn) => setEditing((current) => (current ? { ...current, replaceOwn } : current))}
                timeZone={timeZone}
              />
            </>
          ) : (
            <ul className="space-y-2" data-testid="day-wod-list">
              {rules.map((rule) => (
                <DayRuleCard
                  key={rule.id}
                  rule={rule}
                  scopeName={scopeName(rule)}
                  followers={inheritedFrom(rule, slots).length}
                  busy={busy}
                  confirmingRemove={confirmRemove === rule.id}
                  onChange={(index) => setPicking({ rule, index })}
                  onRemove={(workoutId) => removeWod(rule, workoutId)}
                  onConfirmRemove={() => void remove(rule)}
                  onCancelRemove={() => setConfirmRemove(null)}
                  onAdd={() => setPicking({ rule, index: ruleIds(rule).length })}
                  onCreateNew={() => setCreatingFor({ rule, index: ruleIds(rule).length })}
                />
              ))}
            </ul>
          )}

          {error ? <ErrorNotice>{error}</ErrorNotice> : null}
        </div>
      </Dialog>

      {picking ? (
        <WodPickerDialog
          label={`${t("dayWodWorkoutLabel")} · ${scopeName(picking.rule)}`}
          token={token}
          value={ruleIds(picking.rule)[picking.index] ?? null}
          date={date}
          suggestions={suggestions.data}
          suggestionsLoading={suggestions.isLoading}
          onChoose={(choice) => {
            const target = picking;
            setPicking(null);
            if (choice) void placeAt(target.rule, target.index, choice.id);
          }}
          onCreateNew={() => {
            setCreatingFor(picking);
            setPicking(null);
          }}
          onClose={() => setPicking(null)}
        />
      ) : null}

      {creatingFor ? (
        <ContextualWorkoutCreator
          target={t("dayWodNewTarget", { date: dateLabel })}
          onPublished={(workoutId) => void placeAt(creatingFor.rule, creatingFor.index, workoutId)}
          onClose={() => setCreatingFor(null)}
        />
      ) : null}

      {creatingWod !== null ? (
        <ContextualWorkoutCreator
          target={t("dayWodNewTarget", { date: dateLabel })}
          onPublished={(workoutId) =>
            setEditing((current) => {
              if (!current) return current;
              const ids = current.workoutIds;
              const next = creatingWod < ids.length ? ids.map((id, at) => (at === creatingWod ? workoutId : id)) : [...ids, workoutId];
              return { ...current, workoutIds: next.filter((id, at) => next.indexOf(id) === at) };
            })
          }
          onClose={() => setCreatingWod(null)}
        />
      ) : null}
    </>
  );
}

/**
 * ADR-847 (ANR, 2026-11-30): one day WOD in the list. «Αλλαγή» and
 * «Αφαίρεση» belong to each WOD; «+ WOD» (from the library) and the green
 * «+ Νέο WOD» add one more to the day, below its WODs, never inside one.
 */
function DayRuleCard({
  rule,
  scopeName,
  followers,
  busy,
  confirmingRemove,
  onChange,
  onRemove,
  onConfirmRemove,
  onCancelRemove,
  onAdd,
  onCreateNew,
}: {
  rule: DayWorkout;
  scopeName: string;
  followers: number;
  busy: boolean;
  confirmingRemove: boolean;
  onChange: (index: number) => void;
  onRemove: (workoutId: string) => void;
  onConfirmRemove: () => void;
  onCancelRemove: () => void;
  onAdd: () => void;
  onCreateNew: () => void;
}) {
  const t = useTranslations("Schedule");
  const tWods = useTranslations("ClassWods");
  const i18n = useUiTranslations();
  const ids = ruleIds(rule);
  const wods = dayWorkoutWods(rule);
  const pill = "rounded-full px-3 py-1.5 text-xs font-semibold disabled:opacity-60";

  return (
    <li className="rounded-2xl px-4 py-3" style={{ background: "var(--panel-muted)", border: "1px solid var(--border)" }} data-testid="day-wod-rule">
      <p className="text-xs font-semibold uppercase tracking-[0.14em]" style={{ color: "var(--dim)" }}>
        {scopeName}
      </p>
      <p className="mt-0.5 text-xs" style={{ color: "var(--muted)" }}>
        {t("dayWodInheritedCount", { count: followers })}
      </p>

      <ol className="mt-3 space-y-3">
        {ids.map((id, index) => {
          const workout = wods.find((item) => item.id === id) ?? null;
          return (
            <li key={id} className="rounded-2xl p-3" style={{ background: "var(--card)", border: "1px solid var(--border)" }} data-testid="day-wod-item">
              <div className="flex flex-wrap items-start justify-between gap-2">
                <p className="min-w-0 flex-1 truncate text-sm font-semibold" style={{ color: "var(--text)" }}>
                  {ids.length > 1 ? `${tWods("listWodNumber", { number: index + 1 })} · ` : ""}
                  {workout?.title ?? "WOD"}
                </p>
                <div className="flex shrink-0 flex-wrap gap-2">
                  <button
                    type="button"
                    className={pill}
                    style={{ background: "var(--panel-muted)", color: "var(--text-soft)" }}
                    onClick={() => onChange(index)}
                    disabled={busy}
                    data-testid="day-wod-item-change"
                  >
                    {t("dayWodChange")}
                  </button>
                  <button
                    type="button"
                    className={pill}
                    style={{ background: "color-mix(in srgb, var(--danger) 10%, transparent)", color: "var(--danger)" }}
                    onClick={() => onRemove(id)}
                    disabled={busy}
                    data-testid="day-wod-item-remove"
                  >
                    {t("dayWodRemove")}
                  </button>
                </div>
              </div>
              {/* The whole WOD, never its name alone. */}
              {workout?.sections ? (
                <div className="mt-3" data-testid="day-wod-preview">
                  <WorkoutPreviewDetail
                    sections={workout.sections}
                    content={workout.content}
                    authoringMode={workout.authoring_mode}
                    freeTextBody={workout.free_text_body}
                    freeTextDocument={workout.free_text_document}
                    initiallyExpanded
                  />
                </div>
              ) : null}
            </li>
          );
        })}
      </ol>

      {confirmingRemove ? (
        <div className="mt-3 flex flex-wrap items-center gap-2 text-xs" style={{ color: "var(--text-soft)" }}>
          <span className="flex-1">{t("dayWodRemoveConfirm", { count: followers })}</span>
          <button
            type="button"
            className="rounded-full px-3 py-1.5 font-semibold"
            style={{ background: "var(--danger)", color: "var(--primary-contrast)" }}
            onClick={onConfirmRemove}
            disabled={busy}
          >
            {t("dayWodRemoveYes")}
          </button>
          <button
            type="button"
            className="rounded-full px-3 py-1.5 font-semibold"
            style={{ background: "var(--card)", color: "var(--text-soft)" }}
            onClick={onCancelRemove}
            disabled={busy}
          >
            {i18n("cancel77dfd21")}
          </button>
        </div>
      ) : null}

      {/* ADR-847: adds one more WOD to this day WOD, never replaces one. */}
      <div className="mt-3 flex flex-wrap gap-2" data-testid="day-wod-add-more-row">
        <button
          type="button"
          className="flex min-h-9 items-center rounded-full px-3.5 text-sm font-semibold disabled:opacity-60"
          style={{ border: "1px dashed var(--border-strong)", color: "var(--text-soft)" }}
          onClick={onAdd}
          disabled={busy}
          aria-label={tWods("addWodToDay")}
          data-testid="day-wod-add-more"
        >
          {tWods("addWodChip")}
        </button>
        <button
          type="button"
          className="flex min-h-9 items-center rounded-full px-3.5 text-sm font-semibold disabled:opacity-60"
          style={SPARK_CREATE_STYLE}
          onClick={onCreateNew}
          disabled={busy}
          data-testid="day-wod-create-new"
        >
          + {t("wodPickerNew")}
        </button>
      </div>
    </li>
  );
}
