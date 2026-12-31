import { duprWorld } from "./_dupr-world.mjs";

// You (Mika) have DUPR linked, but the link's token is gone: DUPR refused its
// renewal, and the daily job dropped the pair while keeping the link and its
// rating. Open:
// - /settings/profile: the card says "Reconnect needed" and offers Reconnect
//   DUPR beside Disconnect; reconnecting (the stand-in login) puts it right.
// - /events/Event_dupr-ladder: joining is refused with
//   DUPR_RECONNECT_REQUIRED, and the dialog reconnects in place.
// Reconnecting lasts until you activate the scenario again.
const world = duprWorld({ linked: true, expired: true });

export default {
  description:
    "DUPR linked but its token is gone: settings asks you to reconnect, and Aki's DUPR event (/events/Event_dupr-ladder) refuses the join until you do.",
  pages: [
    { label: "Reconnect needed, in settings", path: "/settings/profile" },
    { label: "Join Aki's DUPR event: asks you to reconnect", path: "/events/Event_dupr-ladder" },
  ],
  mocks: world.mocks,
  reset: world.reset,
};
