"use client";

// ADR-1090: a live location shared in a message keeps moving inside the store
// apps even with the app in the background or on another screen, through
// @capacitor-community/background-geolocation (an Android foreground service
// with a persistent notification; iOS background location mode, blue status
// bar). One live location at a time: sharing a newer one stops the older.
// It stops by itself at its end, when the server answers that it ended
// («Σταμάτα» elsewhere), or when this phone stops it. In a browser nothing
// here runs: the conversation's own watchPosition moves it while it is open.
import { fixOf, shouldSendFix, type Fix } from "@/lib/message-attachments";

import { hasCapability } from "./index";

export type BackgroundLocation = { latitude: number; longitude: number; accuracy?: number | null; time?: number | null };
export type BackgroundLocationError = { code?: string; message?: string };

export type BackgroundGeolocationPlugin = {
  addWatcher(
    options: {
      backgroundMessage?: string;
      backgroundTitle?: string;
      requestPermissions?: boolean;
      stale?: boolean;
      distanceFilter?: number;
    },
    callback: (location?: BackgroundLocation, error?: BackgroundLocationError) => void,
  ): Promise<string>;
  removeWatcher(options: { id: string }): Promise<void>;
};

/** The words of Android's persistent notification while it runs. */
export type LiveShareWords = { title: string; body: string };

export type LiveShare = {
  messageId: string;
  /** When it ends, in ms since the epoch. */
  until: number;
  send: (fix: Fix) => Promise<unknown>;
  words: LiveShareWords;
};

/** A new position is reported after this many metres (the plugin's filter). */
export const BACKGROUND_DISTANCE_FILTER_M = 25;

type Session = {
  messageId: string;
  until: number;
  send: (fix: Fix) => Promise<unknown>;
  last: { fix: Fix; at: number } | null;
  stopped: boolean;
  timer: ReturnType<typeof setTimeout> | null;
  watcher: Promise<string | null>;
};

function endedCode(error: unknown) {
  return (error as { payload?: { code?: string } })?.payload?.code === "live_location_ended";
}

/** The sharing state, around a plugin loader (tests pass a fake one). */
export function createBackgroundShares(loadPlugin: () => Promise<BackgroundGeolocationPlugin>, clock: () => number = Date.now) {
  let current: Session | null = null;

  function stop(messageId?: string) {
    const session = current;
    if (!session || (messageId && session.messageId !== messageId)) return;
    current = null;
    session.stopped = true;
    if (session.timer) clearTimeout(session.timer);
    void session.watcher
      .then((id) => (id ? loadPlugin().then((plugin) => plugin.removeWatcher({ id })) : undefined))
      .catch(() => undefined);
  }

  function receive(session: Session, location?: BackgroundLocation, error?: BackgroundLocationError) {
    if (session.stopped) return;
    // Location turned off for Palee: nothing more can be sent from here.
    if (error) {
      if (error.code === "NOT_AUTHORIZED") stop(session.messageId);
      return;
    }
    if (!location) return;
    const now = clock();
    if (now >= session.until) return stop(session.messageId);
    const fix = fixOf({ coords: location });
    if (!shouldSendFix(session.last, fix, now)) return;
    session.last = { fix, at: now };
    void session.send(fix).catch((failure: unknown) => {
      if (endedCode(failure)) stop(session.messageId);
    });
  }

  function start(share: LiveShare) {
    if (current && current.messageId === share.messageId && !current.stopped) {
      // The same live location seen again (back on its conversation): keep it, with the newest sender.
      current.send = share.send;
      return;
    }
    stop();
    const now = clock();
    if (share.until <= now) return;
    const session: Session = {
      messageId: share.messageId,
      until: share.until,
      send: share.send,
      last: null,
      stopped: false,
      timer: null,
      watcher: Promise.resolve(null),
    };
    session.watcher = loadPlugin()
      .then((plugin) =>
        plugin.addWatcher(
          {
            backgroundTitle: share.words.title,
            backgroundMessage: share.words.body,
            requestPermissions: true,
            stale: false,
            distanceFilter: BACKGROUND_DISTANCE_FILTER_M,
          },
          (location, error) => receive(session, location, error),
        ),
      )
      .catch(() => null);
    session.timer = setTimeout(() => stop(share.messageId), share.until - now);
    current = session;
  }

  return {
    start,
    stop,
    /** The message whose live location this phone is moving, if any. */
    active: () => (current && !current.stopped ? current.messageId : null),
  };
}

let pluginPromise: Promise<BackgroundGeolocationPlugin> | null = null;

function backgroundGeolocationPlugin(): Promise<BackgroundGeolocationPlugin> {
  pluginPromise ??= import("@capacitor/core").then(({ registerPlugin }) => {
    const native = registerPlugin<BackgroundGeolocationPlugin>("BackgroundGeolocation");
    return {
      addWatcher: (options, callback) => native.addWatcher(options, callback),
      removeWatcher: (options) => native.removeWatcher(options),
    };
  });
  return pluginPromise;
}

/** Whether this app install can move a live location in the background. */
export function backgroundLocationSupported() {
  return hasCapability("backgroundLocation");
}

export const backgroundShares = createBackgroundShares(backgroundGeolocationPlugin);
