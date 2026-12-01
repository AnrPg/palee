import type { CSSProperties, ReactNode } from "react";

/**
 * A stat figure («1.420,00 €», «87%», «12») that always stays inside its card.
 *
 * The figure is drawn at `max` while it fits; a longer one shrinks to the
 * width of the box it sits in (a CSS container query on its character count),
 * never below `min`, and as a last resort breaks onto a second line instead of
 * spilling out of the card. Browsers without container queries keep `max`
 * and still break the line (see `.fit-figure` in globals.css).
 *
 * Put it in a block that takes the card's width (a grid cell, a full-width
 * column); its own size never pushes the card wider.
 */
export function FitFigure({
  children,
  fitText,
  max = "1.5rem",
  min = "0.875rem",
  className,
  style,
  testId,
}: {
  children: ReactNode;
  /** The text whose length decides the size, when `children` is not plain text. */
  fitText?: string;
  max?: string;
  min?: string;
  className?: string;
  style?: CSSProperties;
  testId?: string;
}) {
  const text = fitText ?? (typeof children === "string" || typeof children === "number" ? String(children) : "");
  const chars = Math.max(Array.from(text).length, 1);
  const vars = { "--fit-chars": chars, "--fit-max": max, "--fit-min": min } as CSSProperties;
  return (
    <span className="fit-figure-box">
      <span className={`fit-figure${className ? ` ${className}` : ""}`} style={{ ...vars, ...style }} data-testid={testId}>
        {children}
      </span>
    </span>
  );
}
