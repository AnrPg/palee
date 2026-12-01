/**
 * Built-ins the app and its packages call that older iPhone Safari lacks
 * (package.json "browserslist" reaches back to iOS 12, the oldest an iPhone
 * XS Max runs). Compiling for an old browser rewrites syntax, not missing
 * built-ins: those are filled in here, before any app code runs
 * (instrumentation-client). Every one is added only where missing, so an
 * up-to-date browser keeps its own.
 */

// The language built-ins, from core-js (each checks for the native one first).
import "core-js/actual/global-this"; // iOS 12.1
import "core-js/actual/queue-microtask"; // iOS 12.1
import "core-js/actual/object/from-entries"; // iOS 12.1
import "core-js/actual/string/match-all"; // iOS 13
import "core-js/actual/promise/all-settled"; // iOS 13
import "core-js/actual/string/replace-all"; // iOS 13.1
import "core-js/actual/promise/any"; // iOS 14
import "core-js/actual/aggregate-error"; // iOS 14
import "core-js/actual/array/at"; // iOS 15.4
import "core-js/actual/string/at"; // iOS 15.4
import "core-js/actual/array/find-last"; // iOS 15.4
import "core-js/actual/array/find-last-index"; // iOS 15.4
import "core-js/actual/object/has-own"; // iOS 15.4
import "core-js/actual/structured-clone"; // iOS 15.4
import "core-js/actual/array/to-sorted"; // iOS 16
import "core-js/actual/array/to-reversed"; // iOS 16
import "core-js/actual/array/to-spliced"; // iOS 16
import "core-js/actual/array/with"; // iOS 16
import "core-js/actual/promise/with-resolvers"; // iOS 17.4
import "core-js/actual/object/group-by"; // iOS 17.4
import "core-js/actual/map/group-by"; // iOS 17.4

/**
 * The web platform ones core-js does not cover, kept small:
 * - crypto.randomUUID: iOS 15.4 (ids for offline sends and uploads)
 * - AbortSignal.timeout: iOS 16; AbortSignal.any: iOS 17.4
 * - ResizeObserver: iOS 13.1; this one reports on window resizes only,
 *   so a layout that measures itself still gets a first size.
 */
export function installLegacyPolyfills(scope: typeof globalThis = globalThis) {
  const crypto = scope.crypto;
  if (crypto && typeof crypto.getRandomValues === "function") {
    defineMissing(crypto, "randomUUID", () => {
      const bytes = crypto.getRandomValues(new Uint8Array(16));
      bytes[6] = (bytes[6] & 0x0f) | 0x40;
      bytes[8] = (bytes[8] & 0x3f) | 0x80;
      const hex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
      return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
    });
  }

  const Signal = scope.AbortSignal;
  const Controller = scope.AbortController;
  if (Signal && Controller) {
    defineMissing(Signal, "timeout", (ms: number) => {
      const controller = new Controller();
      setTimeout(() => controller.abort(timeoutReason()), ms);
      return controller.signal;
    });
    defineMissing(Signal, "any", (signals: Iterable<AbortSignal>) => {
      const controller = new Controller();
      for (const signal of signals) {
        if (signal.aborted) {
          controller.abort(signal.reason);
          break;
        }
        signal.addEventListener("abort", () => controller.abort(signal.reason), { once: true });
      }
      return controller.signal;
    });
  }

  if (typeof scope.window !== "undefined" && !("ResizeObserver" in scope)) {
    defineMissing(scope, "ResizeObserver", WindowResizeObserver);
  }
}

function timeoutReason() {
  try {
    return new DOMException("signal timed out", "TimeoutError");
  } catch {
    return new Error("signal timed out");
  }
}

function defineMissing(target: object, key: string, value: unknown) {
  if (key in target) return;
  Object.defineProperty(target, key, { value, writable: true, configurable: true, enumerable: false });
}

/** Reports each observed element's size when observed and on every window resize. */
class WindowResizeObserver {
  private readonly targets = new Set<Element>();
  private readonly onResize = () => this.report([...this.targets]);

  constructor(private readonly callback: ResizeObserverCallback) {}

  observe(target: Element) {
    if (this.targets.size === 0) window.addEventListener("resize", this.onResize);
    this.targets.add(target);
    requestAnimationFrame(() => this.report([target]));
  }

  unobserve(target: Element) {
    this.targets.delete(target);
    if (this.targets.size === 0) window.removeEventListener("resize", this.onResize);
  }

  disconnect() {
    this.targets.clear();
    window.removeEventListener("resize", this.onResize);
  }

  private report(targets: Element[]) {
    const entries = targets
      .filter((target) => this.targets.has(target))
      .map((target) => {
        const contentRect = target.getBoundingClientRect();
        const size = [{ inlineSize: contentRect.width, blockSize: contentRect.height }];
        return { target, contentRect, borderBoxSize: size, contentBoxSize: size, devicePixelContentBoxSize: size };
      });
    if (entries.length > 0) this.callback(entries as unknown as ResizeObserverEntry[], this as unknown as ResizeObserver);
  }
}
