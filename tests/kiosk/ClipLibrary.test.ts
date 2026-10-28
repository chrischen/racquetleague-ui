import { describe, expect, it } from "vitest";
import * as Kiosk from "../../src/components/organisms/Kiosk.re.mjs";

// clipsByDay(kept newest-first, now): runs of the local day each clip was
// made, headed Today / Yesterday / the date; no time of making → Earlier.
const at = (y: number, m: number, d: number, h: number) => new Date(y, m - 1, d, h).getTime();
const kept = (url: string, createdAt?: number) => ({
  clip: { url, durationSeconds: 10, capturedAt: "10:00", frameTimes: [], createdAt },
  session: "s1",
  bytes: 1e6,
  exported: false,
});
const now = at(2026, 10, 27, 15);

describe("Kiosk.clipsByDay", () => {
  it("heads today's and yesterday's clips by name and keeps their order", () => {
    const days = Kiosk.clipsByDay([kept("a", at(2026, 10, 27, 14)), kept("b", at(2026, 10, 27, 9)), kept("c", at(2026, 10, 26, 20))], now);
    expect(days.map(([day, clips]: [string, { clip: { url: string } }[]]) => [day, clips.map(k => k.clip.url)])).toEqual([
      ["Today", ["a", "b"]],
      ["Yesterday", ["c"]],
    ]);
  });
  it("heads an older day by its date, and a clip with no time under Earlier", () => {
    const days = Kiosk.clipsByDay([kept("a", at(2026, 10, 20, 9)), kept("b")], now);
    expect(days.map(([day]: [string]) => day)).toEqual([
      new Date(at(2026, 10, 20, 9)).toLocaleDateString(undefined, { weekday: "long", month: "long", day: "numeric" }),
      "Earlier",
    ]);
  });
  it("is empty for no clips", () => {
    expect(Kiosk.clipsByDay([], now)).toEqual([]);
  });
});

describe("Kiosk.formatBytes", () => {
  it("shows decimal units as the device's storage settings do", () => {
    expect(Kiosk.formatBytes(2_340_000_000)).toBe("2.3 GB");
    expect(Kiosk.formatBytes(340_400_000)).toBe("340 MB");
    expect(Kiosk.formatBytes(52_000)).toBe("52 KB");
  });
});
