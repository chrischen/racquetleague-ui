import { resetWorld, worldMocks } from "./_payments-world.mjs";

// The player whose card was declined. You are Mika, on Aki's Sunday Open
// Play (¥1,500); Aki charged your saved card and the bank declined it. Open
// /events/Event_sunday-open-play: the footer says "Your card was declined"
// and offers "Save a different card" — you keep your spot meanwhile. The
// other players' chips show every payment state (see _payments-world.mjs).
//
// "Save a different card" would open Stripe's card form on the server; the
// mock records the card as saved instead and the page refreshes into the
// ordinary joined state (grey ¥ on your chip). Activate the scenario again
// to start over.
export default {
  description:
    "Aki's charge of your saved card was declined: on Sunday Open Play (/events/Event_sunday-open-play) the footer says so and offers Save a different card. Saving skips Stripe and puts a card on file.",
  start: "/events/Event_sunday-open-play",
  reset: () => resetWorld("player-declined"),
  mocks: worldMocks("player-declined"),
};
