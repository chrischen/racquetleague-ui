import { duprWorld } from "./_dupr-world.mjs";

// You (Mika, DUPR+) host DUPR Match Day, under way today, with Aki, Ken and Yui:
// all four linked to DUPR (its UAT test players 8K5K5Q, 35Q5G5, 8W0ZXG,
// 30PL6G). One match, you and Aki over Ken and Yui 11–7, is already in DUPR.
// Lena, who hasn't linked DUPR, is pending: approving her (her pill's menu, or
// the swipe review) is refused with DUPR_LINK_REQUIRED, as on the server.
// Open:
// - /events/Event_dupr-match-day: the event page, tagged DUPR;
// - /league/events/Event_dupr-match-day/pickleball/manager: the round-robin
//   tool. Check in all four and Generate: the DUPR panel appears under Sync
//   Scores, listing the match DUPR holds (Withdraw removes it for good).
//   Tap a team to enter the score (long-press picks the winner alone, which
//   syncs but isn't sent), Sync Scores, and the panel sends them: new matches are
//   created, an edited score is updated, a deleted match is withdrawn, a tied
//   or missing score, or a winner under 6 points, is held back. Disconnect DUPR in /settings/profile and
//   your matches are held back as not linked.
// Everything you record or send lasts until you activate the scenario again.
// The tool also keeps its own copy of the session in this browser
// (IndexedDB), which activating the scenario doesn't clear.
const world = duprWorld({ linked: true, hosting: true, plus: true });

export default {
  description:
    "You host today's DUPR Match Day with three other linked players: record scores in the round-robin tool and its DUPR panel sends, updates and withdraws them (/league/events/Event_dupr-match-day/pickleball/manager).",
  pages: [
    { label: "Send results from the round-robin tool", path: "/league/events/Event_dupr-match-day/pickleball/manager" },
    { label: "DUPR Match Day's event page", path: "/events/Event_dupr-match-day" },
    { label: "Your DUPR+ link in settings", path: "/settings/profile" },
  ],
  mocks: world.mocks,
  reset: world.reset,
};
