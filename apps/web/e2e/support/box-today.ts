import { expect, type Page } from "./test";

/**
 * «WOD σήμερα» starts closed on Box (ANR 2026-12-02): one button reveals it.
 * Waits for the button to be visible and enabled before tapping it.
 */
export async function openTodayWorkout(page: Page) {
  const reveal = page.getByTestId("box-today-reveal");
  await expect(reveal).toBeVisible();
  await expect(reveal).toBeEnabled();
  if ((await reveal.getAttribute("aria-expanded")) !== "true") await reveal.click();
  await expect(reveal).toHaveAttribute("aria-expanded", "true");
}
