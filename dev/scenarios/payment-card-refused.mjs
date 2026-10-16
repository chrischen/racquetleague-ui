import { resetWorld, worldMocks } from "./_payments-world.mjs";

// A card on file the organizer's account cannot take. You are Mika; your card
// on file is a Diners Club card, and Aki's account (Japanese, not approved by
// JCB) cannot be charged on Diners. You have asked to join Sunday Open Play
// (¥1,500) and the request waits on a card. Open
// /events/Event_sunday-open-play: the footer explains that your saved card
// can't be used here and offers "Save a different card" instead of "Join with
// saved card"; the card form names the brands Aki can't take.
//
// With a Stripe test key in the dev server's environment the form is real:
// 4242 4242 4242 4242 holds the spot; a Diners card (3056 9300 0902 0004) is
// refused under the buttons, and nothing of it is kept. Without a key the
// form is skipped and a Visa is recorded. Withdraw request, then Claim spot,
// to see the form open straight after joining.
export default {
  description:
    "Your card on file is Diners Club and Aki's account can't take it: on Sunday Open Play your request waits on a card, with no one-click join; Save a different card opens the form, which names the brands Aki can't take.",
  start: "/events/Event_sunday-open-play",
  reset: () => resetWorld("player-card-refused"),
  mocks: worldMocks("player-card-refused"),
};
