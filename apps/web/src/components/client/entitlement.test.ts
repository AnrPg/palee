import { describe, expect, it } from "vitest";

import { ApiError } from "@/api/client";
import type { EffectiveEntitlement } from "@/api/my-finance";
import {
  allowanceRemaining,
  cancellationCutoffHours,
  entitledFeatures,
  hasCapability,
  hasFeature,
  featureOfCapability,
  isNotEntitledError,
  missingCapability,
  responseSlaHours,
} from "@/components/client/entitlement";

function entitlement(capabilities: string[], terms: Record<string, unknown> = {}): EffectiveEntitlement {
  return {
    status: "active",
    enforcement_mode: "enforce",
    plan: { entitlement_version: 2, channels: [], capabilities, terms },
    allowances: {
      form_reviews: {
        limit: 4,
        period: "calendar_month",
        period_start: "2026-10-01",
        period_end: "2026-10-31",
        committed: 1,
        extensions: 0,
        remaining: 3,
      },
    },
    usage_entries: [],
  };
}

describe("client entitlement gating", () => {
  it("hides every feature without a plan", () => {
    expect(entitledFeatures(null)).toEqual([]);
    expect(entitledFeatures({ ...entitlement([]), plan: null })).toEqual([]);
    expect(hasCapability(undefined, "watch_on_demand")).toBe(false);
  });

  it("maps capabilities to features, any capability unlocking a shared page", () => {
    expect(entitledFeatures(entitlement(["watch_on_demand", "book_assessments"]))).toEqual([
      "videos",
      "appointments",
    ]);
    expect(hasFeature(entitlement(["receive_nutrition_plan"]), "coaching")).toBe(true);
    expect(hasFeature(entitlement(["request_form_reviews"]), "coaching")).toBe(true);
    expect(hasFeature(entitlement(["book_pt_sessions"]), "progress")).toBe(false);
    expect(entitledFeatures(entitlement(["view_advanced_analytics"]))).toEqual(["progress"]);
  });

  it("ADR-980: hides appointments from an online athlete only, whatever the package holds", () => {
    const pt = entitlement(["book_pt_sessions", "watch_on_demand"]);
    expect(hasFeature(pt, "appointments", { inPerson: false })).toBe(false);
    expect(hasFeature(pt, "appointments", { inPerson: true })).toBe(true);
    expect(entitledFeatures(pt, { inPerson: false })).toEqual(["videos"]);
    expect(entitledFeatures(pt)).toEqual(["videos", "appointments"]);
  });

  it("ADR-990: only a package 403 means not entitled; a role 403 does not", () => {
    expect(isNotEntitledError(new ApiError(403, "no", { code: "finance_capability_not_included" }))).toBe(true);
    expect(isNotEntitledError(new ApiError(403, "no", { code: "finance_channel_not_included" }))).toBe(true);
    expect(isNotEntitledError(new ApiError(403, "Forbidden", { code: "forbidden" }))).toBe(false);
    expect(isNotEntitledError(new ApiError(403, "closed", { code: "finance_entitlement_blocked" }))).toBe(false);
    expect(isNotEntitledError(new ApiError(500, "boom", {}))).toBe(false);
    expect(isNotEntitledError(new Error("x"))).toBe(false);
  });

  it("reads response time, cancellation cutoff and remaining allowance from terms", () => {
    const value = entitlement([], { response_sla_hours: 24, cancellation_cutoff_hours: 12 });
    expect(responseSlaHours(value)).toBe(24);
    expect(cancellationCutoffHours(value)).toBe(12);
    expect(responseSlaHours(entitlement([], { response_sla_hours: null }))).toBeNull();
    expect(cancellationCutoffHours(entitlement([], { cancellation_cutoff_hours: 0 }))).toBeNull();
    expect(allowanceRemaining(value, "form_reviews")).toEqual({ remaining: 3, limit: 4 });
    expect(allowanceRemaining(value, "pt_sessions")).toBeNull();
  });
});

describe("ADR-551 workouts access", () => {
  it("hides workouts only on the server's explicit answer", async () => {
    const { workoutsClosed } = await import("./entitlement");
    expect(workoutsClosed(null)).toBe(false);
    expect(workoutsClosed({ status: "active" } as never)).toBe(false);
    expect(workoutsClosed({ status: "inactive", workouts_open: true } as never)).toBe(false);
    expect(workoutsClosed({ status: "blocked", workouts_open: false } as never)).toBe(true);
  });

  it("reads the 403 codes of a closed access, not any 403", async () => {
    const { isWorkoutsClosedError } = await import("./entitlement");
    const { ApiError } = await import("@/api/client");
    expect(isWorkoutsClosedError(new ApiError(403, "x", { code: "finance_entitlement_blocked" }))).toBe(true);
    expect(isWorkoutsClosedError(new ApiError(403, "x", { code: "finance_entitlement_inactive" }))).toBe(true);
    expect(isWorkoutsClosedError(new ApiError(403, "x", { code: "forbidden" }))).toBe(false);
    expect(isWorkoutsClosedError(new Error("x"))).toBe(false);
  });

  it("ADR-990: names the missing client capability and its feature", () => {
    const error = new ApiError(403, "no", {
      code: "finance_capability_not_included",
      params: { capability: "view_advanced_analytics" },
    });
    expect(missingCapability(error)).toBe("view_advanced_analytics");
    expect(featureOfCapability("view_advanced_analytics")).toBe("progress");
    expect(featureOfCapability("receive_nutrition_plan")).toBe("coaching");
    const vague = new ApiError(403, "no", {
      code: "finance_capability_not_included",
      params: { capability: "the required benefit" },
    });
    expect(missingCapability(vague)).toBeNull();
    expect(missingCapability(new ApiError(403, "Forbidden", { code: "forbidden" }))).toBeNull();
  });
});
