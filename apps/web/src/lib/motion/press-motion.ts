import { MOTION, canAnimate, motionAllowed } from "@/lib/motion/motion-policy";

/**
 * Press feedback for every button in the app, from one listener: the control
 * shrinks while pressed, springs back on release, and a soft wave spreads
 * from the finger. Done with the Web Animations API on the individual `scale`
 * property, so a control's own transform, translate, transition classes and
 * layout are never touched; the wave is drawn on its own layer over the
 * control, so no child is added to markup React owns.
 *
 * A control opts out with data-no-press (drag handles, sliders, swipe cards).
 */
const PRESSABLE = 'button, [role="button"], [role="tab"], [role="menuitem"], a[data-pressable]';

function pressTarget(event: PointerEvent): HTMLElement | null {
  if (event.button !== 0 || !(event.target instanceof Element)) return null;
  const control = event.target.closest<HTMLElement>(PRESSABLE);
  if (!control || control.closest("[data-no-press]")) return null;
  if (control.matches(":disabled, [aria-disabled='true']")) return null;
  return control;
}

function wave(doc: Document, control: HTMLElement, event: PointerEvent) {
  const rect = control.getBoundingClientRect();
  if (rect.width === 0 || rect.height === 0 || rect.width * rect.height > 160_000) return;
  const layer = doc.createElement("div");
  layer.setAttribute("aria-hidden", "true");
  layer.dataset.pressWave = "";
  const radius = getComputedStyle(control).borderRadius;
  Object.assign(layer.style, {
    position: "fixed",
    left: `${rect.left}px`,
    top: `${rect.top}px`,
    width: `${rect.width}px`,
    height: `${rect.height}px`,
    borderRadius: radius,
    overflow: "hidden",
    pointerEvents: "none",
    zIndex: "var(--z-toast)",
  } satisfies Partial<CSSStyleDeclaration>);
  const size = Math.max(rect.width, rect.height) * 2.2;
  const dot = doc.createElement("span");
  Object.assign(dot.style, {
    position: "absolute",
    left: `${event.clientX - rect.left - size / 2}px`,
    top: `${event.clientY - rect.top - size / 2}px`,
    width: `${size}px`,
    height: `${size}px`,
    borderRadius: "50%",
    background: "currentColor",
    color: getComputedStyle(control).color,
  } satisfies Partial<CSSStyleDeclaration>);
  layer.append(dot);
  doc.body.append(layer);
  const animation = dot.animate(
    [
      { transform: "scale(0)", opacity: 0.22 },
      { transform: "scale(1)", opacity: 0 },
    ],
    { duration: MOTION.durationMs * 1.4, easing: "ease-out", fill: "forwards" },
  );
  const remove = () => layer.remove();
  animation.onfinish = remove;
  animation.oncancel = remove;
}

/** Installs the listener; returns the function that removes it. */
export function installPressMotion(doc: Document = document): () => void {
  const onDown = (event: PointerEvent) => {
    if (!motionAllowed(doc.defaultView ?? undefined)) return;
    const control = pressTarget(event);
    if (!control || !canAnimate(control)) return;
    // Small controls shrink fully; a big card only a little, so it never jumps.
    const rect = control.getBoundingClientRect();
    const reach = Math.min(1, 56 / Math.max(1, Math.min(rect.width, rect.height)));
    const pressed = String(1 - (1 - MOTION.pressScale) * reach);
    const press = control.animate([{ scale: "1" }, { scale: pressed }], {
      duration: 110,
      easing: "ease-out",
      fill: "forwards",
    });
    wave(doc, control, event);
    const release = () => {
      doc.removeEventListener("pointerup", release, true);
      doc.removeEventListener("pointercancel", release, true);
      const back = control.animate([{ scale: pressed }, { scale: "1" }], {
        duration: MOTION.durationMs,
        easing: MOTION.ease,
      });
      press.cancel();
      back.onfinish = () => back.cancel();
    };
    doc.addEventListener("pointerup", release, true);
    doc.addEventListener("pointercancel", release, true);
  };
  doc.addEventListener("pointerdown", onDown, true);
  return () => doc.removeEventListener("pointerdown", onDown, true);
}
