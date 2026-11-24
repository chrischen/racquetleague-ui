// The kiosk's languages as the apps' bundle speaks them (src/entry/kiosk-app.tsx,
// TauriHost's language setting): one locale's messages from the kiosk entries'
// catalogs (lingui.kiosk-app.config.ts), with English under them so a message
// the locale lacks reads in English, never as its id. Each locale is its own
// chunk, loaded when it is first spoken.
import { i18n, type Messages } from "@lingui/core";

const catalogs = import.meta.glob<{ messages: Messages }>([
  "../../locales/src/components/pages/KioskAppPage.re/*.ts",
  "../../locales/src/components/organisms/Kiosk.re/*.ts",
  "../../locales/src/components/organisms/KioskCourtCalib.re/*.ts",
]);

// One locale's messages from every kiosk catalog.
const messagesOf = async (locale: string): Promise<Messages> => {
  const loads = Object.entries(catalogs)
    .filter(([path]) => path.endsWith(`/${locale}.ts`))
    .map(([, load]) => load());
  return Object.assign({}, ...(await Promise.all(loads)).map((catalog) => catalog.messages));
};

// The kiosk speaking `locale` (i18n's "change" tells the page to re-render);
// Han characters take the locale's glyphs (Japanese vs Chinese forms).
export const activate = async (locale: string): Promise<void> => {
  const [english, own] = await Promise.all([messagesOf("en"), locale === "en" ? {} : messagesOf(locale)]);
  i18n.loadAndActivate({ locale, messages: { ...english, ...own } });
  document.documentElement.lang = locale;
};
