import { describe, expect, it } from "vitest";
import * as FrameTimeline from "../../src/lib/capture/FrameTimeline.re.mjs";

// Labeled args compile positionally: make(frameTimes, fps).

// A camera that runs 30 fps, dips to 20 fps (auto-exposure), then drops two
// frames, then recovers: exactly the shapes that make a uniform "frame/fps"
// clock disagree with the real playback timeline.
const times: number[] = [];
let t = 0;
for (let i = 0; i < 60; i++) { times.push(t); t += 1 / 30; }       // 2 s @30
for (let i = 0; i < 40; i++) { times.push(t); t += 1 / 20; }       // 2 s @20
t += 2 / 30;                                                       // two dropped frames
for (let i = 0; i < 60; i++) { times.push(t); t += 1 / 30; }       // 2 s @30
const fps = 30; // what the server's median-of-first-30 estimate yields
const tl = FrameTimeline.make(times, fps);

describe("FrameTimeline", () => {
  it("maps each real frame time to exactly its analysis time (k / fps)", () => {
    for (let k = 0; k < times.length; k++) {
      expect(FrameTimeline.toAnalysis(tl, times[k])).toBeCloseTo(k / fps, 9);
      expect(FrameTimeline.toVideo(tl, k / fps)).toBeCloseTo(times[k], 9);
      expect(FrameTimeline.frameIndexAt(tl, times[k])).toBe(k);
    }
  });

  it("interpolates between frames and round-trips", () => {
    for (const v of [0.01, 1.234, 2.5, 3.99, 4.3, 5.9]) {
      const a = FrameTimeline.toAnalysis(tl, v);
      expect(FrameTimeline.toVideo(tl, a)).toBeCloseTo(v, 9);
    }
  });

  it("shows the drift a naive overlay would have", () => {
    // During the 20 fps stretch real time runs ahead of frame count: the
    // naive "analysis t = video now" is AHEAD of the true ball.
    const v = times[80]; // 20 frames into the slow stretch
    const naive = v;
    const exact = FrameTimeline.toAnalysis(tl, v);
    expect(naive - exact).toBeGreaterThan(0.3); // > 9 frames of lead
  });

  it("steps land in the middle of real frames", () => {
    // A seek to a frame's exact start shows the PREVIOUS frame in WebKit and
    // Chromium, so a step targets the middle of the frame it means to show.
    const mid = (k: number) => (times[k] + times[k + 1]) / 2;
    const from = times[95] + 0.004; // frame 95 on screen
    expect(FrameTimeline.stepFrames(tl, from, 1)).toBeCloseTo(mid(96), 12);
    expect(FrameTimeline.stepFrames(tl, from, -1)).toBeCloseTo(mid(94), 12);
    // across the dropped-frame gap
    expect(FrameTimeline.stepFrames(tl, times[99], 1)).toBeCloseTo(mid(100), 12);
    // clamps at the ends
    expect(FrameTimeline.stepFrames(tl, times[159], 5)).toBeCloseTo(times[159] + (times[159] - times[158]) / 2, 12);
    expect(FrameTimeline.stepFrames(tl, 0, -3)).toBeCloseTo(mid(0), 12);
    // a step lands on the frame it names, and back again
    const there = FrameTimeline.stepFrames(tl, from, 1);
    expect(FrameTimeline.frameIndexAt(tl, there)).toBe(96);
    expect(FrameTimeline.stepFrames(tl, there, -1)).toBeCloseTo(mid(95), 12);
  });

  it("extrapolates past the last frame with the last interval", () => {
    const last = times[times.length - 1];
    const beyond = FrameTimeline.toAnalysis(tl, last + 1 / 30);
    expect(beyond).toBeCloseTo((times.length - 1 + 1) / fps, 9);
  });

  it("is the identity with no frame table (test clips)", () => {
    const id = FrameTimeline.make([], 30);
    expect(FrameTimeline.toAnalysis(id, 1.234)).toBe(1.234);
    expect(FrameTimeline.toVideo(id, 1.234)).toBe(1.234);
    expect(FrameTimeline.frameIndexAt(id, 1.0)).toBe(30);
    expect(FrameTimeline.stepFrames(id, 1.0, 1)).toBeCloseTo((31 + 0.5) / 30, 12);
  });

  it("reads a clip's frame rate from its own timestamps (median spacing)", () => {
    // Most gaps are 1/30 s: the 20 fps stretch and the drop do not move it.
    expect(FrameTimeline.medianFps(times)).toBeCloseTo(30, 6);
    expect(FrameTimeline.medianFps([0])).toBe(0);
    expect(FrameTimeline.medianFps([])).toBe(0);
  });
});
