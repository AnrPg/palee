import { describe, expect, it, vi } from "vitest";

import { advance, confetti, draw, hearts, opacityOf, rocket, type Scene } from "./particles";

/** A repeatable random source. */
function seeded(seed = 1) {
  let value = seed;
  return () => {
    value = (value * 16807) % 2147483647;
    return (value - 1) / 2147483646;
  };
}

const COLORS = ["#E4FF6E", "#2F5BFF"];

describe("particles", () => {
  it("throws confetti upwards from its origin in the theme colours", () => {
    const pieces = confetti(seeded(), COLORS, { x: 100, y: 200 }, 50);
    expect(pieces).toHaveLength(50);
    for (const p of pieces) {
      expect(p.vy).toBeLessThan(0);
      expect(COLORS).toContain(p.color);
      expect([p.x, p.y]).toEqual([100, 200]);
    }
  });

  it("pulls confetti down with gravity and drops it once it leaves the screen", () => {
    let scene: Scene = { particles: confetti(seeded(), COLORS, { x: 50, y: 50 }, 10), width: 100, height: 100 };
    const firstVy = scene.particles[0].vy;
    scene = advance(scene, 1, seeded());
    expect(scene.particles[0].vy).toBeGreaterThan(firstVy * 0.99);
    for (let i = 0; i < 400 && scene.particles.length > 0; i++) scene = advance(scene, 1, seeded());
    expect(scene.particles).toHaveLength(0);
  });

  it("bursts a rocket into sparks at its height", () => {
    let scene: Scene = { particles: [rocket(seeded(), "#E0203F", "#FFFFFF", 100, 400)], width: 200, height: 400 };
    for (let i = 0; i < 60 && scene.particles.every((p) => p.burst); i++) scene = advance(scene, 1, seeded());
    expect(scene.particles.length).toBeGreaterThan(20);
    expect(scene.particles.some((p) => p.burst)).toBe(false);
  });

  it("caps a long frame so a stalled tab does not teleport particles", () => {
    const scene: Scene = { particles: hearts(seeded(), "#E0203F", { x: 50, y: 50 }, 1), width: 100, height: 100 };
    const p = scene.particles[0];
    const moved = advance(scene, 100, seeded()).particles[0];
    expect(Math.abs(moved.x - p.x)).toBeLessThanOrEqual(Math.abs(p.vx) * 4 + 0.001);
  });

  it("fades particles over their last frames", () => {
    expect(opacityOf({ life: 60 } as never)).toBe(1);
    expect(opacityOf({ life: 15 } as never)).toBe(0.5);
    expect(opacityOf({ life: -3 } as never)).toBe(0);
  });

  it("draws every particle", () => {
    const pen = {
      save: vi.fn(), restore: vi.fn(), translate: vi.fn(), rotate: vi.fn(), fillRect: vi.fn(),
      beginPath: vi.fn(), arc: vi.fn(), fill: vi.fn(), moveTo: vi.fn(), bezierCurveTo: vi.fn(), closePath: vi.fn(),
      fillStyle: "", globalAlpha: 1,
    };
    const particles = [
      ...confetti(seeded(), COLORS, { x: 0, y: 0 }, 2),
      ...hearts(seeded(), "#E0203F", { x: 0, y: 0 }, 1),
      rocket(seeded(), "#fff", "#fff", 0, 10),
    ];
    draw(pen, { particles, width: 10, height: 10 });
    expect(pen.save).toHaveBeenCalledTimes(4);
    expect(pen.fillRect).toHaveBeenCalledTimes(2);
    expect(pen.bezierCurveTo).toHaveBeenCalledTimes(2);
    expect(pen.arc).toHaveBeenCalledTimes(1);
  });
});
