import { describe, expect, it, vi } from "vitest";

import { ApiError } from "@/api/client";
import {
  allowanceAmount,
  formatScore,
  localizeAdminAssignmentError,
  isPackageChoiceRefused,
  localizeError,
  roleLabel,
  semanticLabel,
} from "@/i18n/presentation";

const translate = vi.fn((key: string, params?: Record<string, unknown>) =>
  params ? `${key}:${JSON.stringify(params)}` : key,
);

describe("roleLabel", () => {
  it("names every business role, including the ones semanticLabel only humanises", () => {
    expect(roleLabel("janitor", translate)).toBe("roleJanitor");
    expect(roleLabel("front_desk", translate)).toBe("roleFrontDesk");
    expect(roleLabel("member", translate)).toBe("roleMember");
    expect(roleLabel("in_progress", translate)).toBe("semanticInProgress");
  });
});

describe("semanticLabel", () => {
  it("translates canonical values without changing the stored value", () => {
    expect(semanticLabel("in_progress", translate)).toBe("semanticInProgress");
    expect(semanticLabel("strength", translate)).toBe("semanticStrength");
  });

  it("uses an isolated humanized fallback for extension values", () => {
    expect(semanticLabel("future_state", translate)).toBe("future state");
  });
});

describe("localizeError", () => {
  it("says in plain words what was not accepted instead of promising highlighted values", () => {
    const error = new ApiError(422, "scheduled_at: must be in the future", {
      code: "validation_failed",
      errors: { scheduled_at: ["must be in the future"], capacity: ["must be greater than 0"] },
    });
    expect(localizeError(error, translate)).toBe(
      `apiErrorValidationFailedDetail:${JSON.stringify({ details: 'formErrMustBeFuture formErrGreaterThan:{"number":"0"}' })}`,
    );
  });

  it("prefers a stable backend error code and interpolation params", () => {
    const error = new ApiError(409, "English compatibility copy", {
      code: "class_type_replacement_required",
      params: { future_class_count: 3 },
    });

    expect(localizeError(error, translate)).toBe(
      'apiErrorClassTypeReplacementRequired:{"future_class_count":3}',
    );
  });

  it("names the WOD that cannot be assigned and what it lacks, never the generic validation copy", () => {
    const error = new ApiError(422, "The workout cannot be assigned until it is complete (no_content)", {
      code: "workout_not_assignable",
      params: { workout_id: "w1", title: "Legs", problem: "no_content" },
    });

    expect(localizeError(error, translate)).toBe('apiErrorWorkoutNotAssignable_no_content:{"title":"Legs"}');
  });

  // ADR-098: an add-on without a membership names who, which package and what to do.
  it("names the member and the add-on when it has no membership to go on", () => {
    const named = new ApiError(422, "add-on", {
      code: "add_on_base_required",
      params: { field: "membership_package_id", member_name: "Maria", package_name: "Sauna" },
    });
    expect(localizeError(named, translate)).toBe(
      'apiErrorAddOnBaseRequiredNamed:{"member":"Maria","package":"Sauna"}',
    );
    expect(isPackageChoiceRefused(named)).toBe(true);

    const bare = new ApiError(422, "add-on", { code: "add_on_base_required" });
    expect(localizeError(bare, translate)).toBe("apiErrorAddOnBaseRequired");
  });

  it("lists the memberships an add-on goes with and the one the member holds", () => {
    const error = new ApiError(422, "add-on", {
      code: "add_on_base_incompatible",
      params: {
        member_name: "Maria",
        package_name: "Sauna",
        held_packages: ["Open gym"],
        compatible_packages: ["Unlimited", "12 visits"],
      },
    });
    expect(localizeError(error, translate)).toBe(
      'apiErrorAddOnBaseIncompatibleNamed:{"member":"Maria","package":"Sauna","compatible":"Unlimited, 12 visits","held":"Open gym"}',
    );
    expect(localizeError(new ApiError(422, "x", { code: "add_on_base_incompatible" }), translate)).toBe(
      "apiErrorAddOnBaseIncompatible",
    );
    expect(isPackageChoiceRefused(new ApiError(422, "x", { code: "validation_failed" }))).toBe(false);
  });

  it("gives an API code without a hand-written key its own message, not the status-wide one", () => {
    const error = new ApiError(409, "Not enough stock", { code: "insufficient_stock" });
    expect(localizeError(error, translate)).toBe("apiErrorCode_insufficient_stock");
  });

  it("falls back to a localized status category instead of backend prose", () => {
    const error = new ApiError(404, "Not found", {});
    expect(localizeError(error, translate)).toBe("apiErrorNotFound");
  });

  it("uses localized generic copy for non-API failures", () => {
    expect(localizeError(new Error("NetworkError in English"), translate)).toBe(
      "apiErrorRequestFailed",
    );
  });

  it.each([
    ["avatar_storage_unavailable", "apiErrorAvatarStorageUnavailable"],
    ["avatar_upload_missing", "apiErrorAvatarUploadMissing"],
    ["avatar_upload_unverified", "apiErrorAvatarUploadUnverified"],
    ["unsupported_avatar_type", "apiErrorUnsupportedAvatarType"],
    ["avatar_upload_metadata_missing", "apiErrorAvatarUploadMetadataMissing"],
    ["avatar_too_large", "apiErrorAvatarTooLarge"],
    ["avatar_key_forbidden", "apiErrorAvatarKeyForbidden"],
    ["finance_profile_missing", "apiErrorSelfFinanceProfileMissing"],
    ["finance_entitlement_inactive", "apiErrorSelfFinanceEntitlementInactive"],
    ["finance_entitlement_blocked", "apiErrorSelfFinanceEntitlementBlocked"],
    ["finance_entitlement_plan_missing", "apiErrorSelfFinanceEntitlementPlanMissing"],
    ["finance_channel_not_included", "apiErrorSelfFinanceChannelNotIncluded"],
    ["finance_capability_not_included", "apiErrorSelfFinanceCapabilityNotIncluded"],
    ["finance_allowance_not_included", "apiErrorSelfFinanceAllowanceNotIncluded"],
    ["finance_allowance_exhausted", "apiErrorSelfFinanceAllowanceExhausted"],
    ["invalid_athletes", "apiErrorInvalidAthletes"],
    ["programming_not_in_package", "apiErrorProgrammingNotInPackage"],
    ["member_wod_not_covered", "apiErrorMemberWodNotCovered"],
    ["class_variant_requires_single_member", "apiErrorClassVariantRequiresSingleMember"],
    ["slot_not_booked_by_member", "apiErrorSlotNotBookedByMember"],
    ["slot_not_found", "apiErrorSlotNotFound"],
    ["workout_not_published", "apiErrorWorkoutNotPublished"],
    ["cannot_delete_self", "apiErrorCannotDeleteSelf"],
    ["last_admin", "apiErrorLastAdmin"],
    ["user_has_restricted_history", "apiErrorUserHasRestrictedHistory"],
    ["invalid_invitation", "apiErrorInvalidInvitation"],
    ["invitation_email_mismatch", "apiErrorInvitationEmailMismatch"],
  ])("gives an actionable assignment message for %s", (code, key) => {
    const error = new ApiError(403, "Compatibility copy", { code });
    expect(localizeError(error, translate)).toBe(key);
  });

  it("uses athlete-specific mitigation in the admin assignment flow", () => {
    const error = new ApiError(403, "Compatibility copy", {
      code: "finance_profile_missing",
    });

    expect(localizeAdminAssignmentError(error, translate)).toBe(
      "apiErrorFinanceProfileMissing",
    );
  });

  it("humanizes entitlement detail parameters for plain users", () => {
    const error = new ApiError(409, "Compatibility copy", {
      code: "finance_allowance_exhausted",
      params: { allowance: "class_visits", limit: 8, committed: 8 },
    });

    expect(localizeError(error, translate)).toBe(
      'apiErrorSelfFinanceAllowanceExhausted:{"allowance":"class visits","limit":8,"committed":8}',
    );
  });
});

describe("formatScore", () => {
  it("turns canonical rounds-and-reps snapshots into localized presentation", () => {
    expect(formatScore("2 rounds + 3 reps", "rounds+reps", undefined, translate)).toBe(
      'scoreRoundsAndReps:{"rounds":2,"reps":3}',
    );
  });

  it("localizes a canonical unit without altering the numeric score", () => {
    expect(formatScore(42, "reps", "reps", translate)).toBe("42 semanticReps");
  });
});

describe("allowanceAmount", () => {
  it("says unlimited in words, never the API's raw token", () => {
    expect(allowanceAmount("unlimited", translate)).toBe("clUnlimited");
    expect(allowanceAmount(7, translate)).toBe("7");
    expect(allowanceAmount(0, translate)).toBe("0");
    expect(allowanceAmount(null, translate)).toBe("—");
  });
});
