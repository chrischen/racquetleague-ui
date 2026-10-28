import { describe, expect, it } from "vitest";
import * as RallyTake from "../../src/lib/kiosk/RallyTake.re.mjs";

// ReScript records are plain objects; labeled args compile positionally:
// step(take, rallies, taken), want(take, rallies).

const SEC = 1_000_000;
// 2 s GOPs on the stream clock; the payload is irrelevant here.
const gop = (k: number) => ({ startUs: k * 2 * SEC, endUs: (k + 1) * 2 * SEC, video: [], audio: [] });
const gops = (from: number, to: number) => Array.from({ length: to - from + 1 }, (_, i) => gop(from + i));
const span = (start: number, end: number) => ({ start, end });
const ended = (start: number, end: number, hot = true) => ({
  start: start + 0.75,
  end: end - 0.75,
  heat: 0.9,
  hot,
  keep: span(start, end),
});
const starts = (gs: { startUs: number }[]) => gs.map((g) => g.startUs / SEC);

describe("RallyTake", () => {
  it("wants nothing in dead time and holds nothing", () => {
    const rallies = { inPlay: undefined, ended: [] };
    expect(RallyTake.want(RallyTake.empty, rallies)).toBeUndefined();
    const [take, out] = RallyTake.step(RallyTake.empty, rallies, gops(0, 3));
    expect(take.held).toEqual([]);
    expect(out).toEqual([]);
  });

  it("holds the rally in play from its kept start, then takes only newer GOPs", () => {
    const playing = { inPlay: span(5.25, 9), ended: [] };
    expect(RallyTake.want(RallyTake.empty, playing)).toEqual({ fromUs: 5.25 * SEC, afterUs: -Infinity });
    // The ring hands over the closed GOPs reaching past 5.25 s: [4,6) onwards.
    const [take] = RallyTake.step(RallyTake.empty, playing, gops(2, 4));
    expect(starts(take.held)).toEqual([4, 6, 8]);
    expect(RallyTake.want(take, playing)?.afterUs).toBe(8 * SEC);
  });

  it("hands an ended rally exactly the GOPs of its kept span, past what the ring still holds", () => {
    // Held since the rally started (the ring has since dropped 4-8 s).
    const take = { held: gops(2, 15) };
    const [next, out] = RallyTake.step(take, { inPlay: undefined, ended: [ended(5.25, 31.5)] }, gops(16, 16));
    expect(out).toHaveLength(1);
    expect(starts(out[0].gops)).toEqual([4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30]);
    expect(next.held).toEqual([]);
  });

  it("keeps the next rally's footage when one ends and another is already in play", () => {
    const take = { held: gops(2, 7) };
    const rallies = { inPlay: span(13.5, 16), ended: [ended(5.25, 11.5)] };
    const [next, out] = RallyTake.step(take, rallies, gops(8, 7 + 1));
    expect(starts(out[0].gops)).toEqual([4, 6, 8, 10]);
    expect(starts(next.held)).toEqual([12, 14, 16]);
  });
});
