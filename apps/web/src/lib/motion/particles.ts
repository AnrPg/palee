/**
 * The celebration canvas's particles: confetti, fireworks and hearts. Pure
 * state and steps (no DOM, no timers) so the physics is unit-tested with a
 * fixed random source; CelebrationLayer owns the canvas and the frame loop.
 * Steps are per 60 fps frame; `advance` scales them by real elapsed time so a
 * slow phone shows the same motion, only with fewer frames.
 */
import type { Origin } from "@/lib/motion/celebrations";

export type Random = () => number;

type Shape = "rect" | "dot" | "heart";

export type Particle = {
  x: number;
  y: number;
  vx: number;
  vy: number;
  gravity: number;
  drag: number;
  rotation: number;
  spin: number;
  size: number;
  color: string;
  shape: Shape;
  /** Frames left; the particle fades over its last 30. */
  life: number;
  /** A rocket bursts into these when it reaches its height. */
  burst?: { color: string; glint: string; at: number };
};

export type Scene = { particles: Particle[]; width: number; height: number };

const range = (random: Random, min: number, max: number) => min + random() * (max - min);
const pick = <T,>(random: Random, list: readonly T[]) => list[Math.floor(random() * list.length) % list.length];

export function confetti(random: Random, colors: readonly string[], origin: Origin, count: number, power = 1): Particle[] {
  return Array.from({ length: count }, () => {
    // Upwards in a wide fan, never straight down.
    const angle = range(random, -Math.PI * 0.95, -Math.PI * 0.05);
    const speed = range(random, 4, 11) * power;
    return {
      x: origin.x,
      y: origin.y,
      vx: Math.cos(angle) * speed,
      vy: Math.sin(angle) * speed,
      gravity: 0.24,
      drag: 0.985,
      rotation: range(random, 0, Math.PI * 2),
      spin: range(random, -0.3, 0.3),
      size: range(random, 6, 11),
      color: pick(random, colors),
      shape: "rect",
      life: Math.round(range(random, 110, 170)),
    };
  });
}

export function rocket(random: Random, color: string, glint: string, x: number, height: number): Particle {
  return {
    x,
    y: height,
    vx: range(random, -0.6, 0.6),
    vy: -range(random, 9, 12),
    gravity: 0.12,
    drag: 1,
    rotation: 0,
    spin: 0,
    size: 3,
    color,
    shape: "dot",
    life: 120,
    burst: { color, glint, at: height * range(random, 0.18, 0.38) },
  };
}

export function sparks(random: Random, color: string, glint: string, origin: Origin, count = 56): Particle[] {
  return Array.from({ length: count }, (_, index) => {
    const angle = (index / count) * Math.PI * 2;
    const speed = range(random, 2, 5.5);
    return {
      x: origin.x,
      y: origin.y,
      vx: Math.cos(angle) * speed,
      vy: Math.sin(angle) * speed,
      gravity: 0.06,
      drag: 0.97,
      rotation: 0,
      spin: 0,
      size: range(random, 2, 3.2),
      color: random() < 0.3 ? glint : color,
      shape: "dot",
      life: Math.round(range(random, 55, 80)),
    };
  });
}

export function hearts(random: Random, color: string, origin: Origin, count = 9): Particle[] {
  return Array.from({ length: count }, () => {
    const angle = range(random, -Math.PI * 0.85, -Math.PI * 0.15);
    const speed = range(random, 2.5, 5);
    return {
      x: origin.x,
      y: origin.y,
      vx: Math.cos(angle) * speed,
      vy: Math.sin(angle) * speed,
      gravity: 0.08,
      drag: 0.97,
      rotation: range(random, -0.4, 0.4),
      spin: range(random, -0.04, 0.04),
      size: range(random, 10, 16),
      color,
      shape: "heart",
      life: Math.round(range(random, 50, 70)),
    };
  });
}

/**
 * Moves every particle by `frames` (1 = one 60 fps frame), bursts rockets
 * that reached their height, and drops particles that died or left the screen.
 */
export function advance(scene: Scene, frames: number, random: Random): Scene {
  const next: Particle[] = [];
  const step = Math.min(Math.max(frames, 0), 4);
  for (const p of scene.particles) {
    const drag = Math.pow(p.drag, step);
    const moved: Particle = {
      ...p,
      vx: p.vx * drag,
      vy: (p.vy + p.gravity * step) * drag,
      x: p.x + p.vx * step,
      y: p.y + p.vy * step,
      rotation: p.rotation + p.spin * step,
      life: p.life - step,
    };
    if (moved.burst && (moved.y <= moved.burst.at || moved.vy >= 0)) {
      next.push(...sparks(random, moved.burst.color, moved.burst.glint, { x: moved.x, y: moved.y }));
      continue;
    }
    const onScreen = moved.y < scene.height + 40 && moved.x > -40 && moved.x < scene.width + 40;
    if (moved.life > 0 && onScreen) next.push(moved);
  }
  return { ...scene, particles: next };
}

export function opacityOf(p: Particle): number {
  return Math.max(0, Math.min(1, p.life / 30));
}

type Pen = Pick<
  CanvasRenderingContext2D,
  "save" | "restore" | "translate" | "rotate" | "fillRect" | "beginPath" | "arc" | "fill" | "moveTo" | "bezierCurveTo" | "closePath"
> & { fillStyle: CanvasRenderingContext2D["fillStyle"]; globalAlpha: number };

export function draw(pen: Pen, scene: Scene): void {
  for (const p of scene.particles) {
    pen.save();
    pen.globalAlpha = opacityOf(p);
    pen.fillStyle = p.color;
    pen.translate(p.x, p.y);
    pen.rotate(p.rotation);
    if (p.shape === "rect") {
      // The flutter: a confetto turning shows its thin side now and then.
      const turn = Math.abs(Math.cos(p.life * 0.18));
      pen.fillRect(-p.size / 2, -p.size / 4, p.size, (p.size / 2) * turn + 1);
    } else if (p.shape === "dot") {
      pen.beginPath();
      pen.arc(0, 0, p.size, 0, Math.PI * 2);
      pen.fill();
    } else {
      const s = p.size / 2;
      pen.beginPath();
      pen.moveTo(0, s * 0.9);
      pen.bezierCurveTo(-s * 1.6, -s * 0.2, -s * 0.6, -s * 1.3, 0, -s * 0.45);
      pen.bezierCurveTo(s * 0.6, -s * 1.3, s * 1.6, -s * 0.2, 0, s * 0.9);
      pen.closePath();
      pen.fill();
    }
    pen.restore();
  }
}
