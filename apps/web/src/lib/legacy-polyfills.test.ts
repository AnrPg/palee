import { describe, expect, it } from "vitest";

import { installLegacyPolyfills } from "@/lib/legacy-polyfills";

/** A global scope as old iOS Safari has it: none of the newer web built-ins. */
function oldSafariScope() {
  return {
    crypto: { getRandomValues: (bytes: Uint8Array) => crypto.getRandomValues(bytes) },
    AbortSignal: {},
    AbortController,
    window: {},
  } as unknown as typeof globalThis;
}

describe("installLegacyPolyfills", () => {
  const scope = oldSafariScope();
  installLegacyPolyfills(scope);

  it("adds crypto.randomUUID (version 4 ids)", () => {
    const uuid = scope.crypto.randomUUID();
    expect(uuid).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
    expect(scope.crypto.randomUUID()).not.toBe(uuid);
  });

  it("adds AbortSignal.timeout and AbortSignal.any", async () => {
    const Signal = scope.AbortSignal as unknown as {
      timeout: (ms: number) => AbortSignal;
      any: (signals: AbortSignal[]) => AbortSignal;
    };
    const timed = Signal.timeout(1);
    await new Promise((resolve) => setTimeout(resolve, 10));
    expect(timed.aborted).toBe(true);

    const first = new AbortController();
    const second = new AbortController();
    const either = Signal.any([first.signal, second.signal]);
    expect(either.aborted).toBe(false);
    second.abort("why");
    expect(either.aborted).toBe(true);
    expect(either.reason).toBe("why");
  });

  it("adds a ResizeObserver", () => {
    expect(typeof (scope as unknown as { ResizeObserver: unknown }).ResizeObserver).toBe("function");
  });

  it("leaves a browser's own built-ins alone", () => {
    const own = () => "native";
    const modern = { ...oldSafariScope(), crypto: { getRandomValues: () => undefined, randomUUID: own } };
    installLegacyPolyfills(modern as unknown as typeof globalThis);
    expect(modern.crypto.randomUUID).toBe(own);
  });

  it("loads the language built-ins", () => {
    expect([1, 2, 3].at(-1)).toBe(3);
    expect(Object.hasOwn({ a: 1 }, "a")).toBe(true);
    expect(typeof structuredClone).toBe("function");
  });
});
