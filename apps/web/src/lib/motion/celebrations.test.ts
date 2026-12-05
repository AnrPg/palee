import { describe, expect, it, vi } from "vitest";

import { celebrate, celebrationForCommand, effectsFor, onCelebrate, originOf } from "./celebrations";

describe("celebrations", () => {
  it("cheers every everyday success with confetti (ANR: «Σε κάθε επιτυχία»)", () => {
    for (const kind of ["booking", "checkin", "payment", "workout"] as const) {
      expect(effectsFor({ kind })).toEqual([{ type: "confetti", amount: "small", origin: undefined }]);
    }
  });

  it("gives the big moments their own show", () => {
    expect(effectsFor({ kind: "pr", label: "Back Squat" }).map((e) => e.type)).toEqual(["stamp", "confetti"]);
    expect(effectsFor({ kind: "streak", weeks: 7, label: "7 weeks" })[0]).toEqual({ type: "flame", weeks: 7, label: "7 weeks" });
    expect(effectsFor({ kind: "weeklyGoal" })).toEqual([{ type: "fireworks" }]);
    expect(effectsFor({ kind: "badge", label: "10 WOD" })[0]).toEqual({ type: "badge", label: "10 WOD", symbol: null });
    expect(effectsFor({ kind: "kudos", origin: { x: 1, y: 2 } })).toEqual([{ type: "hearts", origin: { x: 1, y: 2 } }]);
  });

  it("celebrates a member's own outbox commands, not staff routine work", () => {
    expect(celebrationForCommand("booking.request")).toEqual({ kind: "booking" });
    expect(celebrationForCommand("training_log.create")).toEqual({ kind: "workout" });
    expect(celebrationForCommand("booking.approve")).toBeNull();
    expect(celebrationForCommand("journal_comment.save")).toBeNull();
  });

  it("delivers to listeners, survives a broken one, and unsubscribes", () => {
    const broken = vi.fn(() => {
      throw new Error("boom");
    });
    const listener = vi.fn();
    const stopBroken = onCelebrate(broken);
    const stop = onCelebrate(listener);
    expect(() => celebrate({ kind: "booking" })).not.toThrow();
    expect(listener).toHaveBeenCalledWith({ kind: "booking" });
    stop();
    stopBroken();
    celebrate({ kind: "payment" });
    expect(listener).toHaveBeenCalledTimes(1);
  });

  it("finds the centre of an element", () => {
    const element = { getBoundingClientRect: () => ({ left: 10, top: 20, width: 40, height: 10 }) } as unknown as Element;
    expect(originOf(element)).toEqual({ x: 30, y: 25 });
    expect(originOf(null)).toBeUndefined();
  });
});
