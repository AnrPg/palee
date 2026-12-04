import { fireEvent, render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { MeSheetButton } from "@/components/member-app/me/MeSheet";

let profileCount = 1;
let profiles: { id: string; display_name: string; handle: string; avatar_url: string | null; current: boolean }[] = [];
let switchingTo: string | null = null;
let failed = false;
const switchTo = vi.fn();
const useAccountProfiles = vi.fn();

vi.mock("next-intl", () => ({
  useTranslations: (scope: string) => (key: string) => `${scope}.${key}`,
}));

vi.mock("next/link", () => ({
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  default: ({ href, children, ...rest }: any) => (
    <a href={href} {...rest}>
      {children}
    </a>
  ),
}));

vi.mock("@/components/session-provider", () => ({
  useSession: () => ({ currentUser: { id: "u1", profile_count: profileCount }, signOut: vi.fn() }),
}));

vi.mock("@/components/account/use-account-profiles", () => ({
  useAccountProfiles: (enabled: boolean) => {
    useAccountProfiles(enabled);
    return { data: enabled ? { profiles } : undefined };
  },
  useSwitchProfile: () => ({ switchTo, switchingTo, failed }),
}));

vi.mock("@/components/buddy/use-buddies", () => ({ useBuddies: () => ({ data: [] }) }));
vi.mock("@/components/member-app/me/use-password-resets", () => ({ usePasswordResets: () => ({ toAct: 0 }) }));
vi.mock("@/components/member-app/me/use-open-console", () => ({ useOpenConsole: () => null }));
vi.mock("@/lib/membership-role", () => ({ useSelectedMembershipRole: () => ({ memberships: [] }) }));
vi.mock("@/lib/use-business-features", () => ({ useFeatureAtAnyBusiness: () => false }));
vi.mock("@/lib/billing-providers", () => ({ useHasBillingProviders: () => ({ hasBillingProviders: false }) }));
vi.mock("@/components/social/PersonAvatar", () => ({ PersonAvatar: () => <span data-testid="avatar" /> }));

beforeEach(() => {
  profileCount = 1;
  profiles = [];
  switchingTo = null;
  failed = false;
  switchTo.mockReset();
  useAccountProfiles.mockReset();
});

function openSheet() {
  render(<MeSheetButton />);
  fireEvent.click(screen.getByTestId("me-sheet-button"));
  return screen.getByTestId("me-sheet");
}

describe("MeSheet «Αλλαγή προφίλ»", () => {
  it("is not there, and loads nothing, for a login with one profile", () => {
    openSheet();
    expect(screen.queryByTestId("me-sheet-switch-profile")).toBeNull();
    expect(useAccountProfiles).toHaveBeenCalledWith(false);
  });

  it("names the other profiles and switches to the one picked", () => {
    profileCount = 3;
    profiles = [
      { id: "u1", display_name: "Me", handle: "me", avatar_url: null, current: true },
      { id: "u2", display_name: "Coach Maria", handle: "coach.maria", avatar_url: null, current: false },
      { id: "u3", display_name: "Kid", handle: "kid", avatar_url: null, current: false },
    ];
    openSheet();
    const row = screen.getByRole("button", { name: /accountProfiles\.switchTo/ });
    expect(row).toHaveTextContent("@coach.maria · @kid");
    expect(row).toHaveAttribute("aria-expanded", "false");
    expect(screen.queryByRole("button", { name: /Coach Maria/ })).toBeNull();

    fireEvent.click(row);
    expect(row).toHaveAttribute("aria-expanded", "true");
    expect(screen.queryByRole("button", { name: /^Me@me$/ })).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: /Coach Maria/ }));
    expect(switchTo).toHaveBeenCalledWith("u2");
  });

  it("says so when the switch fails", () => {
    profileCount = 2;
    failed = true;
    profiles = [
      { id: "u1", display_name: "Me", handle: "me", avatar_url: null, current: true },
      { id: "u2", display_name: "Other", handle: "other", avatar_url: null, current: false },
    ];
    openSheet();
    fireEvent.click(screen.getByRole("button", { name: /accountProfiles\.switchTo/ }));
    expect(screen.getByText("accountProfiles.switchError")).toBeInTheDocument();
  });
});
