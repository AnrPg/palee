import { apiRequest, requiredField } from "@/api/client";
import type { components } from "@/api/generated/schema";

/**
 * «Τι κάνεις» (ADR-183, ADR-950): disciplines are catalogue keys, each with
 * its own Partners level; «Άλλο» are names the list does not have.
 */
export type AccountInterests = components["schemas"]["AccountInterests"];
export type InterestDiscipline = components["schemas"]["InterestDiscipline"];
export type InterestOther = components["schemas"]["InterestOther"];
export type InterestLevel = NonNullable<InterestDiscipline["level"]>;
export type InterestsCatalogue = components["schemas"]["InterestsCatalogue"];

export const INTEREST_LEVELS: InterestLevel[] = ["beginner", "intermediate", "advanced"];

export async function fetchMyInterests(token: string) {
  const data = await apiRequest<components["schemas"]["AccountInterestsResponse"]>("/me/interests", { token });
  return requiredField(data.interests, "interests");
}

export async function saveMyInterests(token: string, interests: AccountInterests) {
  const data = await apiRequest<components["schemas"]["AccountInterestsResponse"]>("/me/interests", {
    method: "PUT",
    token,
    body: interests,
  });
  return data.interests;
}

export async function fetchInterestsCatalogue(token: string) {
  return apiRequest<InterestsCatalogue>("/me/interests/catalogue", { token });
}
