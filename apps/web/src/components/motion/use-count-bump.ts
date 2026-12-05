"use client";

import { useEffect, useRef, useState } from "react";

/**
 * A number that changes each time `count` grows (a new notification, a new
 * message), for a `key` that replays an attention animation. It stays 0 until
 * the first rise, so nothing moves when a screen first shows its count.
 */
export function useCountBump(count: number): number {
  const previous = useRef(count);
  const [bump, setBump] = useState(0);
  useEffect(() => {
    if (count > previous.current) setBump((value) => value + 1);
    previous.current = count;
  }, [count]);
  return bump;
}
