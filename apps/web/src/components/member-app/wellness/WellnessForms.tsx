"use client";

import { useState } from "react";
import { useMutation } from "@tanstack/react-query";
import { useTranslations } from "next-intl";

import {
  deleteWellnessEntry,
  logWellnessEntry,
  PORTION_KEYS,
  requestMealPhotoUpload,
  updateWellnessEntry,
  type MealPhoto,
  type MealSlot,
  type PortionKey,
  type WellnessEntry,
  type WellnessPlan,
} from "@/api/wellness";
import { VisibilityBadge } from "@/components/journal/VisibilityBadge";
import { useSession } from "@/components/session-provider";
import { useUiTranslations } from "@/i18n/ui";
import { preparePhoto } from "@/lib/media-files";
import { putPresigned } from "@/lib/presigned-upload";

import { wellnessErrorMessage } from "./wellness-errors";
import {
  hoursAndMinutes,
  mealSlots,
  nightInstants,
  occurredAt,
  sleepMinutes,
  stepPortion,
} from "./wellness-model";
import { ErrorLine, Pills, PrimaryButton, QuietButton, SheetSection, WellnessSheet } from "./WellnessSheet";
import { TimeInput } from "@/components/ui/DateInput";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { MealFoods } from "@/components/body-devices/MealFoods";
import type { MealFood } from "@/lib/body-devices";

const SLEEP_KINDS: ("night" | "nap")[] = ["night", "nap"];

const SCALE_5 = [1, 2, 3, 4, 5];

function useErrorText() {
  const t = useTranslations("MemberApp.wellness");
  const ui = useUiTranslations();
  return (error: unknown) => wellnessErrorMessage(error, (key) => t(key), ui);
}

/** Ύπνος (board 14, Q3 A): «Έπεσα» and «Ξύπνησα», the hours worked out, quality 1–5; naps apart. */
export function SleepSheet({
  day,
  night,
  usual,
  onClose,
  onSaved,
}: {
  day: string;
  night: WellnessEntry | null;
  usual: { bed: string; wake: string };
  onClose: () => void;
  onSaved: () => void;
}) {
  const t = useTranslations("MemberApp.wellness");
  const errorText = useErrorText();
  const { tokens } = useSession();
  const [nap, setNap] = useState(false);
  const [bed, setBed] = useState(night ? clock(night.value.bed_at) ?? usual.bed : usual.bed);
  const [wake, setWake] = useState(night ? clock(night.value.wake_at) ?? usual.wake : usual.wake);
  const [napMinutes, setNapMinutes] = useState(20);
  const [quality, setQuality] = useState<number | null>(typeof night?.value.quality === "number" ? night.value.quality : null);
  const minutes = nap ? napMinutes : sleepMinutes(bed, wake);
  const { hours, minutes: rest } = hoursAndMinutes(minutes);

  const save = useMutation({
    mutationFn: async () => {
      const token = tokens!.access_token;
      const value = nap
        ? { minutes: napMinutes, nap: true, ...(quality ? { quality } : {}) }
        : { ...nightInstants(day, bed, wake), ...(quality ? { quality } : {}) };
      if (night && !nap) return updateWellnessEntry(token, night.id, { value });
      const at = nap ? occurredAt(day, new Date()) : undefined;
      return logWellnessEntry(token, { kind: "sleep", value, ...(at ? { occurred_at: at } : {}) });
    },
    onSuccess: onSaved,
  });

  const remove = useMutation({
    mutationFn: async () => deleteWellnessEntry(tokens!.access_token, night!.id),
    onSuccess: onSaved,
  });

  return (
    <WellnessSheet
      title={t("sleep.title")}
      subtitle={night && night.source !== "manual" ? t(night.corrected ? "sleep.corrected" : "sleep.fromDevice", { source: t(`source.${night.source}`) }) : null}
      onClose={onClose}
    >
      <Pills
        options={SLEEP_KINDS}
        selected={[SLEEP_KINDS[nap ? 1 : 0]]}
        label={(value) => t(`sleep.${value}`)}
        onToggle={(value) => setNap(value === "nap")}
      />
      {nap ? (
        <label className="flex flex-col gap-1 text-sm font-semibold" style={{ color: "var(--text)" }}>
          {t("sleep.napMinutes")}
          <input
            type="number"
            min={5}
            max={240}
            step={5}
            value={napMinutes}
            onChange={(event) => setNapMinutes(Math.max(5, Math.min(240, Number(event.target.value) || 5)))}
            className="min-h-11 rounded-2xl px-4"
            style={{ background: "var(--panel-muted)", border: "1px solid var(--border)", color: "var(--text)" }}
          />
        </label>
      ) : (
        <div className="grid grid-cols-2 gap-3">
          <TimeField label={t("sleep.bed")} value={bed} onChange={setBed} />
          <TimeField label={t("sleep.wake")} value={wake} onChange={setWake} />
        </div>
      )}
      <p className="text-2xl font-extrabold tabular-nums" style={{ color: "var(--text)" }} aria-live="polite">
        {t("sleep.duration", { hours, minutes: rest })}
      </p>
      <SheetSection label={t("sleep.quality")}>
        <Pills
          options={SCALE_5}
          selected={quality ? [quality] : []}
          label={(value) => String(value)}
          onToggle={(value) => setQuality(quality === value ? null : value)}
        />
      </SheetSection>
      <ErrorLine message={errorText(save.error ?? remove.error)} />
      <PrimaryButton disabled={save.isPending || minutes <= 0} onClick={() => save.mutate()}>
        {save.isPending ? t("saving") : t("save")}
      </PrimaryButton>
      {night ? (
        <QuietButton danger disabled={remove.isPending} onClick={() => remove.mutate()}>
          {t("delete")}
        </QuietButton>
      ) : null}
    </WellnessSheet>
  );
}

function clock(iso: unknown): string | null {
  if (typeof iso !== "string") return null;
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return null;
  return `${String(date.getHours()).padStart(2, "0")}:${String(date.getMinutes()).padStart(2, "0")}`;
}

function TimeField({ label, value, onChange }: { label: string; value: string; onChange: (value: string) => void }) {
  return (
    <label className="flex flex-col gap-1 text-sm font-semibold" style={{ color: "var(--text)" }}>
      {label}
      <TimeInput
        value={value}
        onValueChange={(value) => value && onChange(value)}
        className="min-h-12 rounded-2xl px-4 text-lg tabular-nums"
        style={{ background: "var(--panel-muted)", border: "1px solid var(--border)", color: "var(--text)" }}
      />
    </label>
  );
}

type PhotoState = { mediaId: string | null; preview: string | null; uploading: boolean; failed: boolean };

/**
 * Γεύμα (board 14, Q4 A and Q5 B): a slot, in or out of plan («Όπως το ήθελα»
 * without a coach plan), an optional private photo and line of text, optional
 * hand portions, and (folded) hunger before and fullness after. No calories.
 */
export function MealSheet({
  day,
  slot: initialSlot,
  meal,
  plan,
  photo,
  photoTypes,
  onClose,
  onSaved,
}: {
  day: string;
  slot: MealSlot | null;
  meal: WellnessEntry | null;
  plan: WellnessPlan | null;
  photo: MealPhoto | null;
  photoTypes: string[];
  onClose: () => void;
  onSaved: () => void;
}) {
  const t = useTranslations("MemberApp.wellness");
  const errorText = useErrorText();
  const { tokens } = useSession();
  const value = meal?.value ?? {};
  const [slot, setSlot] = useState<MealSlot | null>((value.slot as MealSlot) ?? initialSlot);
  const [fit, setFit] = useState<"in_plan" | "off_plan" | null>((value.plan_fit as "in_plan" | "off_plan") ?? null);
  const [note, setNote] = useState(String(value.note ?? ""));
  const [portions, setPortions] = useState<Partial<Record<PortionKey, number>>>(
    (value.portions as Partial<Record<PortionKey, number>>) ?? {},
  );
  const [showPortions, setShowPortions] = useState(Boolean(plan?.portions) || Boolean(value.portions));
  const [showHunger, setShowHunger] = useState(Boolean(value.hunger_before || value.fullness_after));
  const [hunger, setHunger] = useState<number | null>((value.hunger_before as number) ?? null);
  const [fullness, setFullness] = useState<number | null>((value.fullness_after as number) ?? null);
  const [picked, setPicked] = useState<PhotoState>({
    mediaId: (value.media_id as string) ?? null,
    preview: photo?.thumb_url ?? null,
    uploading: false,
    failed: false,
  });
  const fitKey = plan ? "plan" : "own";
  // ADR-376: what was eaten, from a barcode scan or the person's own foods.
  const [foods, setFoods] = useState<MealFood[]>(Array.isArray(value.foods) ? (value.foods as MealFood[]) : []);
  const tFoods = useTranslations("BodyDevices");

  async function upload(file: File) {
    const token = tokens!.access_token;
    setPicked({ mediaId: null, preview: URL.createObjectURL(file), uploading: true, failed: false });
    try {
      const prepared = await preparePhoto(file, "original");
      const reserved = await requestMealPhotoUpload(token, {
        content_type: prepared.contentType,
        byte_size: prepared.blob.size,
      });
      await putPresigned(reserved.upload_url, prepared.blob, reserved.required_headers);
      setPicked((current) => ({ ...current, mediaId: reserved.media_id, uploading: false }));
    } catch {
      setPicked((current) => ({ ...current, uploading: false, failed: true }));
    }
  }

  const save = useMutation({
    mutationFn: async () => {
      const token = tokens!.access_token;
      const cleanPortions = Object.fromEntries(Object.entries(portions).filter(([, amount]) => amount && amount > 0));
      const mealValue = {
        ...(slot ? { slot } : {}),
        ...(fit ? { plan_fit: fit } : {}),
        ...(note.trim() ? { note: note.trim() } : {}),
        ...(picked.mediaId ? { media_id: picked.mediaId } : {}),
        ...(Object.keys(cleanPortions).length ? { portions: cleanPortions } : {}),
        ...(hunger ? { hunger_before: hunger } : {}),
        ...(fullness ? { fullness_after: fullness } : {}),
        ...(foods.length ? { foods } : {}),
      };
      if (meal) return updateWellnessEntry(token, meal.id, { value: mealValue });
      const at = occurredAt(day, new Date());
      return logWellnessEntry(token, { kind: "meal", value: mealValue, ...(at ? { occurred_at: at } : {}) });
    },
    onSuccess: onSaved,
  });

  const remove = useMutation({
    mutationFn: async () => deleteWellnessEntry(tokens!.access_token, meal!.id),
    onSuccess: onSaved,
  });

  return (
    <WellnessSheet title={slot ? t(`slot.${slot}`) : t("meal.title")} onClose={onClose}>
      <SheetSection label={t("meal.slot")}>
        <Pills
          options={mealSlots(plan)}
          selected={slot ? [slot] : []}
          label={(value) => t(`slot.${value}`)}
          onToggle={(value) => setSlot(slot === value ? null : value)}
        />
      </SheetSection>
      <SheetSection label={t(`meal.fitLabel.${fitKey}`)}>
        <Pills
          options={["in_plan", "off_plan"] as ("in_plan" | "off_plan")[]}
          selected={fit ? [fit] : []}
          label={(value) => t(`meal.fit.${fitKey}.${value}`)}
          onToggle={(value) => setFit(fit === value ? null : value)}
        />
      </SheetSection>
      <SheetSection label={t("meal.photo")}>
        <div className="flex items-center gap-3">
          {picked.preview ? (
            // eslint-disable-next-line @next/next/no-img-element
            <img src={picked.preview} alt="" className="h-16 w-16 rounded-xl object-cover" />
          ) : null}
          <label
            className="flex min-h-11 cursor-pointer items-center rounded-2xl px-4 text-sm font-semibold"
            style={{ border: "1px solid var(--border)", color: "var(--text)" }}
          >
            {picked.preview ? t("meal.photoChange") : t("meal.photoAdd")}
            <input
              type="file"
              accept={photoTypes.join(",") || "image/*"}
              className="sr-only"
              onChange={(event) => {
                const file = event.target.files?.[0];
                if (file) void upload(file);
              }}
            />
          </label>
          {picked.preview ? (
            <button
              type="button"
              className="text-sm font-semibold"
              style={{ color: "var(--dim)" }}
              onClick={() => setPicked({ mediaId: null, preview: null, uploading: false, failed: false })}
            >
              {t("meal.photoRemove")}
            </button>
          ) : null}
        </div>
        {!picked.uploading && picked.failed ? (
          <ErrorNotice variant="field">{t("meal.photoFailed")}</ErrorNotice>
        ) : (
          <p className="text-xs" style={{ color: "var(--dim)" }}>
            {picked.uploading ? t("meal.photoUploading") : t("meal.photoPrivate")}
          </p>
        )}
      </SheetSection>
      <SheetSection label={tFoods("foods.label")}>
        <MealFoods foods={foods} onChange={setFoods} />
      </SheetSection>
      <label className="flex flex-col gap-1 text-sm font-semibold" style={{ color: "var(--text)" }}>
        {t("meal.note")}
        <input
          value={note}
          maxLength={280}
          onChange={(event) => setNote(event.target.value)}
          className="min-h-11 rounded-2xl px-4"
          style={{ background: "var(--panel-muted)", border: "1px solid var(--border)", color: "var(--text)" }}
        />
      </label>
      <Disclosure open={showPortions} onToggle={() => setShowPortions(!showPortions)} label={t("meal.portions")}>
        <p className="text-xs" style={{ color: "var(--dim)" }}>{t("meal.portionsHint")}</p>
        {PORTION_KEYS.map((key) => (
          <Stepper
            key={key}
            label={t(`portion.${key}`)}
            value={portions[key] ?? 0}
            onChange={(amount) => setPortions((current) => ({ ...current, [key]: amount }))}
          />
        ))}
      </Disclosure>
      <Disclosure open={showHunger} onToggle={() => setShowHunger(!showHunger)} label={t("meal.hungerLabel")}>
        <SheetSection label={t("meal.hunger")}>
          <Pills options={SCALE_5} selected={hunger ? [hunger] : []} label={String} onToggle={(v) => setHunger(hunger === v ? null : v)} />
        </SheetSection>
        <SheetSection label={t("meal.fullness")}>
          <Pills options={SCALE_5} selected={fullness ? [fullness] : []} label={String} onToggle={(v) => setFullness(fullness === v ? null : v)} />
        </SheetSection>
      </Disclosure>
      {meal ? (
        <div className="flex items-center gap-2 text-xs" style={{ color: "var(--dim)" }}>
          {t("whoSees")}
          <VisibilityBadge
            item={{
              kind: "wellness_entry",
              id: meal.id,
              journal_visibility: meal.journal_visibility,
              choosable_visibilities: meal.organization_id ? ["private", "coach_can_view", "coach_reply_requested"] : ["private"],
            }}
            onChanged={onSaved}
          />
        </div>
      ) : (
        <p className="text-xs" style={{ color: "var(--dim)" }}>{t("onlyMe")}</p>
      )}
      <ErrorLine message={errorText(save.error ?? remove.error)} />
      <PrimaryButton disabled={save.isPending || picked.uploading} onClick={() => save.mutate()}>
        {save.isPending ? t("saving") : t("save")}
      </PrimaryButton>
      {meal ? (
        <QuietButton danger disabled={remove.isPending} onClick={() => remove.mutate()}>
          {t("delete")}
        </QuietButton>
      ) : null}
    </WellnessSheet>
  );
}

function Disclosure({
  open,
  onToggle,
  label,
  children,
}: {
  open: boolean;
  onToggle: () => void;
  label: string;
  children: React.ReactNode;
}) {
  return (
    <div className="flex flex-col gap-3">
      <button
        type="button"
        aria-expanded={open}
        onClick={onToggle}
        className="flex min-h-11 items-center justify-between text-sm font-semibold"
        style={{ color: "var(--text)" }}
      >
        {label}
        <span aria-hidden="true">{open ? "▴" : "▾"}</span>
      </button>
      {open ? children : null}
    </div>
  );
}

function Stepper({ label, value, onChange }: { label: string; value: number; onChange: (value: number) => void }) {
  const t = useTranslations("MemberApp.wellness");
  return (
    <div className="flex items-center justify-between gap-3">
      <span className="text-sm" style={{ color: "var(--text)" }}>{label}</span>
      <div className="flex items-center gap-2">
        <button
          type="button"
          aria-label={t("less", { what: label })}
          onClick={() => onChange(stepPortion(value, -0.5))}
          className="hit-area h-9 w-9 rounded-full text-lg font-bold"
          style={{ background: "var(--panel-raised)", color: "var(--text)" }}
        >
          −
        </button>
        <span className="w-8 text-center font-bold tabular-nums" style={{ color: "var(--text)" }} aria-live="polite">
          {value}
        </span>
        <button
          type="button"
          aria-label={t("more", { what: label })}
          onClick={() => onChange(stepPortion(value, 0.5))}
          className="hit-area h-9 w-9 rounded-full text-lg font-bold"
          style={{ background: "var(--panel-raised)", color: "var(--text)" }}
        >
          +
        </button>
      </div>
    </div>
  );
}
