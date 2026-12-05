"use client";

import { useEffect, useRef } from "react";

import { MOTION, motionAllowed } from "@/lib/motion/motion-policy";

/**
 * A whole number that counts up from 0 when it first shows (Palee motion,
 * ANR 2026-12-05). The final value is always in the markup, so screen
 * readers, tests and «Μείωση κίνησης» get it at once; only the painted digits
 * run, for about a second.
 */
export function CountUp({ value, format = String }: { value: number; format?: (value: number) => string }) {
  const ref = useRef<HTMLSpanElement | null>(null);
  const formatRef = useRef(format);
  useEffect(() => {
    formatRef.current = format;
  });

  useEffect(() => {
    const node = ref.current;
    if (!node || !motionAllowed() || !Number.isFinite(value) || value <= 0) return;
    const total = MOTION.durationMs * 2.2;
    const start = performance.now();
    let frame = 0;
    const tick = (now: number) => {
      const progress = Math.min(1, (now - start) / total);
      const eased = 1 - Math.pow(1 - progress, 3);
      node.textContent = formatRef.current(Math.round(value * eased));
      if (progress < 1) frame = requestAnimationFrame(tick);
    };
    frame = requestAnimationFrame(tick);
    return () => {
      cancelAnimationFrame(frame);
      node.textContent = formatRef.current(value);
    };
  }, [value]);

  return (
    <span ref={ref} className="tabular-nums">
      {format(value)}
    </span>
  );
}
