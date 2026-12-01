import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { FitFigure } from "./FitFigure";

describe("FitFigure", () => {
  it("sizes a plain figure by its own length, inside a container box", () => {
    render(<FitFigure testId="figure">{"1.420,00 €"}</FitFigure>);
    const figure = screen.getByTestId("figure");
    expect(figure.textContent).toBe("1.420,00 €");
    expect(figure.className).toContain("fit-figure");
    expect(figure.style.getPropertyValue("--fit-chars")).toBe("10");
    expect(figure.style.getPropertyValue("--fit-max")).toBe("1.5rem");
    expect(figure.parentElement?.className).toBe("fit-figure-box");
  });

  it("uses fitText when the figure is wrapped in a link", () => {
    render(
      <FitFigure testId="figure" fitText="12.345,67 €" max="2rem" min="1rem">
        <a href="/x">12.345,67 €</a>
      </FitFigure>,
    );
    const figure = screen.getByTestId("figure");
    expect(figure.style.getPropertyValue("--fit-chars")).toBe("11");
    expect(figure.style.getPropertyValue("--fit-max")).toBe("2rem");
    expect(figure.style.getPropertyValue("--fit-min")).toBe("1rem");
  });
});
