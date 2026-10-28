// The website's Lingui config, limited to the kiosk's entries and English:
// refreshes the catalogs the apps' bundle loads (src/entry/kiosk-app.tsx,
// English for now) without touching any other page's. The other locales pick
// up the kiosk's new strings with the website's usual full extract.
//   npx lingui extract-experimental --config lingui.kiosk-app.config.ts
//   npx lingui compile --config lingui.kiosk-app.config.ts
import type { LinguiConfig } from "@lingui/conf";
import config from "./lingui.config";

const kiosk: LinguiConfig = {
  ...config,
  locales: ["en"],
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
