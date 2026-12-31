// Shared world for the DUPR scenarios (dupr-unlinked.mjs, dupr-linked.mjs,
// dupr-event.mjs). Not a scenario itself (leading underscore).
//
// You are Mika Sato again (the invites world's people). Aki hosts DUPR
// Doubles Ladder next Thursday, an event tagged `dupr`: its results go to
// DUPR, so only players with a linked DUPR account may join. In dupr-event
// you also host DUPR Match Day, under way today, with Aki, Ken and Yui: all
// four of you are linked, so every match you record can be sent.
//
// "Log in with DUPR" opens /__dev/dupr-sso, a stand-in for DUPR's login page
// (dev/scenario/middleware.mjs): DUPR's real test login can't be used from
// here, so it posts made-up tokens the way DUPR does, and connectDupr below
// links whichever DUPR id they name.
//
// The mutations answer the way the server does:
// - connectDupr / disconnectDupr: src/server/Dupr.res;
// - joinEvent refuses DUPR_LINK_REQUIRED while you aren't linked;
// - createMatch, deleteEventMatches, submitEventMatchesToDupr and
//   withdrawDuprMatch: src/server/League.res, MatchDeletion.res and
//   DuprSubmission.res, with the plan from src/rl/dupr/Submission.re.
//   Sending is idempotent: a match is created in DUPR once, updated when its
//   score changes, left alone otherwise, and never sent again once withdrawn.
//   Deleting a match DUPR holds withdraws it first. A match is held back
//   when a player isn't linked (unlink yourself in settings to see it), it
//   has no score (a winner picked by long press), a tied score, a winner
//   under 6 points, or the same player on both sides. Matches go oldest
//   first, and the new matches after a held one wait for it (all but a
//   scoreless one), until it is fixed or the panel leaves it out (its
//   identifier in submitEventMatchesToDupr's passOver).
//
// Unlike most mock scenarios, these keep state between requests (your link,
// joins, recorded matches, what DUPR holds) in the dev server's memory, per
// scenario, until it is activated again (/__dev/scenario/<name>), the server
// restarts, or the scenario file changes.
import { signedInViewer, emptyConnection } from "./_shared.mjs";
import { cast, me as mika, tokyoAt } from "./_invites-world.mjs";

const MINUTE = 60 * 1000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;
const ago = (ms) => new Date(Date.now() - ms).toISOString();
const daysUntil = (weekday) => ((weekday - new Date(Date.now() + 9 * HOUR).getUTCDay() + 6) % 7) + 1;
const THURSDAY = 4;
const FRIDAY = 5;

// The stand-in login page, on this dev server. Set SCENARIO_ORIGIN when
// running a second dev UI on another port.
const SSO_URL = `${process.env.SCENARIO_ORIGIN || "http://localhost:3000"}/__dev/dupr-sso/mock-client`;

// DUPR links, on DUPR's scale. The ids are DUPR's four UAT test players.
// `access`: where DUPR stands on them (its entitlements): "basic" for DUPR
// events, "plus" (DUPR+) for DUPR+ events too.
const link = (duprId, doubles, singles, reliability, access = "basic") => ({
  duprId,
  doubles,
  singles,
  doublesReliable: reliability >= 60,
  singlesReliable: false,
  doublesReliability: reliability,
  syncedAt: ago(2 * HOUR),
  access,
  needsReconnect: false,
});
const MIKA_LINK = link("8K5K5Q", 3.62, 3.41, 72);
const players = {
  aki: { ...cast.aki, dupr: link("35Q5G5", 3.91, 3.8, 81, "plus") },
  ken: { ...cast.ken, dupr: link("8W0ZXG", 3.38, null, 44) },
  yui: { ...cast.yui, dupr: link("30PL6G", 3.55, 3.2, 66, "plus") },
  jun: cast.jun,
  saki: cast.saki,
  takeshi: cast.takeshi,
  lena: cast.lena,
};
const others = Object.fromEntries(Object.values(players).map((p) => [p.id, p]));

const pickleball = { id: "Activity_pickleball", name: "Pickleball", slug: "pickleball" };
const shibaura = {
  id: "Location_shibaura",
  name: "Shibaura Sports Court",
  details: "Indoor, 4 courts on B1. Bring indoor shoes.",
  address: "3-2-1 Shibaura, Minato-ku, Tokyo",
  links: [],
  coords: { lat: 35.641, lng: 139.748 },
};

export const ladder = { key: "dupr-ladder", title: "DUPR Doubles Ladder" };
export const matchDay = { key: "dupr-match-day", title: "DUPR Match Day" };
export const showcase = { key: "dupr-plus-showcase", title: "DUPR+ Showcase" };

// listType: 0 going.
const rsvp = (eventKey, user, listType = 0) => ({
  id: `Rsvp_${eventKey}_${user.id}`,
  listType,
  joinTime: Date.now() - 2 * DAY,
  message: null,
  payment: null,
  user: { id: user.id },
  rating: { id: `Rating_${user.id}_${eventKey}`, mu: user.selfRating ?? 22, sigma: 4, ordinal: 10 },
});
const connection = (nodes) => ({ ...emptyConnection, edges: nodes.map((node) => ({ cursor: node.id, node })) });

function event(key, fields, rsvps) {
  return {
    id: `Event_${key}`,
    timezone: "Asia/Tokyo",
    listed: true,
    deleted: null,
    shadow: false,
    externalUrl: null,
    minRating: null,
    cancelDeadline: null,
    price: 0,
    chargesEnabled: false,
    viewerIsBanned: false,
    smartRsvpThreshold: null,
    club: null,
    activity: pickleball,
    location: shibaura,
    tags: ["comp", "dupr"],
    duprSubmissions: null,
    rsvps: connection(rsvps),
    ...fields,
  };
}

// --- The plan for a match (src/rl/dupr/Submission.re) -------------------------

function blockedReason(match, linkOf) {
  const all = [...match.winners, ...match.losers];
  const sizes = [match.winners.length, match.losers.length];
  if (!((sizes[0] === 1 && sizes[1] === 1) || (sizes[0] === 2 && sizes[1] === 2)))
    return "Only singles and doubles can be sent to DUPR";
  if (new Set(all).size !== all.length) return "The same player is on both sides";
  const unlinked = all.filter((id) => !linkOf(id)).map(nameOf);
  if (unlinked.length > 0) return `Not linked to DUPR: ${unlinked.join(", ")}`;
  // A winner picked without a score is recorded as 1 to -1: it counts for
  // pkuru's ratings, but DUPR needs the score.
  if (!match.score || match.score.length !== 2 || match.score.some((s) => s < 0)) return NO_SCORE;
  if (match.score[0] === match.score[1]) return "DUPR does not accept a tied game";
  // DUPR rates a game only when its winner reaches 6 points.
  if (Math.max(...match.score.map(Math.round)) < 6) return "DUPR needs the winner to reach at least 6 points";
  return null;
}

const NO_SCORE = "The match has no score";
const WAITING = "Waiting for an earlier match to go to DUPR first, so DUPR keeps the order";

const nameOf = (id) => (id === mika.id ? mika.lineUsername : others[id]?.lineUsername ?? id);

/**
 * Builds a DUPR scenario. `linked`: whether you start with DUPR linked.
 * `hosting`: whether DUPR Match Day (yours, today) exists, with one match
 * DUPR already holds. `plus`: whether you're DUPR+ (else DUPR-verified only).
 */
// `expired`: the link's token is gone (DUPR refused its renewal): the rating
// still shows, but DUPR can't be asked, so DUPR events refuse you with
// DUPR_RECONNECT_REQUIRED until you connect again.
export function duprWorld({ linked, hosting = false, plus = false, expired = false }) {
  let state;

  function reset() {
    state = {
      linked,
      expired,
      joined: new Set(),
      // syncId -> { id, syncId, winners, losers, score, createdAt }
      matches: new Map(),
      // match id -> { identifier, status, error, matchCode, sentKey, submittedAt }
      dupr: new Map(),
      nextCode: 7300101,
      nextMatch: 1,
    };
    if (hosting) {
      // Played an hour ago, synced and sent from another device.
      const first = {
        id: "Match_dupr_first",
        syncId: "sync-dupr-first",
        winners: [mika.id, players.aki.id],
        losers: [players.ken.id, players.yui.id],
        score: [11, 7],
        createdAt: ago(HOUR),
      };
      state.matches.set(first.syncId, first);
      state.dupr.set(first.id, {
        identifier: `pkuru-${first.id}`,
        status: "submitted",
        error: null,
        matchCode: String(state.nextCode++),
        sentKey: keyOf(first),
        submittedAt: ago(50 * MINUTE),
      });
    }
  }

  const viewerLink = () =>
    state.linked
      ? {
          ...MIKA_LINK,
          duprId: state.linked === true ? MIKA_LINK.duprId : state.linked,
          access: state.expired ? "unverified" : plus ? "plus" : "basic",
          needsReconnect: state.expired,
        }
      : null;
  const linkOf = (id) => (id === mika.id ? viewerLink() : others[id]?.dupr ?? null);
  const duprIdOf = (id) => linkOf(id)?.duprId ?? null;
  function keyOf(match) {
    return JSON.stringify([match.winners.map(duprIdOf), match.losers.map(duprIdOf), match.score]);
  }

  reset();

  const me = () => ({ ...mika, dupr: viewerLink() });
  const userOf = (id) => (id === mika.id ? me() : others[id]);

  const ladderEvent = () =>
    event(
      ladder.key,
      {
        title: ladder.title,
        details: "King-of-the-court ladder, games to 11. Results go to DUPR, so link your account to join.",
        startDate: () => tokyoAt(daysUntil(THURSDAY), 19),
        endDate: () => tokyoAt(daysUntil(THURSDAY), 21),
        maxRsvps: 8,
        viewerIsAdmin: false,
        owner: { id: players.aki.id },
      },
      [
        ...[players.aki, players.jun, players.saki, players.takeshi].map((u) => rsvp(ladder.key, u)),
        ...(state.joined.has(ladder.key) ? [rsvp(ladder.key, mika)] : []),
      ],
    );

  // Aki's DUPR+ event: only DUPR+ members may join (Aki and Yui are; you
  // aren't), so joining answers DUPR_PLUS_REQUIRED, as the server does.
  const showcaseEvent = () =>
    event(
      showcase.key,
      {
        title: showcase.title,
        details: "A DUPR+ members' night: rated doubles, results go to DUPR.",
        startDate: () => tokyoAt(daysUntil(FRIDAY), 19),
        endDate: () => tokyoAt(daysUntil(FRIDAY), 21),
        maxRsvps: 8,
        viewerIsAdmin: false,
        owner: { id: players.aki.id },
        tags: ["comp", "dupr", "duprplus"],
      },
      [
        ...[players.aki, players.yui].map((u) => rsvp(showcase.key, u)),
        ...(state.joined.has(showcase.key) ? [rsvp(showcase.key, mika)] : []),
      ],
    );

  // Under way: started on the hour before last, three hours long.
  const matchDayStart = () => {
    const d = new Date(Date.now() - HOUR);
    d.setUTCMinutes(0, 0, 0);
    return d;
  };
  const matchDayEvent = () =>
    event(
      matchDay.key,
      {
        title: matchDay.title,
        details: "Round robin, games to 11. Every result goes to DUPR.",
        startDate: () => matchDayStart().toISOString(),
        endDate: () => new Date(matchDayStart().getTime() + 3 * HOUR).toISOString(),
        maxRsvps: 4,
        viewerIsAdmin: true,
        owner: { id: mika.id },
        // Only the owner sees what DUPR holds.
        duprSubmissions: () => rows(),
      },
      [
        ...[mika, players.aki, players.ken, players.yui].map((u) => rsvp(matchDay.key, u)),
        // Asked to join before the event went DUPR, and hasn't linked DUPR:
        // approving her is refused, as on the server.
        rsvp(matchDay.key, players.lena, 1),
      ],
    );

  const events = {
    [`Event_${ladder.key}`]: ladderEvent,
    [`Event_${showcase.key}`]: showcaseEvent,
    ...(hosting ? { [`Event_${matchDay.key}`]: matchDayEvent } : {}),
  };
  const MATCH_DAY_ID = `Event_${matchDay.key}`;

  // Every match DUPR has heard of, oldest first, as DuprMatchSubmission.
  function rows() {
    return [...state.matches.values()]
      .filter((m) => state.dupr.has(m.id))
      // The tool sends Date#toString, not ISO, so compare as dates.
      .sort((a, b) => new Date(a.createdAt) - new Date(b.createdAt))
      .map((m) => {
        const s = state.dupr.get(m.id);
        return {
          identifier: s.identifier,
          status: s.status,
          error: s.error,
          matchCode: s.matchCode,
          submittedAt: s.submittedAt,
          syncId: m.syncId,
          winners: m.winners.map(nameOf),
          losers: m.losers.map(nameOf),
          score: m.score,
        };
      });
  }

  function send(passOver = []) {
    const summary = { created: 0, updated: 0, withdrawn: 0, blocked: 0, failed: 0, unchanged: 0 };
    // Oldest first. Once a new match is held back (unless only for want of a
    // score, which never goes to DUPR, or the panel left it out), the new
    // matches after it wait for it: DUPR files a day's matches in the order
    // they reach it.
    let held = false;
    const oldestFirst = [...state.matches.values()].sort((a, b) => new Date(a.createdAt) - new Date(b.createdAt));
    for (const match of oldestFirst) {
      const existing = state.dupr.get(match.id);
      if (existing?.status === "withdrawn") {
        summary.unchanged++;
        continue;
      }
      const reason = blockedReason(match, linkOf);
      if (reason && existing?.status === "submitted") {
        // DUPR already has it: the accepted result stands, even if a player
        // has since unlinked.
        summary.unchanged++;
      } else if (reason) {
        state.dupr.set(match.id, { ...(existing ?? {}), identifier: `pkuru-${match.id}`, status: "blocked", error: reason });
        summary.blocked++;
        if (reason !== NO_SCORE && !existing?.matchCode && !passOver.includes(`pkuru-${match.id}`)) held = true;
      } else if (!existing?.matchCode && held) {
        state.dupr.set(match.id, { ...(existing ?? {}), identifier: `pkuru-${match.id}`, status: "blocked", error: WAITING });
        summary.blocked++;
      } else if (!existing?.matchCode) {
        state.dupr.set(match.id, {
          identifier: `pkuru-${match.id}`,
          status: "submitted",
          error: null,
          matchCode: String(state.nextCode++),
          sentKey: keyOf(match),
          submittedAt: new Date().toISOString(),
        });
        summary.created++;
      } else if (existing.status !== "submitted" || existing.sentKey !== keyOf(match)) {
        state.dupr.set(match.id, { ...existing, status: "submitted", error: null, sentKey: keyOf(match), submittedAt: new Date().toISOString() });
        summary.updated++;
      } else {
        summary.unchanged++;
      }
    }
    return summary;
  }

  const refused = (message) => ({ errors: [{ message }], summary: null, submissions: null });

  const mocks = {
    Query: {
      viewer: {},
      duprSsoUrl: SSO_URL,
      event: (_source, args) => events[args.id]?.() ?? null,
      user: (_source, args) => (userOf(args.id) ? { id: args.id } : null),
    },
    Viewer: signedInViewer({ userId: mika.id }),
    User: (source) => userOf(source.id) ?? {},
    Mutation: {
      // The browser hands over the two tokens; the server asks DUPR whose they
      // are. The stand-in login's tokens name the DUPR id: mock-access-<id>.
      connectDupr: (_source, { input }) => {
        const token = (input.accessToken ?? "").trim();
        if (!token || !(input.refreshToken ?? "").trim()) return { viewer: null, errors: [{ message: "DUPR_TOKEN_INVALID" }] };
        const duprId = token.match(/^mock-access-([A-Z0-9]{6})$/)?.[1];
        if (!duprId) return { viewer: null, errors: [{ message: "DUPR_TOKEN_INVALID" }] };
        if (Object.values(others).some((p) => p.dupr?.duprId === duprId))
          return { viewer: null, errors: [{ message: "DUPR_ALREADY_LINKED" }] };
        state.linked = duprId === MIKA_LINK.duprId ? true : duprId;
        state.expired = false;
        return { viewer: { id: mika.id }, errors: null };
      },
      disconnectDupr: () => {
        state.linked = false;
        return { viewer: { id: mika.id }, errors: null };
      },
      // Approving a player onto the going list (listType 0) on a DUPR event
      // needs their DUPR link (src/server/Event.res, rsvpPassesDuprGate).
      updateRsvpListType: (_source, { input }) => {
        const lena = `Rsvp_${matchDay.key}_${players.lena.id}`;
        if (input.rsvpId === lena && input.listType === 0)
          return { errors: [{ message: "DUPR_LINK_REQUIRED" }], rsvp: null };
        return { errors: null, rsvp: { id: input.rsvpId, listType: input.listType, joinTime: Date.now() } };
      },
      // An organizer adding a player to a DUPR event: the same rule.
      addRsvpToEvent: (_source, args) => {
        const key = args.eventId.replace(/^Event_/, "");
        const target = userOf(args.userId);
        if (args.eventId === MATCH_DAY_ID && !(target?.dupr))
          return { errors: [{ message: "DUPR_LINK_REQUIRED" }], edge: null };
        return {
          errors: null,
          edge: { cursor: "added", node: { id: `Rsvp_${key}_${args.userId}`, listType: 0, user: { id: args.userId }, rating: null } },
        };
      },
      joinEvent: (_source, args) => {
        const key = args.eventId.replace(/^Event_/, "");
        const isDupr = [`Event_${ladder.key}`, `Event_${showcase.key}`].includes(args.eventId);
        if (isDupr && !state.linked) return { errors: [{ message: "DUPR_LINK_REQUIRED" }], edge: null };
        if (isDupr && state.expired) return { errors: [{ message: "DUPR_RECONNECT_REQUIRED" }], edge: null };
        // A DUPR+ event takes you only if you're DUPR+.
        if (args.eventId === `Event_${showcase.key}` && !plus)
          return { errors: [{ message: "DUPR_PLUS_REQUIRED" }], edge: null };
        state.joined.add(key);
        return {
          errors: null,
          // joinTime: the leave grace past the cancel deadline runs from it.
          edge: { cursor: "joined", node: { id: `Rsvp_${key}_${mika.id}`, listType: 0, joinTime: Date.now(), user: { id: mika.id }, rating: null } },
        };
      },
      leaveEvent: (_source, args) => {
        const key = args.eventId.replace(/^Event_/, "");
        state.joined.delete(key);
        return { errors: null, eventIds: [`Rsvp_${key}_${mika.id}`] };
      },
      // Recording a match: a syncId already on the event updates that match
      // (an edited score) under the same id.
      createMatch: (_source, { match: input }) => {
        if (input.eventId !== MATCH_DAY_ID) return { errors: [{ message: "RESULTS_NOT_ALLOWED" }], match: null, ratings: null };
        const { winners, losers, score, createdAt } = input.doublesMatch;
        const syncId = input.syncId ?? `sync-${Date.now()}`;
        const existing = state.matches.get(syncId);
        const match = {
          id: existing?.id ?? `Match_dupr_${state.nextMatch++}`,
          syncId,
          winners,
          losers,
          score: score ?? null,
          createdAt: existing?.createdAt ?? createdAt,
        };
        state.matches.set(syncId, match);
        return {
          errors: null,
          ratings: [],
          match: {
            id: match.id,
            winners: winners.map((id) => ({ id })),
            losers: losers.map((id) => ({ id })),
            score: match.score,
            createdAt: match.createdAt,
          },
        };
      },
      // The owner deleting a match DUPR holds withdraws it there first; the
      // DUPR record goes with the match.
      deleteEventMatches: (_source, { eventId, syncIds }) => {
        if (eventId !== MATCH_DAY_ID) return { errors: [{ message: "RESULTS_NOT_ALLOWED" }] };
        let deleted = 0;
        for (const syncId of syncIds) {
          const match = state.matches.get(syncId);
          if (!match) continue;
          state.dupr.delete(match.id);
          state.matches.delete(syncId);
          deleted++;
        }
        return { errors: null, deleted, locked: 0, keptInDupr: 0, keptSyncIds: [] };
      },
      submitEventMatchesToDupr: (_source, { eventId, passOver }) => {
        if (eventId === `Event_${ladder.key}`) return refused("NOT_EVENT_OWNER");
        if (eventId !== MATCH_DAY_ID) return refused("EVENT_NOT_FOUND");
        const summary = send(passOver ?? []);
        return { errors: null, summary, submissions: rows() };
      },
      // Withdrawn for good: DUPR won't take the identifier back. A match DUPR
      // never had (held back or refused) is only marked, as on the server.
      withdrawDuprMatch: (_source, { eventId, identifier }) => {
        if (eventId !== MATCH_DAY_ID) return refused("NOT_EVENT_OWNER");
        const entry = [...state.dupr.entries()].find(([, s]) => s.identifier === identifier);
        if (!entry) return refused("SUBMISSION_NOT_FOUND");
        state.dupr.set(entry[0], { ...entry[1], status: "withdrawn", error: null });
        return {
          errors: null,
          summary: { created: 0, updated: 0, withdrawn: 1, blocked: 0, failed: 0, unchanged: 0 },
          submissions: rows(),
        };
      },
    },
  };

  return { mocks, reset };
}
