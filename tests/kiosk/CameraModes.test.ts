import { beforeEach, describe, expect, it } from "vitest";
import * as BrowserHost from "../../src/lib/kiosk/BrowserHost.re.mjs";
import * as KioskCourt from "../../src/lib/kiosk/KioskCourt.re.mjs";

// ReScript: labeled args compile positionally; CameraView(key) is {TAG: "CameraView", _0: key}.
const mode = (width: number, height: number, fps: number) => ({ width, height, fps });
const label = (m: { width: number; height: number; fps: number }) => `${m.height}p${m.fps}`;

describe("BrowserHost.modesOf", () => {
  it("offers the standard 16:9 modes within the camera's ranges, smallest first", () => {
    const caps = { width: { max: 3840 }, height: { max: 2160 }, frameRate: { max: 60 } };
    expect(BrowserHost.modesOf(caps, mode(1920, 1080, 30)).map(label)).toEqual([
      "720p30", "720p60", "1080p30", "1080p60", "1440p30", "1440p60", "2160p30", "2160p60",
    ]);
  });

  it("stops at the camera's largest size and rate", () => {
    const caps = { width: { max: 1920 }, height: { max: 1080 }, frameRate: { max: 30 } };
    expect(BrowserHost.modesOf(caps, mode(1920, 1080, 30)).map(label)).toEqual(["720p30", "1080p30"]);
  });

  it("is the running mode alone when the camera reports no ranges", () => {
    expect(BrowserHost.modesOf({}, mode(1280, 720, 24)).map(label)).toEqual(["720p24"]);
  });
});

describe("KioskCourt camera views", () => {
  beforeEach(() => localStorage.clear());

  it("keys a zoomed lens apart", () => {
    expect(KioskCourt.cameraViewKey("dev-1", 1)).toBe("dev-1");
    expect(KioskCourt.cameraViewKey("dev-1", 2)).toBe("dev-1@2.00x");
  });

  it("falls back to the original court only for an unzoomed lens without its own", () => {
    const placed = [0, 1, 2, 3].map((i) => ({ name: `p${i}`, x: i, y: i }));
    localStorage.setItem(KioskCourt.cornersStorageKey, JSON.stringify({ width: 1920, height: 1080, placed }));
    const lens = { TAG: "CameraView", _0: "dev-1" };
    const zoomed = { TAG: "CameraView", _0: "dev-1@2.00x" };
    expect(KioskCourt.storedFrameSize(lens)).toEqual([1920, 1080]);
    expect(KioskCourt.storedFrameSize(zoomed)).toBeUndefined();
    KioskCourt.storePlaced(lens, 3840, 2160, placed);
    expect(KioskCourt.storedFrameSize(lens)).toEqual([3840, 2160]);
    expect(KioskCourt.storedFrameSize({ TAG: "CameraView", _0: "" })).toEqual([1920, 1080]);
  });

  it("keeps a built-in camera's court for the page's life only, forgotten when the device moves", () => {
    const placed = [0, 1, 2, 3].map((i) => ({ name: `p${i}`, x: i, y: i }));
    localStorage.setItem(KioskCourt.cornersStorageKey, JSON.stringify({ width: 1920, height: 1080, placed }));
    const phone = { TAG: "DeviceView", _0: "wide" };
    expect(KioskCourt.storedFrameSize(phone)).toBeUndefined(); // no saved court is restored
    KioskCourt.storePlaced(phone, 1920, 1080, placed);
    expect(KioskCourt.storedFrameSize(phone)).toEqual([1920, 1080]);
    expect(Object.keys(localStorage).some((k) => k.includes(":device:"))).toBe(false);
    KioskCourt.forgetDeviceCourts();
    expect(KioskCourt.storedFrameSize(phone)).toBeUndefined();
    // A USB camera's court is untouched.
    expect(KioskCourt.storedFrameSize({ TAG: "CameraView", _0: "" })).toEqual([1920, 1080]);
  });
});
