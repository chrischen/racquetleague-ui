import { resetWorld, worldMocks } from "./_payments-world.mjs";

// A card on file the organizer's account takes. You are Mika; your card on
// file is a Visa, which Aki's account can be charged on (it refuses only JCB,
// Diners Club, Discover and UnionPay). You have asked to join Sunday Open Play
// (¥1,500) and the request waits on a card. Open
// /events/Event_sunday-open-play: the footer shows your card on file with
// "Join with saved card", which holds your spot in one click (grey ¥ on your
// chip, "You're in"); "Use a different card" opens the card form instead.
export default {
  description:
    "Your Visa on file is a card Aki's account takes: on Sunday Open Play your request waits on a card, and Join with saved card holds your spot in one click.",
  start: "/events/Event_sunday-open-play",
  reset: () => resetWorld("player-card-accepted"),
  mocks: worldMocks("player-card-accepted"),
};
