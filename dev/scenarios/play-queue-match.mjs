import { SLUG } from "./_club-notify-world.mjs";
import { cast } from "./_invites-world.mjs";
import { playQueueWorld } from "./_play-queue-world.mjs";

// A club's play queue where joining alone forms an event at once. See
// _play-queue-world.mjs for how it answers, and play-queue for a queue where
// you wait.
//
// The queue uses the production settings: a match is held until six who can
// play together are waiting, or a ticket has waited four hours. Nobody has
// waited long, and each group is one short: five women for women's doubles
// (Lena, Saki, Yui, Sora, Rina) and five for mixed (Emma, Yui, Haruto, Daniel,
// Ken). You are the sixth either way:
//   - Women's doubles: Lena, waiting longest, hosts and takes the three
//     nearest her level: you, Saki and Yui. Sora and Rina keep waiting.
//   - Mixed: Emma hosts with you, Daniel and Haruto. Yui and Ken keep waiting.
//   - Both ticked: Lena has waited longer than Emma, so it's women's doubles.
// You land on the new event, dated tomorrow, "Date to be confirmed". Open the
// queue again to see who is left; a second join then waits, with too few left
// to choose from.

const world = playQueueWorld({
  minPlayers: 6,
  maxWaitMinutes: 240,
  waiting: [
    { players: [cast.lena], categories: ["same"], minutes: 70 },
    { players: [cast.saki], categories: ["same"], minutes: 55 },
    { players: [cast.emma], categories: ["mixed"], minutes: 50 },
    { players: [cast.yui], categories: ["same", "mixed"], dupr: true, minutes: 45 },
    { players: [cast.sora], categories: ["same"], minutes: 30 },
    { players: [cast.haruto], categories: ["mixed"], minutes: 26 },
    { players: [cast.daniel], categories: ["mixed"], minutes: 20 },
    { players: [cast.rina], categories: ["same"], minutes: 15 },
    { players: [cast.ken], categories: ["mixed"], minutes: 8 },
  ],
});

export default {
  description:
    "Shibaura Pickleball Club's play queue one player short of a match: five women wait for women's doubles and five players for mixed, held until there are six to choose from. Join alone for either and you're matched at once onto a new event dated tomorrow.",
  start: `/clubs/${SLUG}/queue`,
  pages: [
    { label: "The play queue", path: `/clubs/${SLUG}/queue` },
    { label: "The club's page (Play queue link)", path: `/clubs/${SLUG}` },
  ],
  reset: world.reset,
  mocks: world.mocks,
};
