import { fireEvent, render, screen, within } from "@testing-library/react";
import { NextIntlClientProvider } from "next-intl";
import { describe, expect, it, vi } from "vitest";

import el from "../../../messages/el.json";

import { RelationCards, relationKeys } from "./RelationCards";

describe("relationKeys (ADR-871)", () => {
  it("uses the box words at a box", () => {
    expect(relationKeys("member", "box")).toEqual({ label: "member", description: "memberDescription" });
    expect(relationKeys("athlete", null)).toEqual({ label: "athlete", description: "athleteDescription" });
    expect(relationKeys("both", undefined)).toEqual({ label: "both", description: "bothDescription" });
  });

  it("uses the coach words at an independent coach", () => {
    expect(relationKeys("member", "coach")).toEqual({ label: "coachMember", description: "coachMemberDescription" });
    expect(relationKeys("athlete", "coach")).toEqual({ label: "athlete", description: "coachAthleteDescription" });
    expect(relationKeys("both", "coach")).toEqual({ label: "coachBoth", description: "coachBothDescription" });
  });

  it("names keys that exist in every locale's TrainingRelation", () => {
    const messages = el.TrainingRelation as Record<string, string>;
    for (const kind of ["box", "coach"]) {
      for (const relation of ["member", "athlete", "both"] as const) {
        const keys = relationKeys(relation, kind);
        expect(messages[keys.label]).toBeTruthy();
        expect(messages[keys.description]).toBeTruthy();
      }
    }
  });
});

function renderCards(props: Partial<React.ComponentProps<typeof RelationCards>> = {}) {
  const onChange = vi.fn();
  render(
    <NextIntlClientProvider locale="el" messages={el}>
      <RelationCards value="member" onChange={onChange} kind="box" offersOnline legend="Διάλεξε" {...props} />
    </NextIntlClientProvider>,
  );
  return onChange;
}

describe("RelationCards (ADR-871)", () => {
  it("shows three cards with the chosen and current one", () => {
    renderCards({ current: "member" });
    expect(screen.getAllByRole("radio")).toHaveLength(3);
    expect(within(screen.getByTestId("relation-card-member")).getByRole("radio")).toBeChecked();
    expect(within(screen.getByTestId("relation-card-member")).getByText("Τώρα")).toBeInTheDocument();
    expect(screen.getByTestId("relation-card-athlete")).toHaveTextContent("Online αθλητής");
    expect(screen.getByTestId("relation-card-both")).toHaveTextContent("Μέλος box και online αθλητής");
  });

  it("picks a relation", () => {
    const onChange = renderCards();
    fireEvent.click(screen.getByRole("radio", { name: /Online αθλητής/ }));
    expect(onChange).toHaveBeenCalledWith("athlete");
  });

  it("greys the online cards where online is not offered", () => {
    renderCards({ offersOnline: false });
    for (const relation of ["athlete", "both"]) {
      const card = screen.getByTestId(`relation-card-${relation}`);
      expect(card).toHaveTextContent("Δεν προσφέρεται ακόμη");
      expect(card.getAttribute("style")).toContain("opacity: 0.5");
      expect(within(card).getByRole("radio")).toBeDisabled();
    }
    const member = screen.getByTestId("relation-card-member");
    expect(member).not.toHaveTextContent("Δεν προσφέρεται ακόμη");
    expect(within(member).getByRole("radio")).toBeEnabled();
  });

  it("uses the coach words at an independent coach", () => {
    renderCards({ kind: "coach" });
    expect(screen.getByTestId("relation-card-member")).toHaveTextContent("Από κοντά");
    expect(screen.getByTestId("relation-card-both")).toHaveTextContent("Από κοντά και online");
  });
});
