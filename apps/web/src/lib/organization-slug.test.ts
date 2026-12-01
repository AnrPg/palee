import { describe, expect, it } from "vitest";

import type { OrganizationMembership } from "@/api/organizations";
import { resolveOrganizationSlug } from "@/lib/organization-slug";

const gym = (slug: string) => ({ organization: { slug } }) as unknown as OrganizationMembership;

describe("resolveOrganizationSlug", () => {
  it("follows the address first", () => {
    expect(resolveOrganizationSlug("from-path", "stored", [gym("other")])).toBe("from-path");
  });

  it("keeps the remembered gym while it is one of the person's", () => {
    expect(resolveOrganizationSlug(null, "second", [gym("first"), gym("second")])).toBe("second");
  });

  it("uses the remembered gym before the list has loaded", () => {
    expect(resolveOrganizationSlug(null, "stored", null)).toBe("stored");
  });

  it("forgets a remembered gym the person is not in (it selected no membership: a splash forever)", () => {
    expect(resolveOrganizationSlug(null, "left-gym", [gym("first"), gym("second")])).toBe("first");
  });

  it("has none when the person has no gym", () => {
    expect(resolveOrganizationSlug(null, "left-gym", [])).toBeNull();
    expect(resolveOrganizationSlug(null, null, [])).toBeNull();
  });
});
