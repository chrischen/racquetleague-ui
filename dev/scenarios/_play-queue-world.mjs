import { clubNotifyMocks, CLUB_ID } from "./_club-notify-world.mjs";
import { cast, me, tokyoAt } from "./_invites-world.mjs";
import { emptyConnection } from "./_shared.mjs";

// The play queue of Shibaura Pickleball Club, shared by the play-queue
// scenarios. You are Mika Sato, a member; each scenario says who is waiting
// when you arrive and how long the queue holds a match.
//
// Joining and leaving answer the way the server does for the cases a page can
// reach (src/rl/playqueue in the backend):
//   - A ticket is matched once `minPlayers` who can play together are waiting
//     (its own players included), or once it has waited `maxWaitMinutes`.
//   - The longest-waiting ticket that is ready goes first, trying Mixed before
//     same-gender, and takes the players nearest its own level (by mu here;
//     the server asks the Smart RSVP solver). It hosts the event.
//   - A party of yourself and two men for Mixed, or a man for Women's:
//     CATEGORY_MISMATCH. Someone already waiting: PARTNER_ALREADY_QUEUED.
//     "Prefer a DUPR match" with a partner who has no DUPR link:
//     PARTNER_DUPR_REQUIRED. DUPR is otherwise not modelled: every match is a
//     plain competitive one.
// The queue is kept in the dev server's memory until the scenario is
// activated again.

const MINUTE = 60 * 1000;
const QUEUE_ID = `PlayQueue_club:${CLUB_ID.replace(/^Club_/, "")}`;
const people = Object.fromEntries([me, ...Object.values(cast)].map((p) => [p.id, p]));
const connection = (nodes) => ({ ...emptyConnection, edges: nodes.map((node) => ({ cursor: node.id, node })) });

const women = (players) => players.filter((p) => p.gender === "female").length;
const admits = (category, players) =>
  category === "mixed"
    ? women(players) <= 2 && players.length - women(players) <= 2
    : women(players) === 0 || women(players) === players.length;
const level = (t) => t.players.reduce((sum, p) => sum + p.rating().mu, 0) / t.players.length;
const seats = (list) => list.reduce((sum, t) => sum + t.players.length, 0);

// `waiting`: who is in the queue on arrival, oldest first, as
// {players, categories, dupr?, minutes} (minutes waited so far).
export function playQueueWorld({ waiting, minPlayers, maxWaitMinutes }) {
  let tickets;
  let made;
  let seq;
  const ticket = ({ players, categories, dupr = false, minutes = 0 }) => ({
    id: `PlayQueueTicket_${++seq}`,
    players,
    categories,
    dupr,
    queuedAt: new Date(Date.now() - minutes * MINUTE).toISOString(),
  });
  function reset() {
    seq = 0;
    made = {};
    tickets = waiting.map(ticket);
  }
  reset();

  // The tickets an anchor could share an event of this category with, nearest
  // its level first (arrival order between equals).
  const poolFor = (anchor, category) =>
    tickets
      .filter(
        (t) =>
          t !== anchor &&
          t.categories.includes(category) &&
          (category === "mixed" || t.players[0].gender === anchor.players[0].gender),
      )
      .map((t, i) => ({ t, i, gap: Math.abs(level(t) - level(anchor)) }))
      .sort((a, b) => a.gap - b.gap || a.i - b.i)
      .map((x) => x.t);

  // The next event the queue makes, if any: the longest-waiting ticket that is
  // ready, with the first four seats that fit (two of each for Mixed).
  function nextMatch() {
    const oldestFirst = tickets.slice().sort((a, b) => a.queuedAt.localeCompare(b.queuedAt));
    for (const anchor of oldestFirst) {
      const categories = ["mixed", "same"].filter((c) => anchor.categories.includes(c));
      const overdue = Date.now() - Date.parse(anchor.queuedAt) >= maxWaitMinutes * MINUTE;
      const ready =
        overdue || categories.some((c) => anchor.players.length + seats(poolFor(anchor, c)) >= minPlayers);
      if (!ready) continue;
      for (const category of categories) {
        const pick = (chosen, rest) => {
          const players = chosen.flatMap((t) => t.players);
          if (players.length === 4) return category === "same" || women(players) === 2 ? chosen : null;
          for (let i = 0; i < rest.length; i++) {
            if (players.length + rest[i].players.length > 4) continue;
            const found = pick([...chosen, rest[i]], rest.slice(i + 1));
            if (found) return found;
          }
          return null;
        };
        const found = pick([anchor], poolFor(anchor, category));
        if (found) return { category, anchor, tickets: found };
      }
    }
    return null;
  }

  const queueView = () => ({
    id: QUEUE_ID,
    activitySlug: "pickleball",
    minPlayers,
    maxWaitMinutes,
    location: { id: "Location_shibaura", name: "Shibaura Sports Court" },
    tickets: tickets.map((t) => ({ ...t, players: t.players.map((p) => ({ id: p.id })) })),
    viewerTicket: (() => {
      const mine = tickets.find((t) => t.players.some((p) => p.id === me.id));
      return mine ? { id: mine.id } : null;
    })(),
  });

  const base = clubNotifyMocks({ role: "member" });

  // Turns a match into its event and takes its tickets out of the queue.
  function form(match) {
    tickets = tickets.filter((t) => !match.tickets.includes(t));
    const matched = match.tickets.flatMap((t) => t.players);
    const format = match.category === "mixed" ? "mixed" : matched[0].gender === "female" ? "womens" : "mens";
    const title = { mixed: "Play Queue · Mixed", womens: "Play Queue · Women's", mens: "Play Queue · Men's" }[format];
    const id = `Event_playqueue-${Object.keys(made).length + 1}`;
    const host = match.anchor.players[0];
    const mine = matched.some((p) => p.id === me.id);
    made[id] = {
      ...base.Event({ id: "Event_club-thursday-doubles" }),
      id,
      title,
      details: null,
      startDate: tokyoAt(1, 19),
      endDate: tokyoAt(1, 21),
      maxRsvps: 4,
      listed: false,
      tags: ["queue", "tbd", "comp", format],
      owner: { id: host.id },
      viewerIsAdmin: host.id === me.id,
      viewerHasRsvp: mine,
      viewerRsvpStatus: mine ? "Joined" : null,
      clubNotification: null,
      rsvps: connection(
        matched.map((p) => ({
          id: `Rsvp_${id}_${p.id}`,
          listType: 0,
          joinTime: Date.now(),
          message: null,
          payment: null,
          user: { id: p.id },
          rating: { ...p.rating(), id: `Rating_${p.id}_${id}` },
        })),
      ),
    };
    return mine ? id : null;
  }
  // Every event the queue can make now; the id of the one you are in, if any.
  function runMatcher() {
    let yours = null;
    for (let round = 0; round < 10; round++) {
      const match = nextMatch();
      if (!match) break;
      yours = form(match) ?? yours;
    }
    return yours;
  }

  return {
    reset,
    mocks: {
      ...base,
      Query: {
        ...base.Query,
        event: (source, args) => (made[args.id] ? { id: args.id } : base.Query.event(source, args)),
        clubMembers: () =>
          connection(Object.values(cast).map((p) => ({ id: `Mb_${p.id}`, user: { id: p.id } }))),
      },
      Club: (source) => ({ ...base.Club(source), ...(source.id === CLUB_ID ? { playQueue: queueView } : {}) }),
      Event: (source) => made[source.id] ?? base.Event(source),
      PlayQueue: () => queueView(),
      Mutation: {
        ...base.Mutation,
        joinPlayQueue: (_source, { input }) => {
          const refused = (message) => ({ errors: [{ message }], ticket: null, event: null, playQueue: queueView() });
          const partners = (input.partnerIds ?? []).map((id) => people[id]);
          if (partners.some((p) => !p)) return refused("PARTNER_NOT_A_MEMBER");
          if (partners.length > 2) return refused("PARTY_TOO_LARGE");
          const players = [me, ...partners];
          const waitingIds = new Set(tickets.flatMap((t) => t.players.map((p) => p.id)));
          if (waitingIds.has(me.id)) return refused("ALREADY_QUEUED");
          if (partners.some((p) => waitingIds.has(p.id))) return refused("PARTNER_ALREADY_QUEUED");
          if (input.categories.length === 0) return refused("NO_CATEGORIES");
          if (!input.categories.every((c) => admits(c, players))) return refused("CATEGORY_MISMATCH");
          if (input.dupr && partners.some((p) => !p.dupr)) return refused("PARTNER_DUPR_REQUIRED");
          const mine = ticket({ players, categories: input.categories, dupr: input.dupr });
          tickets.push(mine);
          const eventId = runMatcher();
          const waitingStill = tickets.includes(mine);
          return {
            errors: null,
            ticket: waitingStill ? { ...mine, players: players.map((p) => ({ id: p.id })) } : null,
            event: eventId ? { id: eventId } : null,
            playQueue: queueView(),
          };
        },
        leavePlayQueue: () => {
          const mine = tickets.find((t) => t.players.some((p) => p.id === me.id));
          if (!mine) return { errors: [{ message: "NOT_QUEUED" }], playQueue: queueView() };
          tickets =
            mine.players[0].id === me.id
              ? tickets.filter((t) => t !== mine)
              : tickets.map((t) => (t === mine ? { ...t, players: t.players.filter((p) => p.id !== me.id) } : t));
          runMatcher();
          return { errors: null, playQueue: queueView() };
        },
      },
    },
  };
}
