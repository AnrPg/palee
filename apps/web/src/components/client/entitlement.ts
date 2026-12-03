import { ApiError } from "@/api/client";
import type { EffectiveEntitlement } from "@/api/my-finance";

/** Package capabilities that unlock client Phase C screens (ADR-098). */
export type ClientCapability =
  | "watch_on_demand"
  | "view_advanced_analytics"
  | "request_form_reviews"
  | "receive_nutrition_plan"
  | "book_pt_sessions"
  | "book_assessments";

export type ClientFeature = "videos" | "progress" | "coaching" | "appointments";

/** A feature is available when the package holds any of these capabilities. */
export const FEATURE_CAPABILITIES: Record<ClientFeature, ClientCapability[]> = {
  videos: ["watch_on_demand"],
  progress: ["view_advanced_analytics"],
  coaching: ["request_form_reviews", "receive_nutrition_plan"],
  appointments: ["book_pt_sessions", "book_assessments"],
};

export function entitlementCapabilities(
  entitlement: EffectiveEntitlement | null | undefined,
): Set<string> {
  return new Set(entitlement?.plan?.capabilities ?? []);
}

export function hasCapability(
  entitlement: EffectiveEntitlement | null | undefined,
  capability: ClientCapability,
): boolean {
  return entitlementCapabilities(entitlement).has(capability);
}

/**
 * ADR-980: features met in person with the box's coaches. An «Online
 * αθλητής» only trains remotely, so they never see them, whatever the
 * package holds (the server refuses them too).
 */
export const IN_PERSON_FEATURES: ReadonlySet<ClientFeature> = new Set<ClientFeature>(["appointments"]);

/** Who looks: `inPerson` is false for an «Online αθλητής» only (`onlineOnly`). */
export type FeatureViewer = { inPerson?: boolean };

export function hasFeature(
  entitlement: EffectiveEntitlement | null | undefined,
  feature: ClientFeature,
  { inPerson = true }: FeatureViewer = {},
): boolean {
  if (!inPerson && IN_PERSON_FEATURES.has(feature)) return false;
  const capabilities = entitlementCapabilities(entitlement);
  return FEATURE_CAPABILITIES[feature].some((capability) => capabilities.has(capability));
}

/** Features to show in navigation, in display order. */
export function entitledFeatures(
  entitlement: EffectiveEntitlement | null | undefined,
  viewer: FeatureViewer = {},
): ClientFeature[] {
  return (Object.keys(FEATURE_CAPABILITIES) as ClientFeature[]).filter((feature) =>
    hasFeature(entitlement, feature, viewer),
  );
}

/**
 * ADR-551: the server's answer on whether the gym's workouts are readable.
 * Unknown (loading, no answer, no finance) counts as open: the server
 * enforces it anyway, so the app never hides workouts on a guess.
 */
export function workoutsClosed(entitlement: EffectiveEntitlement | null | undefined): boolean {
  return entitlement?.workouts_open === false;
}

/** ADR-551: the 403 codes a workout read answers once access has closed. */
export function isWorkoutsClosedError(error: unknown): boolean {
  return (
    error instanceof ApiError &&
    error.status === 403 &&
    ["finance_entitlement_blocked", "finance_entitlement_inactive"].includes(String(error.payload?.code ?? ""))
  );
}

/**
 * ADR-990: the 403 codes that mean "your package lacks this". Any other 403
 * (a role the route refuses, a closed WOD, …) has its own message: showing
 * «not in your package» for it sent people to ask their box for a service
 * their package already held.
 */
export const NOT_IN_PACKAGE_CODES: ReadonlySet<string> = new Set([
  "finance_capability_not_included",
  "finance_channel_not_included",
  "finance_allowance_not_included",
  "finance_entitlement_plan_missing",
]);

/** A 403 whose code says the package lacks the service ("not in your package"). */
export function isNotEntitledError(error: unknown): boolean {
  return (
    error instanceof ApiError &&
    error.status === 403 &&
    NOT_IN_PACKAGE_CODES.has(String(error.payload?.code ?? ""))
  );
}

const CLIENT_CAPABILITIES: ReadonlySet<string> = new Set(Object.values(FEATURE_CAPABILITIES).flat());

/** The package capability a "not in your package" 403 names, when it is a client one. */
export function missingCapability(error: unknown): ClientCapability | null {
  if (!isNotEntitledError(error)) return null;
  const params = (error as ApiError).payload?.params as { capability?: unknown } | undefined;
  const capability = params?.capability;
  return typeof capability === "string" && CLIENT_CAPABILITIES.has(capability)
    ? (capability as ClientCapability)
    : null;
}

/** The client feature a capability unlocks. */
export function featureOfCapability(capability: ClientCapability): ClientFeature {
  return (Object.keys(FEATURE_CAPABILITIES) as ClientFeature[]).find((feature) =>
    FEATURE_CAPABILITIES[feature].includes(capability),
  )!;
}

function numericTerm(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) && value > 0 ? value : null;
}

/** The coach's promised reply time (`online_coaching.response_sla_hours`). */
export function responseSlaHours(entitlement: EffectiveEntitlement | null | undefined): number | null {
  return numericTerm(entitlement?.plan?.terms?.response_sla_hours);
}

/** The package's cancellation cutoff, when the package sets one. */
export function cancellationCutoffHours(
  entitlement: EffectiveEntitlement | null | undefined,
): number | null {
  return numericTerm(entitlement?.plan?.terms?.cancellation_cutoff_hours);
}

export type AllowanceRemaining = { remaining: number | "unlimited"; limit: number | "unlimited" };

export function allowanceRemaining(
  entitlement: EffectiveEntitlement | null | undefined,
  key: "form_reviews" | "pt_sessions" | "assessments",
): AllowanceRemaining | null {
  const usage = entitlement?.allowances?.[key];
  if (!usage) return null;
  return { remaining: usage.remaining, limit: usage.limit };
}
