// The website's Lingui config limited to the kiosk's entries: refreshes the
// catalogs the apps' bundle loads (src/entry/kiosk-app.tsx), in every locale,
// without touching any other page's. The apps' UI build runs it (tails
// apps/kiosk/scripts/ui.sh), so a new string is never shown as its id; a new
// string reads in English until it is translated (fallbackLocales):
//   npx lingui extract-experimental --config lingui.kiosk-app.config.ts
//   npx lingui compile --config lingui.kiosk-app.config.ts
//   node scripts/translate-kiosk.mjs            (Claude: the empty ones)
import type { LinguiConfig } from "@lingui/conf";
import config from "./lingui.config";

const kiosk: LinguiConfig = {
  ...config,
  experimental: {
    ...config.experimental,
    extractor: {
      ...config.experimental!.extractor!,
      entries: [
        "<rootDir>/src/components/pages/KioskPage.re.mjs",
        "<rootDir>/src/components/pages/KioskAppPage.re.mjs",
        "<rootDir>/src/components/organisms/Kiosk.re.mjs",
        "<rootDir>/src/components/organisms/KioskCourtCalib.re.mjs",
      ],
    },
  },
};

export default kiosk;
