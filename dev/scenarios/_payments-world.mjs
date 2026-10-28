// Shared world for the payment scenarios (payment-declined.mjs,
// payment-confirm.mjs, payment-host.mjs, payment-card-refused.mjs,
// payment-card-accepted.mjs). Not a scenario itself (leading underscore);
// editing it needs a dev server restart.
//
// Aki Tanaka hosts Sunday Open Play next Sunday at Shibaura, ¥1,500 a head,
// collected to his Stripe account (Event.chargesEnabled). It is a Japanese
// account JCB has not approved, so it cannot be charged on JCB, Diners Club,
// Discover or UnionPay cards (Event.blockedCardBrands): a card of one of those
// does not hold a spot, whether it is the card on file or one typed into the
// card form. Every player has a card on file; what Aki's charges did to each
// of them is the point:
//
//   status 5  card on file, not charged yet        grey ¥
//   status 1  charged                              green ¥
//   status 3  declined by the bank                 red ¥    (organizer: Retry charge)
//   status 6  the issuer wants the player (3-D     amber ¥  (organizer: waits;
//             Secure)                                        player: Confirm payment)
//   status 0  a hold from the old flow             grey ¥   (organizer: Capture payment)
//
// The player scenarios make you Mika: with your own payment in one of those
// states (declined, waiting on 3-D Secure), or with a request waiting on a
// card and a card on file Aki's account refuses (a Diners Club card) or takes
// (a Visa). The host scenario makes you Aki. The mutations answer the way the
// server does: charges, refunds and saved cards change the world, which is
// kept in memory until the scenario is activated again (like merge-events),
// so the page refreshes into the new state.
//
// Two steps run in Stripe.js, in the browser, and need a real intent behind
// them: saving a card (the card form) and the 3-D Secure step. With a Stripe
// *test* secret key in the dev server's environment (STRIPE_SECRET_KEY,
// sk_test_…) the world makes those intents on Stripe test mode, so the form
// takes 4242 4242 4242 4242 and the challenge shows Stripe's test dialog.
// Without one, the mock records the outcome as if the step had succeeded.
import { cast, me, tokyoAt } from "./_invites-world.mjs";
import { emptyConnection, signedInViewer } from "./_shared.mjs";

// --- Stripe test mode --------------------------------------------------------

const stripeTestKey = (process.env.STRIPE_SECRET_KEY ?? "").startsWith("sk_test_")
  ? process.env.STRIPE_SECRET_KEY
  : null;

async function stripeRequest(method, path, params) {
  const res = await fetch(`https://api.stripe.com/v1/${path}`, {
    method,
    headers: {
      authorization: `Basic ${Buffer.from(`${stripeTestKey}:`).toString("base64")}`,
      ...(params ? { "content-type": "application/x-www-form-urlencoded" } : {}),
    },
    body: params ? new URLSearchParams(params) : undefined,
  });
  const json = await res.json();
  if (!res.ok) throw new Error(json.error?.message ?? `Stripe answered ${res.status}`);
  return json;
}

// A SetupIntent as the server makes one: off-session usage with 3-D Secure
// asked for outright. `paymentMethod` attaches a card up front for the
// re-authentication step, where the player confirms without re-entering it.
const createSetupIntent = (metadata, { paymentMethod } = {}) =>
  stripeRequest("POST", "setup_intents", {
    usage: "off_session",
    "payment_method_types[]": "card",
    "payment_method_options[card][request_three_d_secure]": "any",
    ...(paymentMethod ? { payment_method: paymentMethod } : {}),
    ...Object.fromEntries(Object.entries(metadata).map(([k, v]) => [`metadata[${k}]`, v])),
  });

const retrieveSetupIntent = (id) => stripeRequest("GET", `setup_intents/${id}`);
const retrievePaymentMethod = (id) => stripeRequest("GET", `payment_methods/${id}`);

const HOUR = 60 * 60 * 1000;
const DAY = 24 * HOUR;
const SUNDAY = 0;
const daysUntil = (weekday) => ((weekday - new Date(Date.now() + 9 * HOUR).getUTCDay() + 6) % 7) + 1;

export const CARD_ON_FILE = 5;
export const CHARGED = 1;
export const REFUNDED = 2;
export const DECLINED = 3;
export const NEEDS_AUTHENTICATION = 6;
export const HOLD = 0;

export const sunday = { key: "sunday-open-play", title: "Sunday Open Play" };
const EVENT_ID = `Event_${sunday.key}`;
const PRICE = 1500;

const host = cast.aki;
const directory = Object.fromEntries([me, ...Object.values(cast)].map((p) => [p.id, p]));

// What Aki's account cannot be charged on (Payment.Domain.CardBrands on the
// server: Japan, no jcb_payments).
const BLOCKED_BRANDS = ["jcb", "diners", "discover", "unionpay"];
const refusalCode = (brand) => `CARD_BRAND_NOT_ACCEPTED:${brand}`;
const VISA = { brand: "visa", last4: "4242", expMonth: 12, expYear: 2031 };
const DINERS = { brand: "diners", last4: "0004", expMonth: 12, expYear: 2031 };

// --- The world ---------------------------------------------------------------

// Payment.chargeable as the server computes it: a saved card, a declined
// charge (the card is still on file) or a hold may be charged or captured.
const chargeable = (status) => status === CARD_ON_FILE || status === DECLINED || status === HOLD;

let nextPaymentNo = 1;
function payment(status) {
  return {
    id: `Payment_sunday_${nextPaymentNo++}`,
    status,
    amount: PRICE,
    currency: "jpy",
    chargeable: chargeable(status),
    stripePaymentIntentId: status === CARD_ON_FILE ? null : `pi_mock_${status}`,
  };
}

// A charge, refusal or refund moves the same Payment row, as on the server:
// the id stays, so the page's record updates in place from the mutation's
// answer. Only a newly saved card is a new row (setupRsvpPaymentMethod).
function setStatus(r, status) {
  r.payment = {
    ...r.payment,
    status,
    chargeable: chargeable(status),
    stripePaymentIntentId: status === CARD_ON_FILE ? null : `pi_mock_${status}`,
  };
  return r.payment;
}

// listType 0 holds a spot; 1 is a request waiting (here, on a card).
function rsvp(user, status, { joinedDaysAgo = 2, listType = 0 } = {}) {
  return {
    id: `Rsvp_${sunday.key}_${user.id}`,
    user,
    listType,
    joinTime: Date.now() - joinedDaysAgo * DAY,
    payment: status == null ? null : payment(status),
  };
}

// What happens when Aki charges each player: the bank's answer. Anyone not
// listed is charged fine. `authenticate` is what the issuer answers off
// session; `decline` a card that is refused, with Stripe's reason.
const banks = {
  [cast.rina.id]: { authenticate: true },
  [cast.emma.id]: { decline: "Your card was declined (generic_decline)" },
  [cast.jun.id]: {
    decline: "Your card is not supported. Please use a Visa, MasterCard, or American Express card (card_not_supported)",
  },
};

// variant: "player-declined" | "player-confirm" | "player-card-refused" |
// "player-card-accepted" | "host"
let world = null;

export function resetWorld(variant) {
  nextPaymentNo = 1;
  const viewer = variant === "host" ? host : me;
  const others = [
    rsvp(host, null, { joinedDaysAgo: 9 }),
    rsvp(cast.lena, CARD_ON_FILE, { joinedDaysAgo: 8 }),
    rsvp(cast.takeshi, CHARGED, { joinedDaysAgo: 7 }),
    rsvp(cast.noah, DECLINED, { joinedDaysAgo: 6 }),
    rsvp(cast.saki, NEEDS_AUTHENTICATION, { joinedDaysAgo: 5 }),
    rsvp(cast.ken, HOLD, { joinedDaysAgo: 4 }),
    rsvp(cast.rina, CARD_ON_FILE, { joinedDaysAgo: 3 }),
    rsvp(cast.emma, CARD_ON_FILE, { joinedDaysAgo: 3 }),
    rsvp(cast.jun, CARD_ON_FILE, { joinedDaysAgo: 2 }),
  ];
  const waitingOnCard = { joinedDaysAgo: 0, listType: 1 };
  const mine =
    variant === "player-declined"
      ? [rsvp(me, DECLINED, { joinedDaysAgo: 1 })]
      : variant === "player-confirm"
        ? [rsvp(me, NEEDS_AUTHENTICATION, { joinedDaysAgo: 1 })]
        : variant === "player-card-refused" || variant === "player-card-accepted"
          ? [rsvp(me, null, waitingOnCard)]
          : [];
  // The viewer's card on file (Viewer.savedCard); saving a card replaces it.
  const cardOnFile = variant === "player-card-refused" ? DINERS : VISA;
  world = { variant, viewer, cardOnFile, rsvps: [...others, ...mine] };
  return world;
}

const ensure = (variant) => (world && world.variant === variant ? world : resetWorld(variant));

// --- Mocks -------------------------------------------------------------------

const connection = (nodes) => ({ ...emptyConnection, edges: nodes.map((node) => ({ cursor: node.id, node })) });

function sundayEvent(w) {
  return {
    id: EVENT_ID,
    title: sunday.title,
    details: "Open play, rotating partners, games to 11. Balls provided. ¥1,500 collected after the session.",
    startDate: tokyoAt(daysUntil(SUNDAY), 10),
    endDate: tokyoAt(daysUntil(SUNDAY), 12),
    timezone: "Asia/Tokyo",
    maxRsvps: 12,
    price: PRICE,
    // Aki's Stripe account collects, so charge actions are offered; it is a
    // Japanese account JCB has not approved.
    chargesEnabled: true,
    blockedCardBrands: BLOCKED_BRANDS,
    listed: true,
    deleted: null,
    shadow: false,
    externalUrl: null,
    minRating: null,
    cancelDeadline: null,
    viewerIsAdmin: w.viewer.id === host.id,
    viewerIsBanned: false,
    smartRsvpThreshold: null,
    club: null,
    activity: { id: "Activity_pickleball", name: "Pickleball", slug: "pickleball" },
    tags: ["rec"],
    owner: { id: host.id },
    location: {
      id: "Location_shibaura",
      name: "Shibaura Sports Court",
      details: "Indoor, 4 courts on B1. Bring indoor shoes.",
      address: "3-2-1 Shibaura, Minato-ku, Tokyo",
      links: [],
      coords: { lat: 35.641, lng: 139.748 },
    },
    rsvps: connection(
      w.rsvps.map((r) => ({
        id: r.id,
        listType: r.listType,
        joinTime: r.joinTime,
        message: null,
        user: { id: r.user.id },
        payment: r.payment,
        rating: { id: `Rating_${r.user.id}_sunday`, mu: 22, sigma: 4, ordinal: 10 },
      })),
    ),
  };
}

const byPaymentId = (w, paymentId) => w.rsvps.find((r) => r.payment?.id === paymentId);
const byRsvpId = (w, rsvpId) => w.rsvps.find((r) => r.id === rsvpId);
const viewerRsvp = (w) => w.rsvps.find((r) => r.user.id === w.viewer.id);
const requireAdmin = (w) => (w.viewer.id === host.id ? null : [{ message: "Only event admins can do that" }]);

// The organizer's charge of one saved card (or capture of a hold), as the
// bank answers it: charged, refused pending the player (6) or declined (3).
function charge(r) {
  const bank = banks[r.user.id] ?? {};
  if (bank.authenticate) {
    setStatus(r, NEEDS_AUTHENTICATION);
    return {
      error: `The card issuer asks the player to authenticate this payment (3-D Secure); they can complete it from the event page.`,
    };
  }
  if (bank.decline) {
    setStatus(r, DECLINED);
    return { error: `Stripe error: ${bank.decline}` };
  }
  setStatus(r, CHARGED);
  return { error: null };
}

/** Builds a scenario's mocks for one variant; the world is created on first use. */
export function worldMocks(variant) {
  const w = () => ensure(variant);
  return {
    Query: {
      viewer: {},
      event: (_source, args) => (args.id === EVENT_ID ? sundayEvent(w()) : null),
      user: (_source, args) => (directory[args.id] ? { id: args.id } : null),
    },
    Viewer: () =>
      signedInViewer({
        userId: w().viewer.id,
        // Everyone in this world has a card on file: a Visa, or a Diners Club
        // card in payment-card-refused.
        savedCard: w().cardOnFile,
      }),
    User: (source) =>
      directory[source.id]
        ? { ...directory[source.id], stripeAccountId: source.id === host.id ? "acct_mock" : null, stripeChargesEnabled: source.id === host.id }
        : {},
    Mutation: {
      // --- The player's side ---------------------------------------------
      // Saving a different card supersedes the old payment. With a Stripe
      // test key the card form opens on a real SetupIntent and the confirm
      // below records it; without one the mock records the card as saved at
      // once (the server's "setup Stripe had already completed" answer, no
      // client secret) and the page refreshes into the card-on-file state.
      setupRsvpPaymentMethod: async (_source, args) => {
        const r = byRsvpId(w(), args.rsvpId);
        if (!r) return { errors: [{ message: "RSVP not found" }], payment: null, clientSecret: null, connectedAccountId: null };
        if (stripeTestKey) {
          try {
            const intent = await createSetupIntent({ rsvpId: r.id, scenario: w().variant });
            r.pendingSetup = { id: intent.id, payment: payment(4) };
            return { errors: null, payment: r.pendingSetup.payment, clientSecret: intent.client_secret, connectedAccountId: null };
          } catch (e) {
            return { errors: [{ message: `Stripe error: ${e.message}` }], payment: null, clientSecret: null, connectedAccountId: null };
          }
        }
        // Without Stripe the "saved" card is a Visa, a brand Aki takes.
        r.payment = payment(CARD_ON_FILE);
        r.listType = 0;
        w().cardOnFile = VISA;
        return { errors: null, payment: r.payment, clientSecret: null, connectedAccountId: null };
      },
      // After Stripe.js confirmed the card form's SetupIntent: the new card
      // becomes the RSVP's payment, superseding the old row, and the card on
      // file. A brand Aki's account cannot take is refused the way the server
      // refuses it: nothing kept, and the next "Save card" starts afresh.
      confirmRsvpPaymentMethod: async (_source, args) => {
        const r = byRsvpId(w(), args.rsvpId);
        const none = { rsvp: null, clientSecret: null, connectedAccountId: null };
        if (!r || r.pendingSetup?.id !== args.setupIntentId) {
          return { errors: [{ message: "Setup intent ID does not match" }], ...none };
        }
        let card = VISA;
        if (stripeTestKey) {
          const intent = await retrieveSetupIntent(args.setupIntentId);
          if (intent.status !== "succeeded") {
            return { errors: [{ message: `Card has not been saved: ${intent.status}` }], ...none };
          }
          const method = await retrievePaymentMethod(intent.payment_method);
          card = {
            brand: method.card.brand,
            last4: method.card.last4,
            expMonth: method.card.exp_month,
            expYear: method.card.exp_year,
          };
        }
        if (BLOCKED_BRANDS.includes(card.brand)) {
          delete r.pendingSetup;
          return { errors: [{ message: refusalCode(card.brand) }], ...none };
        }
        r.payment = { ...r.pendingSetup.payment, status: CARD_ON_FILE, chargeable: true };
        r.listType = 0;
        w().cardOnFile = card;
        delete r.pendingSetup;
        return { errors: null, rsvp: { id: r.id, listType: 0, payment: r.payment }, clientSecret: null, connectedAccountId: null };
      },
      // "Join with saved card": the card on file holds the spot, unless it is
      // a brand Aki's account cannot take (the page does not offer it then;
      // this is the server's word on it).
      useSavedPaymentMethod: (_source, args) => {
        const r = byRsvpId(w(), args.rsvpId);
        const none = { rsvp: null, clientSecret: null, connectedAccountId: null };
        if (!r) return { errors: [{ message: "RSVP not found" }], ...none };
        if (BLOCKED_BRANDS.includes(w().cardOnFile.brand)) {
          return { errors: [{ message: refusalCode(w().cardOnFile.brand) }], ...none };
        }
        r.payment = payment(CARD_ON_FILE);
        r.listType = 0;
        return { errors: null, rsvp: { id: r.id, listType: 0, payment: r.payment }, clientSecret: null, connectedAccountId: null };
      },
      // The 3-D Secure step. The server hands out a SetupIntent re-authenticating
      // the card on file. With a Stripe test key that is a real one, carrying
      // Stripe's "3-D Secure 2 required" test card, so Confirm shows the test
      // challenge; without one the secret has no intent behind it and Stripe.js
      // refuses Confirm. A payment that no longer needs it is answered as the
      // server would.
      authenticateRsvpPayment: async (_source, args) => {
        const r = byRsvpId(w(), args.rsvpId);
        if (!r || r.user.id !== w().viewer.id) return { errors: [{ message: "Not your RSVP" }] };
        if (r.payment?.status === CHARGED) return { errors: [{ message: "Payment has already been charged" }] };
        if (r.payment?.status !== NEEDS_AUTHENTICATION) return { errors: [{ message: "Payment does not need authentication" }] };
        if (stripeTestKey) {
          try {
            // As the server decides from the intent on the row: one the
            // player passed is charged now (a reload after the challenge),
            // one still open is handed back, one they failed is replaced —
            // Stripe detaches its card, so it cannot be confirmed again.
            if (r.reauth) {
              const status = (await retrieveSetupIntent(r.reauth.id)).status;
              if (status === "succeeded") {
                delete r.reauth;
                setStatus(r, CHARGED);
                return { errors: null, step: null, clientSecret: null, connectedAccountId: null, payment: r.payment };
              }
              if (status !== "requires_confirmation" && status !== "requires_action") delete r.reauth;
            }
            if (!r.reauth) {
              const intent = await createSetupIntent(
                { rsvpId: r.id, paymentId: r.payment.id, scenario: w().variant },
                { paymentMethod: "pm_card_threeDSecure2Required" },
              );
              r.reauth = { id: intent.id, clientSecret: intent.client_secret };
            }
          } catch (e) {
            return { errors: [{ message: `Stripe error: ${e.message}` }] };
          }
          return { errors: null, step: "setup", clientSecret: r.reauth.clientSecret, connectedAccountId: null, payment: r.payment };
        }
        return { errors: null, step: "setup", clientSecret: "seti_mock_secret_mock", connectedAccountId: null, payment: r.payment };
      },
      // After the challenge: the card is authenticated, so the organizer's
      // charge goes through off-session and the payment is charged.
      confirmRsvpPaymentAuthentication: async (_source, args) => {
        const r = byRsvpId(w(), args.rsvpId);
        if (!r) return { errors: [{ message: "RSVP not found" }] };
        if (stripeTestKey && args.setupIntentId) {
          if (r.reauth?.id !== args.setupIntentId) return { errors: [{ message: "Setup intent ID does not match" }] };
          const intent = await retrieveSetupIntent(args.setupIntentId);
          if (intent.status !== "succeeded") return { errors: [{ message: `Card has not been authenticated: ${intent.status}` }] };
          delete r.reauth;
        }
        setStatus(r, CHARGED);
        return { errors: null, step: null, clientSecret: null, connectedAccountId: null, payment: r.payment };
      },
      leaveEvent: () => {
        const r = viewerRsvp(w());
        if (r) w().rsvps = w().rsvps.filter((x) => x !== r);
        return { errors: null, eventIds: r ? [r.id] : [] };
      },
      // A priced event holds a new join as a request until a card is on it
      // (listType 1), as the server's price gate does.
      joinEvent: () => {
        const existing = viewerRsvp(w());
        const r = existing ?? rsvp(w().viewer, null, { joinedDaysAgo: 0, listType: 1 });
        if (!existing) w().rsvps.push(r);
        return { errors: null, edge: { cursor: r.id, node: { id: r.id, listType: r.listType, joinTime: r.joinTime, user: { id: r.user.id }, rating: null, payment: r.payment } } };
      },
      // --- The organizer's side ------------------------------------------
      captureRsvpPayment: (_source, args) => {
        const errors = requireAdmin(w());
        if (errors) return { errors, payment: null };
        const r = byPaymentId(w(), args.paymentId);
        if (!r) return { errors: [{ message: "Payment not found" }], payment: null };
        if (r.payment.status === NEEDS_AUTHENTICATION) return { errors: [{ message: "Payment needs the player's authentication" }], payment: r.payment };
        if (!r.payment.chargeable) return { errors: [{ message: "Payment is not in a chargeable state" }], payment: r.payment };
        const { error } = charge(r);
        return { errors: error ? [{ message: error }] : null, payment: r.payment };
      },
      refundRsvpPayment: (_source, args) => {
        const errors = requireAdmin(w());
        if (errors) return { errors, payment: null };
        const r = byPaymentId(w(), args.paymentId);
        if (!r || r.payment.status !== CHARGED) return { errors: [{ message: "Payment must be captured before it can be refunded" }], payment: null };
        setStatus(r, REFUNDED);
        return { errors: null, payment: r.payment };
      },
      // Charge all: one card at a time in join order, saved cards and holds
      // only (a declined card or one waiting on its player is skipped), each
      // error under the player's name.
      captureEventRsvpPayments: () => {
        const errors = requireAdmin(w());
        if (errors) return { errors, payments: null };
        const touched = [];
        const messages = [];
        for (const r of [...w().rsvps].sort((a, b) => a.joinTime - b.joinTime)) {
          if (!r.payment || !(r.payment.status === CARD_ON_FILE || r.payment.status === HOLD)) continue;
          const { error } = charge(r);
          touched.push(r.payment);
          if (error) messages.push({ message: `${r.user.lineUsername}: ${error}` });
        }
        return { errors: messages.length ? messages : null, payments: touched };
      },
      deleteRsvpFromEvent: (_source, args) => {
        const r = w().rsvps.find((x) => x.user.id === args.userId);
        if (r) w().rsvps = w().rsvps.filter((x) => x !== r);
        return { errors: null, eventIds: r ? [r.id] : [] };
      },
      updateRsvpListType: (_source, { input }) => {
        const r = byRsvpId(w(), input.rsvpId ?? input.id);
        if (r) r.listType = input.listType;
        return { errors: null, rsvp: r && { id: r.id, listType: r.listType } };
      },
    },
  };
}
