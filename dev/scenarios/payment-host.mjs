import { resetWorld, worldMocks } from "./_payments-world.mjs";

// The organizer's side. You are Aki, hosting Sunday Open Play (¥1,500,
// collected to your Stripe account). Open /events/Event_sunday-open-play:
// every chip carries a payment mark —
//   Lena, Rina, Emma, Jun  card on file (grey)      menu: Charge payment
//   Takeshi                charged (green)          menu: Refund payment
//   Noah                   declined (red)           menu: Retry charge
//   Saki                   waiting on her (amber)   menu: "Waiting for the player…"
//   Ken                    a legacy hold (grey)     menu: Capture payment
// "Charge all payments" charges the saved cards and the hold one at a time
// in join order and lists what the banks refused, under each player's name:
// Rina's issuer asks for her (she turns amber), Emma's card is declined and
// Jun's Diners is not accepted by your account (both turn red). Lena and
// Ken are charged. Retry charge on Noah succeeds; Refund on Takeshi refunds.
// Everything is kept until you activate the scenario again.
export default {
  description:
    "You host Sunday Open Play (/events/Event_sunday-open-play) with a player in every payment state: charge, retry, capture, refund one at a time, or Charge all and read the banks' answers under each name.",
  start: "/events/Event_sunday-open-play",
  reset: () => resetWorld("host"),
  mocks: worldMocks("host"),
};
