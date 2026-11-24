import { describe, expect, it } from "vitest";
import * as KioskLocale from "../../src/lib/kiosk/KioskLocale.re.mjs";

// pick(device languages, most preferred first): the first the kiosk is
// translated into, else English.
describe("KioskLocale.pick", () => {
  it("takes the first language it has, by its language alone", () => {
    expect(KioskLocale.pick(["ja-JP", "en-US"])).toBe("ja");
    expect(KioskLocale.pick(["de-DE", "ko-KR", "ja-JP"])).toBe("ko");
    expect(KioskLocale.pick(["vi_VN"])).toBe("vi");
    expect(KioskLocale.pick(["th"])).toBe("th");
  });

  it("is English when none of them is translated, or none is given", () => {
    expect(KioskLocale.pick(["de-DE", "fr-FR"])).toBe("en");
    expect(KioskLocale.pick([])).toBe("en");
    expect(KioskLocale.pick(["en-GB", "ja-JP"])).toBe("en");
  });

  it("reads Chinese by its script, else by where it is written", () => {
    expect(KioskLocale.pick(["zh-Hant-TW"])).toBe("zh-TW");
    expect(KioskLocale.pick(["zh-Hant-HK"])).toBe("zh-TW");
    expect(KioskLocale.pick(["zh-HK"])).toBe("zh-TW");
    expect(KioskLocale.pick(["zh-TW"])).toBe("zh-TW");
    expect(KioskLocale.pick(["zh-Hans-CN"])).toBe("zh-CN");
    expect(KioskLocale.pick(["zh-Hans-SG"])).toBe("zh-CN");
    expect(KioskLocale.pick(["zh"])).toBe("zh-CN");
  });
});
