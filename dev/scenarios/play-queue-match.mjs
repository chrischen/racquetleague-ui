import { cast } from "./_invites-world.mjs";
import { playQueueWorld, VENUE_ID } from "./_play-queue-world.mjs";

// A venue's play queue where joining alone forms an event at once. See
// _play-queue-world.mjs for how it answers, and play-queue for a queue where
// you wait.
//
// The queue uses the production settings: a match is held until six who can
// play together are waiting, or a ticket has waited four hours. Five wait
// for tomorrow evening, nobody for long: Lena, Haruto, Yui and Daniel for
// any game, and Sora for mixed only. You are the sixth:
//   - Competitive > Tomorrow > Evening (5 players, the hottest card) > Join:
//     Lena, waiting longest, hosts and takes the three nearest her level,
//     Daniel, Haruto and you. Two of each, so the event is "Play Queue ·
//     Mixed", tomorrow 18:00 to 20:00. Yui and Sora keep waiting.
//   - Any other time: nobody else has it, and you wait.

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
    "The Matchmaking page on Shibaura Sports Court's play queue, one player short of a match: five wait for tomorrow evening, held until there are six to choose from. Tick Tomorrow > Evening and join, and you're matched at once onto a new event at 18:00 tomorrow.",
  start: `/e/pickleball/matchmaking?venue=${VENUE_ID}`,
  pages: [
    { label: "Matchmaking, on the venue's queues", path: `/e/pickleball/matchmaking?venue=${VENUE_ID}` },
    { label: "Matchmaking, on the Tokyo queue (any venue)", path: "/e/pickleball/matchmaking?venue=tokyo" },
    { label: "The venue's page, with its link to matchmaking", path: `/locations/${VENUE_ID}` },
  ],
  reset: world.reset,
  mocks: world.mocks,
};
