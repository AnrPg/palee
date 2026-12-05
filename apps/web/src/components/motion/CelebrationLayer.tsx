"use client";

import { useEffect, useId, useRef, useState } from "react";

import { useUiTranslations } from "@/i18n/ui";
import { effectsFor, onCelebrate, type Effect } from "@/lib/motion/celebrations";
import { motionAllowed } from "@/lib/motion/motion-policy";
import { advance, confetti, draw, hearts, rocket, type Scene } from "@/lib/motion/particles";

/** The card shown in the middle of the screen (PR stamp, streak, badge). */
type Card = Extract<Effect, { type: "stamp" | "flame" | "badge" }> & { id: number };

const CARD_MS = 2200;

function themeColors(): { party: string[]; heat: string; primary: string } {
  const style = getComputedStyle(document.documentElement);
  const read = (name: string, fallback: string) => style.getPropertyValue(name).trim() || fallback;
  const spark = read("--spark", "#E4FF6E");
  const primary = read("--primary", "#2F5BFF");
  const heat = read("--heat", "#E0203F");
  return { party: [spark, primary, heat, read("--primary-strong", "#1F45E0"), spark, "#FFFFFF"], heat, primary };
}

/**
 * Draws every celebration of the app (lib/motion/celebrations): one canvas
 * over everything for particles and one card at a time for the big moments.
 * It never takes a tap (pointer-events: none), never moves focus, and draws
 * nothing under «Μείωση κίνησης»; the card's words are still announced.
 */
export function CelebrationLayer() {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const sceneRef = useRef<Scene>({ particles: [], width: 0, height: 0 });
  const frameRef = useRef<number | null>(null);
  const [card, setCard] = useState<Card | null>(null);

  useEffect(() => {
    let cardTimer: ReturnType<typeof setTimeout> | undefined;
    const timers = new Set<ReturnType<typeof setTimeout>>();
    let nextId = 1;

    const fit = () => {
      const canvas = canvasRef.current;
      const context = canvas?.getContext("2d");
      if (!canvas || !context) return null;
      const ratio = window.devicePixelRatio || 1;
      const width = window.innerWidth;
      const height = window.innerHeight;
      if (canvas.width !== Math.round(width * ratio) || canvas.height !== Math.round(height * ratio)) {
        canvas.width = Math.round(width * ratio);
        canvas.height = Math.round(height * ratio);
      }
      context.setTransform(ratio, 0, 0, ratio, 0, 0);
      sceneRef.current = { ...sceneRef.current, width, height };
      return context;
    };

    const run = () => {
      if (frameRef.current !== null) return;
      let last = performance.now();
      const tick = (now: number) => {
        const context = canvasRef.current?.getContext("2d");
        if (!context) {
          frameRef.current = null;
          return;
        }
        const frames = (now - last) / (1000 / 60);
        last = now;
        sceneRef.current = advance(sceneRef.current, frames, Math.random);
        context.clearRect(0, 0, sceneRef.current.width, sceneRef.current.height);
        draw(context, sceneRef.current);
        frameRef.current = sceneRef.current.particles.length > 0 ? requestAnimationFrame(tick) : null;
      };
      frameRef.current = requestAnimationFrame(tick);
    };

    const add = (make: (scene: Scene) => Scene["particles"]) => {
      if (!fit()) return;
      sceneRef.current = { ...sceneRef.current, particles: [...sceneRef.current.particles, ...make(sceneRef.current)] };
      run();
    };

    const play = (effect: Effect) => {
      const colors = themeColors();
      switch (effect.type) {
        case "confetti":
          add(({ width, height }) =>
            effect.amount === "big"
              ? [
                  ...confetti(Math.random, colors.party, { x: width * 0.15, y: height * 0.9 }, 90, 1.5),
                  ...confetti(Math.random, colors.party, { x: width * 0.85, y: height * 0.9 }, 90, 1.5),
                ]
              : confetti(Math.random, colors.party, effect.origin ?? { x: width / 2, y: height * 0.6 }, 70, 1.15),
          );
          break;
        case "fireworks":
          [0, 1, 2, 3].forEach((index) => {
            const timer = setTimeout(() => {
              timers.delete(timer);
              add(({ width, height }) => [rocket(Math.random, colors.party[index % 3], width * (0.2 + 0.2 * index), height)]);
            }, index * 320);
            timers.add(timer);
          });
          break;
        case "hearts":
          add(() => hearts(Math.random, colors.heat, effect.origin));
          break;
        default:
          clearTimeout(cardTimer);
          setCard({ ...effect, id: nextId++ });
          cardTimer = setTimeout(() => setCard(null), CARD_MS);
      }
    };

    const stop = onCelebrate((celebration) => {
      const allowed = motionAllowed();
      for (const effect of effectsFor(celebration)) {
        // Without motion only the words remain (announced by the card).
        if (allowed || effect.type === "stamp" || effect.type === "flame" || effect.type === "badge") play(effect);
      }
    });
    const onResize = () => {
      if (sceneRef.current.particles.length > 0) fit();
    };
    window.addEventListener("resize", onResize);
    return () => {
      stop();
      window.removeEventListener("resize", onResize);
      clearTimeout(cardTimer);
      timers.forEach(clearTimeout);
      if (frameRef.current !== null) cancelAnimationFrame(frameRef.current);
      frameRef.current = null;
    };
  }, []);

  return (
    <>
      <canvas ref={canvasRef} aria-hidden="true" className="celebration-canvas" />
      <div role="status" aria-live="polite" className="celebration-stage">
        {card ? <CelebrationCard key={card.id} card={card} /> : null}
      </div>
    </>
  );
}

function CelebrationCard({ card }: { card: Card }) {
  const i18n = useUiTranslations();
  if (card.type === "stamp") {
    return (
      <div className="celebration-card celebration-shake">
        <div className="celebration-stamp">
          {i18n("pr55af204")}
          {card.label ? <small>{card.label}</small> : null}
        </div>
      </div>
    );
  }
  if (card.type === "flame") {
    return (
      <div className="celebration-card">
        <div className="celebration-tile">
          <span className="flex items-center gap-2">
            <FlameIcon className="motion-flame h-14 w-12" />
            <b className="celebration-figure motion-pop">{card.weeks}</b>
          </span>
          <span className="text-sm font-bold">{card.label}</span>
        </div>
      </div>
    );
  }
  return (
    <div className="celebration-card">
      <div className="celebration-tile">
        <span className="relative grid place-items-center">
          <span className="celebration-rays" aria-hidden="true" />
          <span className="celebration-badge">{card.symbol ?? "★"}</span>
        </span>
        <span className="relative text-sm font-bold">{card.label}</span>
      </div>
    </div>
  );
}

/** The streak flame (also used beside the streak in the Journal). */
export function FlameIcon({ className }: { className?: string }) {
  const gradient = "flame" + useId().replace(/:/g, "");
  return (
    <svg viewBox="0 0 46 58" className={className} aria-hidden="true">
      <defs>
        <linearGradient id={gradient} x1="0" y1="1" x2="0" y2="0">
          <stop offset="0" stopColor="var(--heat)" />
          <stop offset="0.55" stopColor="var(--warning)" />
          <stop offset="1" stopColor="var(--spark)" />
        </linearGradient>
      </defs>
      <path fill={"url(#" + gradient + ")"} d="M23 2c3 10 15 16 15 32a15 15 0 0 1-30 0c0-9 5-13 7-20 2 6 6 7 6 7S19 12 23 2z" />
    </svg>
  );
}

