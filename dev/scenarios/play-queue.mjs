import { cast } from "./_invites-world.mjs";
import { playQueueWorld, VENUE_ID } from "./_play-queue-world.mjs";

// A venue's play queues (the card on the venue's page). See
// _play-queue-world.mjs for how they answer, and play-queue-match for a queue
// that matches you the moment you join.
//
// The card is three steps: choose Competitive or Practice, say when you can
// play (Today and/or Tomorrow with a stretch of hours each, or Anytime) and
// who with, then join. When is the one hard rule: you are only matched with
// members whose time shares some of yours, and that shared time is the
// event's.
//
// Competitive. Waiting when you arrive: Aki and Jun as a party, for tomorrow
// 19:00 to 22:00; Emma for tomorrow 9:00 to 12:00; Yui for any time,
// preferring DUPR. The queue holds a match until six who can play together
// are waiting, or a ticket has waited 30 minutes (4 hours in production);
// Aki, Jun and Emma have waited longer, so each is matched as soon as any
// four that include them can play:
//   - Join for Anytime, or for Tomorrow > Evening: Aki, Jun, Yui and you are
//     four who share tomorrow evening, and you land on the new event, "Play
//     Queue", tomorrow 19:00 to 21:00. A real time: no "Date to be
//     confirmed".
//   - Join for Tomorrow > Morning: Emma, Yui and you are three. You wait: the
//     card shows "Searching for a match", your time, a running clock and
//     Leave queue.
//   - Add Rina to your party, then Tomorrow > Morning: four women, and the
//     event is "Play Queue · Women's", tomorrow 9:00 to 11:00.
//   - Join for Today only: nobody else said today, so you wait with Yui.
//   - Add Daniel: a man and a woman queue for mixed doubles, which the card
//     says under the party. You wait: nobody waiting makes two of each.
//   - "Prefer DUPR" with Lena in your party (no DUPR link):
//     PARTNER_DUPR_REQUIRED.
//
// Practice: unrated, an event from two players who can play at the same
// time. Haruto is waiting there for tomorrow 19:00 to 22:00:
//   - Join for Anytime or Tomorrow > Evening: you and Haruto get "Play Queue
//     · Practice" at once, tomorrow 19:00 to 21:00, and the card shows the
//     game, who is on it (2 of 4) and a link to its event, while you both
//     stay in the queue. About 20 seconds later Sora (any time) is added
//     (3 of 4); about 45 seconds in, Noah is, and the game is full: the card
//     says it is set.
//   - Join for Tomorrow > Morning instead: Haruto can't play then, so you
//     wait. Sora and then Noah (any time) go to Haruto's evening game, which
//     has waited longer; at about 70 seconds Ken arrives for tomorrow
//     morning and the two of you get a game of your own, 9:00 to 11:00.
//   - "Stop looking for players" takes you out of the queue, not off the
//     event.

const world = playQueueWorld({
  minPlayers: 6,
  maxWaitMinutes: 30,
  practice: [{ players: [cast.haruto], minutes: 8, windows: [{ day: 1, start: 19, end: 22 }] }],
  arrivals: [
    { afterSeconds: 20, players: [cast.sora] },
    { afterSeconds: 45, players: [cast.noah] },
    { afterSeconds: 70, players: [cast.ken], windows: [{ day: 1, start: 9, end: 12 }] },
  ],
  waiting: [
    { players: [cast.aki, cast.jun], minutes: 95, windows: [{ day: 1, start: 19, end: 22 }] },
    { players: [cast.emma], minutes: 40, windows: [{ day: 1, start: 9, end: 12 }] },
    { players: [cast.yui], dupr: true, minutes: 12 },
  ],
});

export default {
  description:
    "Shibaura Sports Court's page with its play queues, open to anyone signed in. Joining asks for no time by default (Anytime): you're matched with whoever is there, at their time if they have one. Competitive: Aki, Jun and Yui wait for tomorrow evening, Emma for tomorrow morning. Join for Anytime and you're matched onto an event at 19:00 tomorrow. Pick tomorrow morning instead and you wait with Emma; 'Play anytime instead' then matches you with the evening three, your place kept. Practice: Haruto waits for tomorrow evening, so joining gives the two of you an event at once, and two more players are added to it over the next 45 seconds. The day rows under the card count everyone in the queues and offer to join.",
  start: `/locations/${VENUE_ID}`,
  pages: [{ label: "The venue's page, with its play queues", path: `/locations/${VENUE_ID}` }],
  reset: world.reset,
  mocks: world.mocks,
};
