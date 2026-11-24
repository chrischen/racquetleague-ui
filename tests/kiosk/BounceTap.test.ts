import { describe, expect, it } from "vitest";
import * as BounceTap from "../../src/lib/kiosk/BounceTap.re.mjs";

const mark = (index: number, x: number, y: number) => ({ index, x, y, half: 26, labelY: y + 36 });

describe("BounceTap.pick", () => {
  const marks = [mark(0, 400, 600), mark(1, 900, 500), mark(2, 960, 520)];

  it("takes the mark a tap is on: its ring or its label", () => {
    expect(BounceTap.pick(marks, 400, 600, 20)).toBe(0);
    expect(BounceTap.pick(marks, 410, 630, 20)).toBe(0); // the label under the ring
  });

  it("takes a tap a finger's width off the mark, and nothing further away", () => {
    expect(BounceTap.pick(marks, 400 + 26 + 15, 600, 20)).toBe(0);
    expect(BounceTap.pick(marks, 400 + 26 + 25, 600, 20)).toBeUndefined();
    expect(BounceTap.pick(marks, 400, 540, 20)).toBeUndefined();
  });

  it("takes the nearest of two marks a tap could be on", () => {
    expect(BounceTap.pick(marks, 930, 490, 30)).toBe(1);
    expect(BounceTap.pick(marks, 975, 545, 30)).toBe(2);
  });

  it("takes nothing with no marks drawn", () => {
    expect(BounceTap.pick([], 400, 600, 20)).toBeUndefined();
  });
});
