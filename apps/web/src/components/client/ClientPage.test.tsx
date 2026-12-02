import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { CollapsibleClientCard } from "./ClientPage";

describe("CollapsibleClientCard", () => {
  it("starts closed and opens its body on a tap (ANR 2026-12-02, «Έλεγχοι τεχνικής»)", () => {
    render(
      <CollapsibleClientCard title="Έλεγχοι τεχνικής" summary="Μοιράσου ένα βίντεο" badge={<span>3 ακόμη</span>}>
        <label htmlFor="video">Σύνδεσμος βίντεο</label>
        <input id="video" />
      </CollapsibleClientCard>,
    );
    const toggle = screen.getByRole("button", { name: /Έλεγχοι τεχνικής/ });
    expect(toggle).toHaveAttribute("aria-expanded", "false");
    expect(screen.queryByLabelText("Σύνδεσμος βίντεο")).toBeNull();
    expect(toggle).toHaveTextContent("3 ακόμη");

    fireEvent.click(toggle);
    expect(toggle).toHaveAttribute("aria-expanded", "true");
    expect(screen.getByLabelText("Σύνδεσμος βίντεο")).toBeInTheDocument();
  });
});
