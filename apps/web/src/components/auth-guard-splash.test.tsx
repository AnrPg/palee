import { render, screen } from "@testing-library/react";
import { NextIntlClientProvider } from "next-intl";
import { beforeEach, describe, expect, it, vi } from "vitest";

import en from "../../messages/en.json";

const replace = vi.fn();
const session: { status: string; currentUser: unknown; restoreFailed: boolean } = {
  status: "loading",
  currentUser: null,
  restoreFailed: false,
};
const memberships = { isLoading: false, membership: null as unknown, role: "member" };

vi.mock("next/navigation", () => ({
  usePathname: () => "/org/milos/home",
  useRouter: () => ({ replace }),
}));
vi.mock("@/components/session-provider", () => ({ useSession: () => session }));
vi.mock("@/lib/membership-role", () => ({
  useSelectedMembershipRole: () => memberships,
}));

import { AuthGuard } from "./auth-guard";

function renderGuard(props: Partial<React.ComponentProps<typeof AuthGuard>> = {}) {
  return render(
    <NextIntlClientProvider locale="en" messages={en}>
      <AuthGuard {...props}>
        <p>app</p>
      </AuthGuard>
    </NextIntlClientProvider>,
  );
}

beforeEach(() => {
  replace.mockReset();
  Object.assign(session, { status: "loading", currentUser: null, restoreFailed: false });
  Object.assign(memberships, { isLoading: false, membership: null, role: "member" });
});

describe("AuthGuard splash", () => {
  it("carries a way out that works without JavaScript, revealed by CSS after a delay", () => {
    renderGuard();
    const fallback = screen.getByTestId("splash-fallback");
    expect(fallback.className).toContain("splash-fallback");
    expect(screen.getByRole("link", { name: "Try again" }).getAttribute("href")).toBe("/org/milos/home");
    expect(screen.getByRole("link", { name: "Sign in again" }).getAttribute("href")).toBe(
      "/login?next=%2Forg%2Fmilos%2Fhome&restore=failed",
    );
  });

  it("sends a failed restore to sign in with the reason", () => {
    Object.assign(session, { status: "guest", restoreFailed: true });
    renderGuard();
    expect(replace).toHaveBeenCalledWith("/login?next=%2Forg%2Fmilos%2Fhome&restore=failed");
  });

  it("sends a plain guest to sign in without a reason", () => {
    Object.assign(session, { status: "guest", restoreFailed: false });
    renderGuard();
    expect(replace).toHaveBeenCalledWith("/login?next=%2Forg%2Fmilos%2Fhome");
  });

  describe("a signed-in admin opening the app", () => {
    const admin = { id: "u1", role: "admin", vendor: false };

    it("waits on the splash while the gyms load", () => {
      Object.assign(session, { status: "authenticated", currentUser: admin });
      Object.assign(memberships, { isLoading: true });
      renderGuard({ roleRedirects: { admin: "/admin" } });
      expect(screen.getByTestId("splash-fallback")).toBeTruthy();
    });

    it("leaves the splash once the gyms are in, even with none selected", () => {
      Object.assign(session, { status: "authenticated", currentUser: admin });
      Object.assign(memberships, { isLoading: false, membership: null, role: "member" });
      renderGuard({ roleRedirects: { admin: "/admin" } });
      expect(screen.queryByTestId("splash-fallback")).toBeNull();
      expect(replace).toHaveBeenCalledWith("/admin");
    });
  });
});
