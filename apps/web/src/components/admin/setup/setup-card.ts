import type { AdminOnboardingChecklist } from "@/api/onboarding";

/**
 * The steps whose real data says a box already has its starting setup:
 * a gym has class types and packages, a coach has sessions and packages.
 * They are the same things a setup recipe creates.
 */
const CORE_STEPS: Record<string, readonly string[]> = {
  gym: ["classes", "packages"],
  coach: ["sessions", "packages"],
};

/**
 * True when «Τι είδους box έχεις;» has nothing left to offer: the first-run
 * checklist is finished, or the box already set up its core by hand (no
 * recipe applied). A missing checklist (still loading, older API) is not proof
 * of either, so it returns false and the recipe history decides alone.
 */
export function boxAlreadySetUp(checklist: AdminOnboardingChecklist | null | undefined): boolean {
  if (!checklist || !Array.isArray(checklist.steps)) return false;
  if (checklist.finished) return true;
  const core = CORE_STEPS[checklist.audience] ?? CORE_STEPS.gym;
  return core.every((id) => checklist.steps.some((step) => step.id === id && step.done));
}

/** How long «Το box σου δεν φαίνεται στο Γύρω μου» stays on each visit to Αρχική. */
export const BOX_ON_MAP_VISIBLE_MS = 6000;
