// ADR-871: the relation with a box (Μέλος box, Online αθλητής, or both). The
// person changes it from Εγώ › Τα box και τα clubs μου: at once when their
// active packages cover it, otherwise as a request the box's staff answer.
import { apiRequest } from "@/api/client";
import type { components } from "@/api/generated/schema";

export type MyBoxRelation = components["schemas"]["MyBoxRelation"];
export type StaffBoxRelationRequest = components["schemas"]["StaffBoxRelationRequest"];
export type BoxRelation = MyBoxRelation["relation"];
export type BoxRelationOutcome = components["schemas"]["BoxRelationChangeResponse"]["outcome"];

export const BOX_RELATIONS = ["member", "athlete", "both"] as const satisfies readonly BoxRelation[];

export const MY_BOX_RELATIONS_KEY = ["me", "box-relations"] as const;
export const STAFF_RELATION_REQUESTS_KEY = ["admin", "relation-requests"] as const;

const id = (value: string) => encodeURIComponent(value);

/** A malformed answer reads as «no boxes» ([]), never undefined. */
export async function fetchMyBoxRelations(token: string): Promise<MyBoxRelation[]> {
  const body = await apiRequest<{ boxes?: MyBoxRelation[] | null } | null>("/me/box-relations", { token });
  return body?.boxes ?? [];
}

export function changeBoxRelation(token: string, slug: string, relation: BoxRelation, afterBookings = false) {
  return apiRequest<{ outcome: BoxRelationOutcome; box: MyBoxRelation | null }>(`/me/box-relations/${id(slug)}`, {
    token,
    method: "POST",
    body: { relation, after_bookings: afterBookings },
  });
}

export function cancelBoxRelationRequest(token: string, slug: string) {
  return apiRequest<{ box: MyBoxRelation | null }>(`/me/box-relations/${id(slug)}/cancel`, { token, method: "POST" });
}

/** A malformed answer reads as «nobody waits» ([]), never undefined. */
export async function fetchStaffRelationRequests(token: string): Promise<StaffBoxRelationRequest[]> {
  const body = await apiRequest<{ requests?: StaffBoxRelationRequest[] | null } | null>("/admin/relation-requests", { token });
  return body?.requests ?? [];
}

export function decideRelationRequest(token: string, requestId: string, decision: "accept" | "decline") {
  return apiRequest<{ request: StaffBoxRelationRequest }>(`/admin/relation-requests/${id(requestId)}/${decision}`, {
    token,
    method: "POST",
  });
}

/** Whether the relation brings the person to the box's classes. */
export function booksClasses(relation: BoxRelation | null | undefined) {
  return relation === "member" || relation === "both";
}

/** The relation a set of roles holds; null for staff-only or guests. */
export function relationOfRoles(roles: readonly string[]): BoxRelation | null {
  const member = roles.includes("member");
  const athlete = roles.includes("athlete");
  if (member && athlete) return "both";
  if (athlete) return "athlete";
  if (member) return "member";
  return null;
}

/** Whether the change drops the classes (bookings get cancelled). */
export function dropsClasses(from: BoxRelation | null | undefined, to: BoxRelation) {
  return booksClasses(from) && !booksClasses(to);
}
