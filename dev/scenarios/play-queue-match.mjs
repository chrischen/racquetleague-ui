import { SLUG } from "./_club-notify-world.mjs";
import { cast } from "./_invites-world.mjs";
import { playQueueWorld } from "./_play-queue-world.mjs";

// A club's play queue where joining alone forms an event at once. See
// _play-queue-world.mjs for how it answers, and play-queue for a queue where
// you wait.
//
// The queue uses the production settings: a match is held until six who can
// play together are waiting, or a ticket has waited four hours. Five wait,
// nobody for long and all for any time: Lena, Haruto, Yui and Daniel for any
// game, and Sora for mixed only. You are the sixth:
//   - Competitive > Anytime > Join: Lena, waiting longest, hosts and takes
//     the three nearest her level, Daniel, Haruto and you. Two of each, so
//     the event is "Play Queue · Mixed"; nobody said a time, so it is dated
//     tomorrow, "Date to be confirmed". Yui and Sora keep waiting.
//   - Say a time instead (Tomorrow > Morning, say): the same four, and the
//     event is at that time, tomorrow 9:00 to 11:00.

const world = playQueueWorld({
  minPlayers: 6,
  maxWaitMinutes: 240,
  waiting: [
    { players: [cast.lena], minutes: 70 },
    { players: [cast.haruto], minutes: 55 },
    { players: [cast.yui], dupr: true, minutes: 45 },
    { players: [cast.daniel], minutes: 30 },
    { players: [cast.sora], categories: ["mixed"], minutes: 15 },
  ],
});

export default {
  description:
    "Shibaura Pickleball Club's page with its play queue one player short of a match: five wait for any time, held until there are six to choose from. Join for Anytime and you're matched at once onto a new event dated tomorrow, date to be confirmed; say a time and the event is at that time.",
  start: `/clubs/${SLUG}`,
  pages: [{ label: "The club's page, with its play queue", path: `/clubs/${SLUG}` }],
  reset: world.reset,
  mocks: world.mocks,
};
