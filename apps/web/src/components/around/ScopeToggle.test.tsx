import { fireEvent, render, screen, within } from "@testing-library/react";
import { NextIntlClientProvider } from "next-intl";
import { beforeEach, describe, expect, it, vi } from "vitest";

import en from "../../../messages/en.json";

import { ScopeToggle } from "./ScopeToggle";

const setScope = vi.hoisted(() => vi.fn());
vi.mock("./use-around", () => ({ useHomeScope: () => ({ setScope }) }));
vi.mock("next/link", () => ({
  default: ({ children, href, ...props }: React.AnchorHTMLAttributes<HTMLAnchorElement> & { href: string; replace?: boolean }) => {
    const rest = { ...props };
    delete rest.replace;
    return (
      <a
        href={href}
        {...rest}
        onClick={(event) => {
          event.preventDefault();
          rest.onClick?.(event);
        }}
      >
        {children}
      </a>
    );
  },
}));

const renderBar = (ui: React.ReactNode) =>
  render(
    <NextIntlClientProvider locale="en" messages={en}>
      {ui}
    </NextIntlClientProvider>,
  );

beforeEach(() => {
  window.localStorage.clear();
  setScope.mockClear();
});

describe("ScopeToggle (ADR-1050)", () => {
  it("is the Feed's one bar: Friends · Box · Palee · Around me", () => {
    renderBar(<ScopeToggle current="feed" hasClubs />);
    const bar = screen.getByRole("navigation", { name: "What Feed shows" });
    expect(within(bar).getAllByRole("link").map((link) => link.textContent)).toEqual(["Friends", "Box", "Palee", "Around me"]);
    // A member with a club starts on Box.
    expect(within(bar).getByRole("link", { name: "Box" })).toHaveAttribute("aria-current", "page");
    expect(within(bar).getByRole("link", { name: "Around me" })).toHaveAttribute("href", "/around");
  });

  it("starts on Palee without a club, and remembers the tier picked", () => {
    renderBar(<ScopeToggle current="feed" />);
    expect(screen.getByRole("link", { name: "Palee" })).toHaveAttribute("aria-current", "page");
    fireEvent.click(screen.getByRole("link", { name: "Friends" }));
    expect(screen.getByRole("link", { name: "Friends" })).toHaveAttribute("aria-current", "page");
    expect(window.localStorage.getItem("palee:feed-tier")).toBe("friends");
    expect(setScope).toHaveBeenCalledWith("clubs");
  });

  it("on Around me only Around me is current; a tier goes back to the Feed", () => {
    renderBar(<ScopeToggle current="around" hasClubs />);
    expect(screen.getByRole("link", { name: "Around me" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("link", { name: "Box" })).not.toHaveAttribute("aria-current");
    fireEvent.click(screen.getByRole("link", { name: "Palee" }));
    expect(setScope).toHaveBeenCalledWith("clubs");
    expect(window.localStorage.getItem("palee:feed-tier")).toBe("palee");
  });
});
