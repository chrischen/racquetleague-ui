import { duprWorld } from "./_dupr-world.mjs";

// You (Mika) have DUPR linked: 3.62 doubles (reliable), 3.41 singles
// (provisional), as test player 8K5K5Q. Open:
// - /settings/profile: the linked card, last synced two hours ago, with
//   Disconnect; the level picker gives way to your DUPR rating.
// - /events/Event_dupr-ladder: Aki's DUPR event; joining goes straight
//   through.
// Disconnecting and joining last until you activate the scenario again.
const world = duprWorld({ linked: true });

export default {
  description:
    "DUPR linked (8K5K5Q, 3.62 doubles): settings shows the link and rating, and Aki's DUPR event (/events/Event_dupr-ladder) lets you join.",
  pages: [
    { label: "Your DUPR link and rating in settings", path: "/settings/profile" },
    { label: "Join Aki's DUPR event", path: "/events/Event_dupr-ladder" },
    { label: "Join Aki's DUPR+ event: asks for DUPR+", path: "/events/Event_dupr-plus-showcase" },
  ],
  mocks: world.mocks,
  reset: world.reset,
};
