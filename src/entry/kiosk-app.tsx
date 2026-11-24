// The apps' bundle (tails apps/kiosk loads it in a Tauri web view): the
// kiosk alone, outside the website's router, server and relay, in its
// language (KioskLocale: the user's choice in Settings, else the first of the
// device's languages the kiosk is translated into, else English).
import * as React from "react";
import { createRoot } from "react-dom/client";
import { i18n } from "@lingui/core";
import { make as KioskAppPage } from "../components/pages/KioskAppPage.gen";
import { chosen, resolve } from "../lib/kiosk/KioskLocale.gen";
import { languages } from "../lib/kiosk/TauriHost.gen";
import { activate } from "../lib/kiosk/kioskLanguage";
import "../global/static.css";

// The page, re-rendered whole when the language changes (Settings → Language):
// its messages are read as it renders, so it speaks the new one at once, in
// whatever state it is.
const App = () => {
  const [, setLocale] = React.useState(i18n.locale);
  React.useEffect(() => i18n.on("change", () => setLocale(i18n.locale)), []);
  return <KioskAppPage />;
};

const start = async () => {
  const preferred = await languages().catch(() => [...navigator.languages]);
  await activate(resolve(chosen(), preferred));
  createRoot(document.getElementById("root")!).render(
    <React.StrictMode>
      <App />
    </React.StrictMode>,
  );
};

start();
