"use client";

import dynamic from "next/dynamic";
import { useEffect, useState, useSyncExternalStore } from "react";
import { useTranslations } from "next-intl";

import { searchNeighbourhoods, type PlaceSuggestion } from "@/api/around";
import type { MessageLocationRequest } from "@/api/conversations";
import type { Pin } from "@/components/admin/location/LocationPinMap";
import { useSession } from "@/components/session-provider";
import { Dialog, DialogButton } from "@/components/ui/Dialog";
import { ErrorNotice } from "@/components/ui/ErrorNotice";
import { fixOf, LIVE_MINUTES, locationRequest, type Fix, type LiveMinutes } from "@/lib/message-attachments";
import { backgroundLocationSupported } from "@/lib/platform/background-location";

const LocationPinMap = dynamic(() => import("@/components/admin/location/LocationPinMap"), { ssr: false });

type Step = "choose" | "pin" | "live";

const noSubscription = () => () => undefined;
type GeoError = "denied" | "unavailable" | null;

/** The device's position once (the browser asks for permission the first time). */
function currentFix(): Promise<Fix> {
  return new Promise((resolve, reject) => {
    if (typeof navigator === "undefined" || !navigator.geolocation) return reject(new Error("unavailable"));
    navigator.geolocation.getCurrentPosition(
      (position) => resolve(fixOf(position)),
      (error) => reject(new Error(error.code === error.PERMISSION_DENIED ? "denied" : "unavailable")),
      { enableHighAccuracy: true, timeout: 15_000, maximumAge: 30_000 },
    );
  });
}

/**
 * «Τοποθεσία» (ADR-1090, mockup pick C): send where you are now, a point
 * you pick on the map (drag the pin, tap the map or search an address), or
 * your live location for 15′, 1 h or 8 h. Nothing is sent until «Στείλε».
 */
export function LocationSheet({ onClose, onPick }: { onClose: () => void; onPick: (location: MessageLocationRequest) => void }) {
  const t = useTranslations("MessageExtras");
  // Inside the apps a live location also moves in the background.
  const inBackground = useSyncExternalStore(noSubscription, backgroundLocationSupported, () => false);
  const [step, setStep] = useState<Step>("choose");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<GeoError>(null);
  const [pin, setPin] = useState<Pin | null>(null);
  const [label, setLabel] = useState("");
  const [minutes, setMinutes] = useState<LiveMinutes>(60);

  async function locate(then: (fix: Fix) => void) {
    setBusy(true);
    setError(null);
    try {
      then(await currentFix());
    } catch (caught) {
      setError(caught instanceof Error && caught.message === "denied" ? "denied" : "unavailable");
    } finally {
      setBusy(false);
    }
  }

  const errorNotice = error ? <ErrorNotice>{t(error === "denied" ? "geoDenied" : "geoUnavailable")}</ErrorNotice> : null;

  if (step === "pin") {
    return (
      <Dialog
        onClose={onClose}
        title={t("pinTitle")}
        size="lg"
        variant="sheet"
        testId="message-location-pin"
        footer={
          <DialogButton
            tone="primary"
            disabled={!pin}
            onClick={() => pin && onPick(locationRequest("pinned", { lat: pin.latitude, lng: pin.longitude }, { label }))}
          >
            {t("addPoint")}
          </DialogButton>
        }
      >
        <div className="flex flex-col gap-3">
          <PlaceSearch
            onPick={(place) => {
              setPin({ latitude: place.latitude, longitude: place.longitude });
              setLabel(place.name);
            }}
          />
          <div className="h-64 overflow-hidden rounded-2xl" style={{ background: "var(--media)" }}>
            <LocationPinMap pin={pin} label={label} ariaLabel={t("pinMap")} onMove={setPin} />
          </div>
          <label className="flex flex-col gap-1 text-xs font-semibold" style={{ color: "var(--text-soft)" }}>
            {t("pointName")}
            <input
              value={label}
              maxLength={120}
              onChange={(event) => setLabel(event.target.value)}
              placeholder={t("pointNamePlaceholder")}
              className="rounded-xl px-3 py-2 text-sm font-normal outline-none"
              style={{ background: "var(--card)", color: "var(--text)", border: "1px solid var(--border-strong)" }}
            />
          </label>
          <p className="text-xs" style={{ color: "var(--dim)" }}>
            {t("pinHint")}
          </p>
        </div>
      </Dialog>
    );
  }

  if (step === "live") {
    return (
      <Dialog
        onClose={onClose}
        title={t("liveTitle")}
        size="sm"
        variant="sheet"
        testId="message-location-live"
        footer={
          <DialogButton tone="primary" disabled={busy} onClick={() => void locate((fix) => onPick(locationRequest("live", fix, { liveMinutes: minutes })))}>
            {busy ? t("locating") : t("shareLive")}
          </DialogButton>
        }
      >
        <div className="flex flex-col gap-3">
          <div role="radiogroup" aria-label={t("liveFor")} className="flex flex-wrap gap-2">
            {LIVE_MINUTES.map((value) => (
              <button
                key={value}
                type="button"
                role="radio"
                aria-checked={minutes === value}
                onClick={() => setMinutes(value)}
                className="min-h-11 rounded-full px-4 text-sm font-semibold"
                style={
                  minutes === value
                    ? { background: "var(--primary)", color: "var(--primary-contrast)" }
                    : { background: "var(--card)", color: "var(--text)", border: "1px solid var(--border-strong)" }
                }
              >
                {t(`live_${value}`)}
              </button>
            ))}
          </div>
          <p className="text-xs" style={{ color: "var(--text-soft)" }}>
            {t(inBackground ? "liveHintApp" : "liveHint")}
          </p>
          {errorNotice}
        </div>
      </Dialog>
    );
  }

  return (
    <Dialog onClose={onClose} title={t("location")} size="sm" variant="sheet" testId="message-location-sheet">
      <div className="flex flex-col gap-2">
        <Choice
          label={busy ? t("locating") : t("sendMyLocation")}
          hint={t("sendMyLocationHint")}
          disabled={busy}
          onClick={() => void locate((fix) => onPick(locationRequest("current", fix)))}
        />
        <Choice label={t("pickPoint")} hint={t("pickPointHint")} onClick={() => setStep("pin")} />
        <Choice label={t("liveLocation")} hint={t("liveLocationHint")} onClick={() => setStep("live")} />
        {errorNotice}
      </div>
    </Dialog>
  );
}

function Choice({ label, hint, onClick, disabled = false }: { label: string; hint: string; onClick: () => void; disabled?: boolean }) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={disabled}
      className="flex min-h-14 flex-col justify-center rounded-2xl px-4 py-3 text-start disabled:opacity-50"
      style={{ background: "var(--panel-raised)", border: "1px solid var(--border)" }}
    >
      <span className="text-base font-semibold" style={{ color: "var(--text)" }}>
        {label}
      </span>
      <span className="text-xs" style={{ color: "var(--dim)" }}>
        {hint}
      </span>
    </button>
  );
}

/** Address or place search for the pin (the «Γύρω μου» gazetteer and geocoder). */
function PlaceSearch({ onPick }: { onPick: (place: PlaceSuggestion) => void }) {
  const t = useTranslations("MessageExtras");
  const { tokens } = useSession();
  const token = tokens?.access_token ?? null;
  const [text, setText] = useState("");
  const [places, setPlaces] = useState<PlaceSuggestion[]>([]);

  useEffect(() => {
    const query = text.trim();
    if (!token || query.length < 3) {
      queueMicrotask(() => setPlaces([]));
      return;
    }
    const controller = new AbortController();
    const timer = window.setTimeout(() => {
      void searchNeighbourhoods(token, query, controller.signal)
        .then((result) => setPlaces(result.places.slice(0, 6)))
        .catch(() => undefined);
    }, 300);
    return () => {
      window.clearTimeout(timer);
      controller.abort();
    };
  }, [text, token]);

  return (
    <div className="flex flex-col gap-1">
      <input
        type="search"
        value={text}
        onChange={(event) => setText(event.target.value)}
        placeholder={t("searchPlace")}
        aria-label={t("searchPlace")}
        className="rounded-xl px-3 py-2 text-sm outline-none"
        style={{ background: "var(--card)", color: "var(--text)", border: "1px solid var(--border-strong)" }}
      />
      {places.length ? (
        <ul className="flex flex-col overflow-hidden rounded-xl" style={{ border: "1px solid var(--border)" }}>
          {places.map((place) => (
            <li key={place.ref ?? place.id}>
              <button
                type="button"
                onClick={() => {
                  onPick(place);
                  setText("");
                  setPlaces([]);
                }}
                className="flex min-h-11 w-full flex-col justify-center px-3 py-1 text-start text-sm"
                style={{ background: "var(--panel-raised)", color: "var(--text)" }}
              >
                {place.name}
                {place.context ? (
                  <span className="text-xs" style={{ color: "var(--dim)" }}>
                    {place.context}
                  </span>
                ) : null}
              </button>
            </li>
          ))}
        </ul>
      ) : null}
    </div>
  );
}
