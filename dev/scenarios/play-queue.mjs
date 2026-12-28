import { cast } from "./_invites-world.mjs";
import { playQueueWorld, VENUE_ID } from "./_play-queue-world.mjs";

// A venue's play queues (the card on the Matchmaking page). See
// _play-queue-world.mjs for how they answer, and play-queue-match for a queue
// that matches you the moment you join.
//
// The card is three steps: choose Competitive or Practice, say when you can
// play and who with, then join. When is a day of the week ahead (the strip
// of seven) and, on it, any of three times of day: Morning 9 to 12,
// Afternoon 13 to 17, Evening 18 to 22. Each is a large card to tick, showing
// how many of the queue's players have it and coloured by how busy it is
// (cool for one, hot for the week's busiest). Tick as many as you could play,
// on as many days: you get one game, with players who ticked the same time.
//
// Competitive. Waiting when you arrive: Aki and Jun as a party and Yui
// (preferring DUPR), for tomorrow evening; Emma for tomorrow morning; Lena
// and Daniel for the morning five days on, Daniel also for the evening
// before it. The queue holds a match until six who can play together are
// waiting, or a ticket has waited 30 minutes (4 hours in production); Aki,
// Jun and Emma have waited longer, so each is matched as soon as any four
// that include them can play:
//   - Tomorrow > Evening (the hottest card, 3 players): Aki, Jun, Yui and you
//     are four, and you land on the new event, "Play Queue", tomorrow 18:00
//     to 20:00.
//   - Tomorrow > Morning: Emma and you are two. You wait: the card shows
//     "Searching for a match", your times as chips, a running clock, Leave
//     queue, and under "Your times" the same picker. Tick Tomorrow > Evening
//     there too and you are matched with the evening three, your place kept.
//     Untick your only time and the card asks you to choose one.
//   - Add Rina to your party, then Tomorrow > Morning: three women, still
//     short of four, so you wait together.
//   - The fifth day on > Morning: Lena, Daniel and you are three, none of
//     you waiting long: you wait.
//   - Today: nobody has said today; a time of day already over is dimmed and
//     marked "Passed".
//   - Add Daniel: a man and a woman queue for mixed doubles, which the card
//     says under the party.
//   - "Prefer DUPR" with Lena in your party (no DUPR link):
//     PARTNER_DUPR_REQUIRED.
//
// Practice: unrated, an event from two players who can play at the same
// time. Haruto is waiting there for tomorrow evening:
//   - Tomorrow > Evening: you and Haruto get "Play Queue · Practice" at
//     once, tomorrow 18:00 to 20:00, and the card shows the game, who is on
//     it (2 of 4) and a link to its event, while you both stay in the queue.
//     About 20 seconds later Sora is added (3 of 4); about 45 seconds in,
//     Noah is, and the game is full: the card says it is set.
//   - Tomorrow > Morning instead: Haruto can't play then, so you wait. Sora
//     and then Noah go to Haruto's evening game; at about 70 seconds Ken
//     arrives for tomorrow morning and the two of you get a game of your own,
//     9:00 to 11:00.
//   - "Stop looking for players" takes you out of the queue, not off the
//     event.

const world = playQueueWorld({
  minPlayers: 6,
  maxWaitMinutes: 30,
  practice: [{ players: [cast.haruto], minutes: 8, windows: [{ day: 1, start: 18, end: 22 }] }],
  arrivals: [
    { afterSeconds: 20, players: [cast.sora] },
    { afterSeconds: 45, players: [cast.noah] },
    { afterSeconds: 70, players: [cast.ken], windows: [{ day: 1, start: 9, end: 12 }] },
  ],
  waiting: [
    { players: [cast.aki, cast.jun], minutes: 95, windows: [{ day: 1, start: 18, end: 22 }] },
    { players: [cast.emma], minutes: 40, windows: [{ day: 1, start: 9, end: 12 }] },
    { players: [cast.yui], dupr: true, minutes: 12, windows: [{ day: 1, start: 18, end: 22 }] },
    { players: [cast.lena], minutes: 6, windows: [{ day: 5, start: 9, end: 12 }] },
    {
      players: [cast.daniel],
      minutes: 4,
      windows: [
        { day: 4, start: 18, end: 22 },
        { day: 5, start: 9, end: 12 },
      ],
    },
  ],
});

export default {
  description:
    "The Matchmaking page (sidebar > Matchmaking): the Tokyo region's total, its venues by players waiting, and Shibaura Sports Court's play queues, open to anyone signed in. You queue for this venue at a time: a day of the week ahead, then Morning, Afternoon or Evening, as large cards showing how many players have each and coloured by how busy it is. Competitive: Aki, Jun and Yui wait for tomorrow evening, Emma for tomorrow morning, Lena and Daniel for later in the week. Tick Tomorrow > Evening and you're matched onto an event at 18:00 tomorrow. Tick tomorrow morning instead and you wait with Emma; adding the evening under 'Your times' then matches you, your place kept. Practice: Haruto waits for tomorrow evening, so joining then gives the two of you an event at once, and two more players are added to it over the next 45 seconds. The venue's own page links here, and its day rows count everyone in the queues.",
  start: `/e/pickleball/matchmaking?venue=${VENUE_ID}`,
  pages: [
    { label: "Matchmaking, on the venue's queues", path: `/e/pickleball/matchmaking?venue=${VENUE_ID}` },
    { label: "Matchmaking, on the Tokyo queue (any venue)", path: "/e/pickleball/matchmaking?venue=tokyo" },
    { label: "The venue's page, with its link to matchmaking", path: `/locations/${VENUE_ID}` },
  ],
  reset: world.reset,
  mocks: world.mocks,
};
