// The apps' bundle (dinkhunt apps/kiosk loads it in a Tauri web view): the
// kiosk alone, outside the website's router, server and relay. English for
// now; the catalogs are the same ones Storybook loads.
import * as React from "react";
import { createRoot } from "react-dom/client";
import { i18n, type Messages } from "@lingui/core";
import { make as KioskAppPage } from "../components/pages/KioskAppPage.gen";
import "../global/static.css";

const catalogs = import.meta.glob<{ messages: Messages }>("../locales/src/**/en.ts", { eager: true });
i18n.loadAndActivate({
  locale: "en",
  messages: Object.assign({}, ...Object.values(catalogs).map((c) => c.messages)),
});

createRoot(document.getElementById("root")!).render(
  <React.StrictMode>
    <KioskAppPage />
  </React.StrictMode>,
);
