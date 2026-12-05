"use client";

import { useEffect, useRef, type ReactNode } from "react";
import { usePathname } from "next/navigation";

import { CelebrationLayer } from "@/components/motion/CelebrationLayer";
import { MOTION, canAnimate, motionAllowed } from "@/lib/motion/motion-policy";
import { installPressMotion } from "@/lib/motion/press-motion";

/**
 * The app's motion system, mounted once by the root layout: the press
 * feedback on every control and the celebration layer.
 */
export function MotionRoot() {
  useEffect(() => installPressMotion(document), []);
  return <CelebrationLayer />;
}

/**
 * Each new page rises into place. The page is not re-mounted (its state and
 * its layouts' state stay) and it is moved with `top` on a relatively placed
 * box, never with a transform: a transform would make the page's own fixed
 * bars (save bars, sheets) move with it.
 */
export function PageMotion({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  const boxRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const box = boxRef.current;
    if (!canAnimate(box) || !motionAllowed()) return;
    const animation = box.animate(
      [
        { opacity: 0, top: `${MOTION.distancePx}px` },
        { opacity: 1, top: "0px" },
      ],
      { duration: MOTION.durationMs, easing: MOTION.ease },
    );
    return () => animation.cancel();
  }, [pathname]);

  return (
    <div ref={boxRef} data-page-motion="" className="relative flex min-h-0 flex-1 flex-col">
      {children}
    </div>
  );
}
