import { duprWorld } from "./_dupr-world.mjs";

// You (Mika) haven't linked DUPR. Open:
// - /settings/profile: the DUPR card offers "Log in with DUPR", which opens
//   the stand-in DUPR login (/__dev/dupr-sso). Pick a test player to link;
//   Aki's DUPR id answers DUPR_ALREADY_LINKED, and "Send something
//   unreadable" shows the copy for a message the app can't read.
// - /events/Event_dupr-ladder: Aki's DUPR event. Joining opens "This is a
//   DUPR event" with the same card; once you link, the join goes ahead.
// Your link and join last until you activate the scenario again.
const world = duprWorld({ linked: false });

export default {
  description:
    "DUPR not linked: settings offers Log in with DUPR (a stand-in login), and joining Aki's DUPR event (/events/Event_dupr-ladder) asks you to link first.",
  pages: [
    { label: "Link DUPR from settings", path: "/settings/profile" },
    { label: "Join Aki's DUPR event: asks you to link first", path: "/events/Event_dupr-ladder" },
    { label: "Aki's DUPR+ event: link first, then asks for DUPR+", path: "/events/Event_dupr-plus-showcase" },
  ],
  mocks: world.mocks,
  reset: world.reset,
};
