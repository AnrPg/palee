import { render, screen } from "@testing-library/react";
import { NextIntlClientProvider } from "next-intl";
import { describe, expect, it } from "vitest";

import el from "../../../messages/el.json";

import { CoachBadges } from "./CoachBadges";

function renderBadges(badge: React.ComponentProps<typeof CoachBadges>["badge"]) {
  return render(
    <NextIntlClientProvider locale="el" messages={el}>
      <CoachBadges badge={badge} />
    </NextIntlClientProvider>,
  );
}

describe("CoachBadges (ADR-871)", () => {
  it("shows both the independent badge and each box coached at", () => {
    renderBadges({ independent: true, coach_at: ["Milos Method", "Kypseli"] });
    const badges = screen.getByTestId("coach-badges");
    expect(badges).toHaveTextContent("Ανεξάρτητος coach");
    expect(badges).toHaveTextContent("Coach στο Milos Method");
    expect(badges).toHaveTextContent("Coach στο Kypseli");
  });

  it("shows only the box badge for a box coach", () => {
    renderBadges({ independent: false, coach_at: ["Kypseli"] });
    expect(screen.getByTestId("coach-badges")).not.toHaveTextContent("Ανεξάρτητος coach");
    expect(screen.getByText("Coach στο Kypseli")).toBeInTheDocument();
  });

  it("shows nothing for anyone else", () => {
    const { container } = renderBadges({ independent: false, coach_at: [] });
    expect(container).toBeEmptyDOMElement();
    renderBadges(null);
    expect(screen.queryByTestId("coach-badges")).toBeNull();
  });
});
