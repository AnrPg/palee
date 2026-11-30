"use client";

import { useSession } from "@/components/session-provider";
import { selectedMembership, surfaceRoleForMembership } from "@/lib/membership-role";
import { useOrganizationMemberships, useOrganizationSlug } from "@/lib/organization-slug";
import { hasStaffRole } from "@/lib/role-navigation";
import { useView } from "@/lib/view-mode";

/**
 * ADR-860: the signed-in person's token while they use the staff console of
 * their selected box (the same test TopNav uses for its staff links); null
 * for members, athletes, the social app and signed-out visitors.
 */
export function useStaffConsoleToken(): string | null {
  const { status, tokens, currentUser } = useSession();
  const view = useView();
  const slug = useOrganizationSlug();
  const membershipsQuery = useOrganizationMemberships();
  const memberships = Array.isArray(membershipsQuery.data) ? membershipsQuery.data : [];
  const membership = selectedMembership(memberships, slug);
  const token = status === "authenticated" && currentUser ? tokens?.access_token ?? null : null;
  if (!token || !membership) return null;
  if (surfaceRoleForMembership(membership, view) !== "admin" || !hasStaffRole(membership)) return null;
  return token;
}
