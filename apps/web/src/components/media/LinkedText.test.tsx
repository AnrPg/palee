import { fireEvent, render, screen } from "@testing-library/react";
import { NextIntlClientProvider } from "next-intl";
import { describe, expect, it } from "vitest";

import en from "../../../messages/en.json";

import { LinkedText, RichTextLink } from "./LinkedText";

function renderText(node: React.ReactNode) {
  return render(
    <NextIntlClientProvider locale="en" messages={en}>
      <p>{node}</p>
    </NextIntlClientProvider>,
  );
}

describe("LinkedText", () => {
  it("renders plain text as it is", () => {
    const { container } = renderText(<LinkedText text={"A1. 5 x 3 pull ups\nA2. hollow"} />);
    expect(container.querySelector("p")?.textContent).toBe("A1. 5 x 3 pull ups\nA2. hollow");
    expect(screen.queryByRole("button")).toBeNull();
  });

  it("shows a YouTube link as a thumbnail with a play button and plays it in a centred player", () => {
    const { container } = renderText(<LinkedText text={"B2. box pike push ups\n(https://www.youtube.com/shorts/gOK3XC8lins)\n2 x max"} />);
    expect(container.textContent).not.toContain("https://");
    const play = screen.getByRole("button", { name: "Play video" });
    expect(play.querySelector("img")?.getAttribute("src")).toBe("https://i.ytimg.com/vi/gOK3XC8lins/hqdefault.jpg");

    fireEvent.click(play);
    const dialog = screen.getByTestId("video-player-dialog");
    const frame = dialog.querySelector("iframe");
    expect(frame?.getAttribute("src")).toContain("https://www.youtube-nocookie.com/embed/gOK3XC8lins?autoplay=1");
    expect(screen.getByRole("link", { name: "Open on YouTube" }).getAttribute("href")).toBe("https://www.youtube.com/shorts/gOK3XC8lins");

    fireEvent.click(screen.getByRole("button", { name: "Close video" }));
    expect(screen.queryByTestId("video-player-dialog")).toBeNull();
  });

  it("closes the player when the backdrop is pressed", () => {
    renderText(<LinkedText text="https://youtu.be/dQw4w9WgXcQ" />);
    fireEvent.click(screen.getByRole("button", { name: "Play video" }));
    const backdrop = screen.getByTestId("video-player-dialog").parentElement as HTMLElement;
    fireEvent.pointerDown(backdrop);
    fireEvent.click(backdrop);
    expect(screen.queryByTestId("video-player-dialog")).toBeNull();
  });

  it("opens other links in a new tab", () => {
    renderText(<LinkedText text="Read https://palee.app/help." />);
    const link = screen.getByRole("link", { name: "https://palee.app/help" });
    expect(link.getAttribute("target")).toBe("_blank");
    expect(link.getAttribute("rel")).toContain("noopener");
  });
});

describe("RichTextLink", () => {
  it("turns a linked YouTube address into the thumbnail and leaves other links as links", () => {
    renderText(
      <>
        <RichTextLink href="https://www.youtube.com/watch?v=dQw4w9WgXcQ">watch</RichTextLink>
        <RichTextLink href="https://palee.app">Palee</RichTextLink>
      </>,
    );
    expect(screen.getByRole("button", { name: "Play video" })).toBeTruthy();
    expect(screen.getByRole("link", { name: "Palee" }).getAttribute("href")).toBe("https://palee.app");
  });
});
