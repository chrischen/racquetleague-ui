// The event lists' day buckets ("Today", "Saturday · Oct 10") are the
// region's days, in the zone the page prints dates in, whatever zone the
// browser runs in. Run under two process zones to prove the browser's plays
// no part: `TZ=America/Los_Angeles npx vitest run tests/event` and
// `TZ=Asia/Tokyo …` must agree.
import { describe, expect, it } from "vitest";
import {
  getBucketDateDetails,
  getBucketKey,
  makeBucketSetup,
  zonedDayOf,
} from "../../src/components/shared/EventsListUtils.re.mjs";

// Friday 9 October 2026, 16:30 UTC: already Saturday 01:30 in Tokyo, still
// Friday 09:30 in Los Angeles.
const NOW = Date.UTC(2026, 9, 9, 16, 30);
const tokyo = () => makeBucketSetup("Asia/Tokyo", NOW);
const la = () => makeBucketSetup("America/Los_Angeles", NOW);

describe("zonedDayOf", () => {
  it("reads the zone's calendar day, weekday and midnight", () => {
    const day = zonedDayOf(NOW, "Asia/Tokyo");
    expect([day.year, day.month, day.day, day.weekday]).toEqual([2026, 9, 10, 6]);
    expect(new Date(day.dayStartMs).toISOString()).toBe("2026-10-09T15:00:00.000Z");
    const west = zonedDayOf(NOW, "America/Los_Angeles");
    expect([west.day, west.weekday]).toEqual([9, 5]);
    expect(new Date(west.dayStartMs).toISOString()).toBe("2026-10-09T07:00:00.000Z");
  });
});

describe("makeBucketSetup — today is the zone's today", () => {
  it("starts today at the zone's midnight", () => {
    expect(new Date(tokyo().todayStartMs).toISOString()).toBe("2026-10-09T15:00:00.000Z");
    expect(new Date(la().todayStartMs).toISOString()).toBe("2026-10-09T07:00:00.000Z");
  });

  it("names the weekend bucket from the zone's weekday", () => {
    // Saturday already in Tokyo; Friday, with the weekend tomorrow, in LA.
    expect(tokyo().weekendBucketKey).toBe("today");
    expect(la().weekendBucketKey).toBe("tomorrow");
  });

  it("counts next week from the zone's weekday", () => {
    expect(tokyo().nextWeekStartOffset).toBe(2); // Sat → Mon
    expect(la().nextWeekStartOffset).toBe(3); // Fri → Mon
  });
});

describe("getBucketKey — an event belongs to the zone's day", () => {
  // Saturday 23:00 in Tokyo, which is still Saturday 07:00 in LA.
  const lateSaturdayTokyo = Date.UTC(2026, 9, 10, 14, 0);

  it("keeps a late-evening event on its own day in the zone", () => {
    expect(getBucketKey(tokyo(), lateSaturdayTokyo)).toBe("today");
    expect(getBucketKey(la(), lateSaturdayTokyo)).toBe("tomorrow");
  });

  it("buckets by whole days of the zone", () => {
    expect(getBucketKey(tokyo(), Date.UTC(2026, 9, 11, 15, 0))).toBe("2"); // Mon 00:00 Tokyo
    expect(getBucketKey(tokyo(), Date.UTC(2026, 9, 9, 14, 59))).toBe("-1"); // Fri 23:59 Tokyo
    expect(getBucketKey(tokyo(), Date.UTC(2026, 9, 8, 14, 59))).toBe("-2"); // Thu 23:59 Tokyo
  });
});

describe("getBucketDateDetails — the heading's weekday and date agree", () => {
  it("gives the weekday of the zone's date, not the browser's", () => {
    const [isNextWeek, dayIndex, date] = getBucketDateDetails(tokyo(), "2");
    expect(dayIndex).toBe(1); // Monday 12 October in Tokyo
    expect(new Date(date).toISOString()).toBe("2026-10-11T15:00:00.000Z");
    expect(isNextWeek).toBe(true);
    const [, laDay, laDate] = getBucketDateDetails(la(), "2");
    expect(laDay).toBe(0); // Sunday 11 October in LA
    expect(new Date(laDate).toISOString()).toBe("2026-10-11T07:00:00.000Z");
  });

  it("steps over a clock change onto the real midnight", () => {
    // Across the 1 November 2026 change in LA, every bucket still starts at
    // the zone's midnight.
    const before = makeBucketSetup("America/Los_Angeles", Date.UTC(2026, 9, 30, 12, 0));
    const [, , date] = getBucketDateDetails(before, "3"); // Monday 2 November, PST
    expect(new Date(date).toISOString()).toBe("2026-11-02T08:00:00.000Z");
    expect(before.dayIndexOf(date)).toBe(1);
  });
});
