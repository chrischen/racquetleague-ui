import { SLUG } from "./_club-notify-world.mjs";
import { cast } from "./_invites-world.mjs";
import { playQueueWorld } from "./_play-queue-world.mjs";

// A club's play queue (ClubQueuePage, /clubs/<slug>/queue), where joining
// alone leaves you waiting. See _play-queue-world.mjs for how it answers, and
// play-queue-match for a queue that matches you the moment you join.
//
// Waiting when you arrive: Aki and Jun as a party for men's doubles; Yui for
// women's or mixed, preferring DUPR; Emma for women's; Ken for mixed.
//
// The queue holds a match until six who can play together are waiting, or a
// ticket has waited 30 minutes (4 hours in production). Yui has waited 40, so
// she is matched as soon as any four that include her can play:
//   - Women's doubles alone: you wait. Yui and Emma are there, so a fourth
//     woman would make it; add Rina as your party and you're matched at once.
//   - Mixed alone: Yui, Ken and one more man are needed, and only Ken waits
//     alone, so you wait.
//   - Mixed with Daniel: you, Daniel, Yui and Ken make two men and two women,
//     and you land on the new event, dated tomorrow, "Date to be confirmed".
//   - "Prefer a DUPR match" with Lena (no DUPR link): PARTNER_DUPR_REQUIRED.
// Leave queue takes your ticket out.

const world = playQueueWorld({
  minPlayers: 6,
  maxWaitMinutes: 30,
  waiting: [
    { players: [cast.aki, cast.jun], categories: ["same"], minutes: 95 },
    { players: [cast.yui], categories: ["same", "mixed"], dupr: true, minutes: 40 },
    { players: [cast.emma], categories: ["same"], minutes: 12 },
    { players: [cast.ken], categories: ["mixed"], minutes: 3 },
  ],
});

export default {
  description:
    "Shibaura Pickleball Club's play queue, with a men's party, a woman waiting for women's or mixed (DUPR preferred), another for women's and a man for mixed. Join alone and you wait; add Rina for women's doubles, or Daniel for mixed, and you're matched onto a new event dated tomorrow.",
  start: `/clubs/${SLUG}/queue`,
  pages: [
    { label: "The play queue", path: `/clubs/${SLUG}/queue` },
    { label: "The club's page (Play queue link)", path: `/clubs/${SLUG}` },
  ],
  reset: world.reset,
  mocks: world.mocks,
};
