"use client";

import { useEffect, useRef } from "react";

import { celebrate, type Celebration } from "@/lib/motion/celebrations";
import { isNewMilestone } from "@/lib/motion/milestone-memory";

/**
 * Celebrates a milestone the first time this device shows it: a streak that
 * grew, a weekly goal reached, a new badge. `key` names the milestone and its
 * owner (null while unknown); `value` is what the screen shows now.
 */
export function useMilestoneCelebration(
  key: string | null,
  value: number | string | null | undefined,
  make: () => Celebration,
): void {
  const makeRef = useRef(make);
  useEffect(() => {
    makeRef.current = make;
  });
  useEffect(() => {
    if (!key || value === null || value === undefined) return;
    if (isNewMilestone(key, value)) celebrate(makeRef.current());
  }, [key, value]);
}
