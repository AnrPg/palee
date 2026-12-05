import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { createBackgroundShares, type BackgroundGeolocationPlugin, type BackgroundLocation, type BackgroundLocationError } from "./background-location";
import { responseOf } from "./native-http";

type Callback = (location?: BackgroundLocation, error?: BackgroundLocationError) => void;

function fakePlugin() {
  const callbacks: Callback[] = [];
  const plugin: BackgroundGeolocationPlugin & { removed: string[]; options: unknown[] } = {
    removed: [],
    options: [],
    addWatcher: vi.fn(async (options, callback) => {
      plugin.options.push(options);
      callbacks.push(callback);
      return `w${callbacks.length}`;
    }),
    removeWatcher: vi.fn(async ({ id }) => {
      plugin.removed.push(id);
    }),
  };
  return { plugin, callbacks };
}

const words = { title: "Live location", body: "Sharing" };
const flush = () => new Promise((resolve) => setTimeout(resolve, 0));

describe("background live location", () => {
  let now = 1_000_000;
  beforeEach(() => {
    now = 1_000_000;
  });
  afterEach(() => vi.useRealTimers());

  it("watches with the notification words and the 25 m filter, and sends throttled fixes", async () => {
    const { plugin, callbacks } = fakePlugin();
    const shares = createBackgroundShares(async () => plugin, () => now);
    const send = vi.fn(async () => undefined);
    shares.start({ messageId: "m1", until: now + 60_000, send, words });
    await flush();
    expect(plugin.options[0]).toMatchObject({ backgroundTitle: "Live location", backgroundMessage: "Sharing", distanceFilter: 25, requestPermissions: true });
    callbacks[0]({ latitude: 37.9838, longitude: 23.7275, accuracy: 8.4 });
    now += 2_000;
    callbacks[0]({ latitude: 37.98381, longitude: 23.72751, accuracy: 8 });
    now += 15_000;
    callbacks[0]({ latitude: 37.98382, longitude: 23.72752, accuracy: 8 });
    expect(send).toHaveBeenCalledTimes(2);
    expect(send).toHaveBeenNthCalledWith(1, { lat: 37.9838, lng: 23.7275, accuracy_m: 8 });
    expect(shares.active()).toBe("m1");
  });

  it("stops at its end, and when the server says it ended", async () => {
    const { plugin, callbacks } = fakePlugin();
    const shares = createBackgroundShares(async () => plugin, () => now);
    const ended = Object.assign(new Error("ended"), { payload: { code: "live_location_ended" } });
    shares.start({ messageId: "m1", until: now + 60_000, send: async () => Promise.reject(ended), words });
    await flush();
    callbacks[0]({ latitude: 1, longitude: 2 });
    await flush();
    await flush();
    expect(shares.active()).toBeNull();
    expect(plugin.removed).toEqual(["w1"]);

    shares.start({ messageId: "m2", until: now + 60_000, send: async () => undefined, words });
    await flush();
    now += 61_000;
    callbacks[1]({ latitude: 1, longitude: 2 });
    await flush();
    await flush();
    expect(shares.active()).toBeNull();
    expect(plugin.removed).toEqual(["w1", "w2"]);
  });

  it("keeps one live location: the same one is kept, a newer one replaces it, an ended one never starts", async () => {
    const { plugin } = fakePlugin();
    const shares = createBackgroundShares(async () => plugin, () => now);
    shares.start({ messageId: "m1", until: now + 60_000, send: async () => undefined, words });
    shares.start({ messageId: "m1", until: now + 60_000, send: async () => undefined, words });
    await flush();
    expect(plugin.addWatcher).toHaveBeenCalledTimes(1);
    shares.start({ messageId: "m2", until: now + 60_000, send: async () => undefined, words });
    await flush();
    await flush();
    expect(plugin.removed).toEqual(["w1"]);
    expect(shares.active()).toBe("m2");
    shares.stop("m1");
    expect(shares.active()).toBe("m2");
    shares.stop("m2");
    shares.start({ messageId: "m3", until: now - 1, send: async () => undefined, words });
    expect(shares.active()).toBeNull();
  });

  it("stops when location is turned off for Palee", async () => {
    const { plugin, callbacks } = fakePlugin();
    const shares = createBackgroundShares(async () => plugin, () => now);
    shares.start({ messageId: "m1", until: now + 60_000, send: async () => undefined, words });
    await flush();
    callbacks[0](undefined, { code: "NOT_AUTHORIZED" });
    expect(shares.active()).toBeNull();
  });
});

describe("native HTTP answers", () => {
  it("read like fetch responses", async () => {
    const ok = responseOf({ status: 200, data: '{"message":{"id":"m1"}}', headers: { "content-type": "application/json" } });
    expect(await ok.json()).toEqual({ message: { id: "m1" } });
    const object = responseOf({ status: 409, data: { code: "live_location_ended" }, headers: {} });
    expect(object.ok).toBe(false);
    expect(await object.json()).toEqual({ code: "live_location_ended" });
    expect(responseOf({ status: 204, data: "", headers: {} }).status).toBe(204);
  });
});
