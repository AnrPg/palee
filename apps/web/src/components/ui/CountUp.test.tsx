import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";

import { CountUp } from "./CountUp";

describe("CountUp", () => {
  it("shows the final value at once without motion (tests, «Μείωση κίνησης»)", () => {
    render(<CountUp value={42} format={(n) => `${n} WOD`} />);
    expect(screen.getByText("42 WOD")).toBeTruthy();
  });
});
