import { resetWorld, worldMocks } from "./_payments-world.mjs";

// The player whose bank wants to hear from them. You are Mika, on Aki's
// Sunday Open Play (¥1,500); Aki charged your saved card off-session and the
// issuer answered authentication_required (3-D Secure). Open
// /events/Event_sunday-open-play: the footer says your card issuer needs you
// to confirm the payment, with "Confirm payment" and "Use a different card".
//
// "Confirm payment" opens the modal with the setup step (re-authenticating
// the card on file). There is no Stripe intent behind the mock's secret, so
// pressing Confirm shows Stripe.js's error under the buttons — the modal and
// its error state, not the bank challenge. "Use a different card" records a
// new card without Stripe and the footer returns to the joined state.
export default {
  description:
    "Your bank wants you to confirm Aki's charge (3-D Secure): on Sunday Open Play (/events/Event_sunday-open-play) the footer offers Confirm payment, which opens the modal, and Use a different card.",
  start: "/events/Event_sunday-open-play",
  reset: () => resetWorld("player-confirm"),
  mocks: worldMocks("player-confirm"),
};
