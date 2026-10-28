import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import * as FrameTimeline from "../../src/lib/capture/FrameTimeline.re.mjs";

// The kiosk units' answers from the one implementation the native apps call
// (dinkhunt native/kiosk-core, `kiosk_fixtures`, which keeps this copy current):
// this page's ports must give the same. A browser lands a frame mid-interval
// (FrameTimeline.showFrame), so the `midInterval` half of the steps is ours.
const fixture = JSON.parse(readFileSync(join(process.cwd(), "tests/kiosk/fixtures/kiosk_core.json"), "utf8"));

type Pair = [number, number];
type Case = {
  name: string;
  frameTimes: number[];
  fps: number;
  toAnalysis: Pair[];
  toVideo: Pair[];
  frameIndex: Pair[];
  framePosition: Pair[];
  showFrame: { midInterval: Pair[] };
  stepFrames: { midInterval: [[number, number], number][] };
};

// Equal values (-0 equals 0: no player tells them apart).
const differences = (rows: [string, number, number][]) =>
  rows.filter(([, got, want]) => got !== want).map(([what, got, want]) => `${what}: ${got} vs ${want}`);

describe("kiosk core fixture", () => {
  for (const c of fixture.timeline as Case[]) {
    it(`FrameTimeline: ${c.name}`, () => {
      const tl = FrameTimeline.make(c.frameTimes, c.fps);
      const rows: [string, number, number][] = [
        ...c.toAnalysis.map(([v, want]): [string, number, number] => [`toAnalysis(${v})`, FrameTimeline.toAnalysis(tl, v), want]),
        ...c.toVideo.map(([a, want]): [string, number, number] => [`toVideo(${a})`, FrameTimeline.toVideo(tl, a), want]),
        ...c.frameIndex.map(([v, want]): [string, number, number] => [`frameIndexAt(${v})`, FrameTimeline.frameIndexAt(tl, v), want]),
        ...c.framePosition.map(([v, want]): [string, number, number] => [`framePositionAt(${v})`, FrameTimeline.framePositionAt(tl, v), want]),
        ...c.showFrame.midInterval.map(([k, want]): [string, number, number] => [`showFrame(${k})`, FrameTimeline.showFrame(tl, k), want]),
        ...c.stepFrames.midInterval.map(([[v, n], want]): [string, number, number] => [`stepFrames(${v}, ${n})`, FrameTimeline.stepFrames(tl, v, n), want]),
      ];
      expect(rows.length).toBeGreaterThan(0);
      expect(differences(rows)).toEqual([]);
    });
  }

  it("medianFps", () => {
    const rows = (fixture.medianFps as [number[], number][]).map(
      ([times, want]): [string, number, number] => [`medianFps(${times.length} frames)`, FrameTimeline.medianFps(times), want],
    );
    expect(differences(rows)).toEqual([]);
  });
});
