import { clubNotifyMocks } from "./_club-notify-world.mjs";
import { cast, me, tokyoAt } from "./_invites-world.mjs";
import { emptyConnection } from "./_shared.mjs";

// The play queues of Shibaura Sports Court, shared by the play-queue
// scenarios: the card on the venue's page. A queue belongs to a venue, not a
// club, and anyone signed in can use it. You are Mika Sato; each scenario
// says who is waiting when you arrive and how long the queue holds a match.
//
// Joining and leaving answer the way the server does for the cases the card
// can reach (src/rl/playqueue in the backend):
//   - The queue is one pool. A ticket plays in any four ("open") unless it
//     narrowed that to Mixed (two of each) and/or its own gender only; a
//     narrowed ticket is put in no other kind of four. (The card no longer
//     offers narrowing; a waiting ticket here can still have it.)
//   - A ticket says when it can play: a stretch today and/or tomorrow, on
//     the venue's clock (Tokyo), or none, which is any time. Tickets are only
//     put together when their stretches share at least half an hour, and the
//     event is then: it starts when the last of them can and lasts two hours
//     or until the first must stop. A four none of whom said a time gets
//     tomorrow 19:00, tagged `tbd` ("Date to be confirmed").
//   - A ticket is matched once `minPlayers` it could play with are waiting
//     (its own players included), once it has waited `maxWaitMinutes`, or
//     when its game would start within three hours.
//   - The longest-waiting ticket that is ready goes first and takes the
//     players nearest its own level (by mu here; the server asks the Smart
//     RSVP solver). It hosts the event, which is named for what the four
//     turned out to be: Mixed, Men's, Women's, or nothing for three and one.
//   - A man and a woman who queue together are queueing for mixed doubles,
//     whatever they asked for. Three of one gender asking for Mixed only:
//     CATEGORY_MISMATCH. Someone already waiting: PARTNER_ALREADY_QUEUED.
//     "Prefer a DUPR match" with a partner who has no DUPR link:
//     PARTNER_DUPR_REQUIRED. DUPR is otherwise not modelled: every match is a
//     plain competitive one.
//
// The club's practice queue (the card's Practice tab) answers its own way:
//   - Nothing is held. A ticket gets an event, "Play Queue · Practice"
//     (unrated), as soon as there is anyone else who can play when it can,
//     and stays in the queue on that event.
//   - Whoever joins after is added to an event that has room for them and
//     that they can play at (the longest-waiting first, as many seats as can
//     be filled), until it has four players; then its tickets are done. An
//     event whose time is still to be settled takes only those who play any
//     time.
//   - `arrivals` are members who join the practice queue by themselves some
//     seconds after you do, so that you can watch your game fill (the card
//     asks again every 15 seconds while you wait).
// The queues are kept in the dev server's memory until the scenario is
// activated again.

const MINUTE = 60 * 1000;
const HOUR = 60 * MINUTE;
// A stretch as a scenario writes it, {day: 0 | 1, start, end} in Tokyo hours,
// and as the card sends it, {day: "today" | "tomorrow", startHour, endHour}.
const windowOf = (w) => {
  const day = w.day === "tomorrow" ? 1 : w.day === "today" ? 0 : w.day;
  return { startDate: tokyoAt(day, w.startHour ?? w.start), endDate: tokyoAt(day, w.endHour ?? w.end) };
};
// The venue's dates (Tokyo): today's and tomorrow's, YYYY-MM-DD.
const tokyoDate = (day) => new Date(Date.now() + (9 + 24 * day) * HOUR).toISOString().slice(0, 10);
const tokyoHour = (iso) => new Date(Date.parse(iso) + 9 * HOUR).getUTCHours();
// A ticket's stretches as the days of availability they are read from:
// [{localDate, intervals: [{startHour, endHour}]}], only what is still ahead.
const availabilityOf = (windows) => {
  const days = new Map();
  for (const w of windows) {
    if (Date.parse(w.endDate) - Math.max(Date.parse(w.startDate), Date.now()) < 30 * MINUTE) continue;
    const localDate = new Date(Date.parse(w.startDate) + 9 * HOUR).toISOString().slice(0, 10);
    const day = days.get(localDate) ?? { localDate, intervals: [] };
    day.intervals.push({ startHour: tokyoHour(w.startDate), endHour: tokyoHour(w.endDate) || 24 });
    days.set(localDate, day);
  }
  return [...days.values()].sort((a, b) => a.localDate.localeCompare(b.localDate));
};
// Days of availability as the card sends them, as stretches.
const windowsOfDays = (days) =>
  days.flatMap((d) => {
    const day = [tokyoDate(0), tokyoDate(1)].indexOf(d.localDate);
    return day < 0 ? [] : d.intervals.map((i) => windowOf({ day, start: i.startHour, end: i.endHour }));
  });
// Everyone in the queue has said a time; a scenario that gives none means
// tomorrow evening.
const DEFAULT_WINDOWS = [{ day: 1, start: 19, end: 22 }];
// What is left of a ticket's stretches, as [start, end] times; null for a
// ticket that plays any time.
const stretches = (t) =>
  t.windows.length === 0
    ? null
    : t.windows
        .map((w) => [Math.max(Date.parse(w.startDate), Date.now()), Date.parse(w.endDate)])
        .filter(([start, end]) => end - start >= 30 * MINUTE);
// When these tickets could all play: the soonest stretch they share, as
// {start, end}; {} when none of them said a time; null when they share none.
const shared = (list) => {
  let options = [[-Infinity, Infinity]];
  for (const t of list) {
    const mine = stretches(t);
    if (mine === null) continue;
    options = options.flatMap(([a, b]) =>
      mine.map(([c, d]) => [Math.max(a, c), Math.min(b, d)]).filter(([x, y]) => y - x >= 30 * MINUTE),
    );
  }
  if (options.length === 0) return null;
  options.sort((x, y) => x[0] - y[0]);
  const [start, end] = options[0];
  return start === -Infinity ? {} : { start, end };
};
// An event's dates for a shared stretch: two hours of it, from the next
// quarter hour when it has begun; tomorrow evening when there is none.
const timesOf = (slot) => {
  if (!slot || slot.start === undefined) return { startDate: tokyoAt(1, 19), endDate: tokyoAt(1, 21), tbd: true };
  const start = Math.ceil(slot.start / (15 * MINUTE)) * 15 * MINUTE;
  return {
    startDate: new Date(start).toISOString(),
    endDate: new Date(Math.min(slot.end, start + 2 * HOUR)).toISOString(),
    tbd: false,
  };
};
export const VENUE_ID = "Location_shibaura";
const VENUE = { id: VENUE_ID, name: "Shibaura Sports Court" };
const QUEUE_ID = "PlayQueue_location:shibaura";
const people = Object.fromEntries([me, ...Object.values(cast)].map((p) => [p.id, p]));
// Who can be added to a party: found by name, two letters or more, as the
// server finds them.
const membersNamed = (_source, { search } = {}) => {
  const wanted = (search ?? "").trim().toLowerCase();
  return wanted.length < 2
    ? []
    : Object.values(people)
        .filter((p) => (p.lineUsername ?? "").toLowerCase().includes(wanted))
        .map((p) => ({ id: p.id }));
};
const connection = (nodes) => ({ ...emptyConnection, edges: nodes.map((node) => ({ cursor: node.id, node })) });

const women = (players) => players.filter((p) => p.gender === "female").length;
// Whether players of these genders can be (part of) a four of this kind.
const admits = (category, players) =>
  category === "open"
    ? true
    : category === "mixed"
      ? women(players) <= 2 && players.length - women(players) <= 2
      : women(players) === 0 || women(players) === players.length;
const accepts = (t, category) => t.categories.includes("open") || t.categories.includes(category);
const plays = (t, players) => t.categories.some((c) => admits(c, players));
const level = (t) => t.players.reduce((sum, p) => sum + p.rating().mu, 0) / t.players.length;
const seats = (list) => list.reduce((sum, t) => sum + t.players.length, 0);

// `waiting`: who is in the queue on arrival, oldest first, as
// {players, categories?, dupr?, minutes, windows?} (minutes waited so far; no
// categories is "open"; windows are [{day: 0 | 1, start, end}] in Tokyo
// hours, none being any time).
// `practice`: who is in the practice queue on arrival, as
// {players, minutes, windows?};
// `arrivals`: who joins it after you do, as {afterSeconds, players, windows?}.
export function playQueueWorld({ waiting, minPlayers, maxWaitMinutes, practice = [], arrivals = [] }) {
  let tickets;
  let made;
  let seq;
  // The practice queue: its tickets (with `eventId` once they have a game),
  // each game's players, and when you joined.
  let ptickets;
  let games;
  let joinedAt;
  let arrived;
  // Your own availability on the queue's days, as last sent.
  let myWindows;
  // `anytime`: no time in particular. It has no stretches, and plays when
  // whoever it is matched with does.
  const ticket = ({ players, categories = ["open"], dupr = false, minutes = 0, windows, stretches, anytime = false }) => ({
    id: `PlayQueueTicket_${++seq}`,
    players,
    categories,
    dupr,
    anytime,
    windows: anytime ? [] : stretches ?? (windows?.length ? windows : DEFAULT_WINDOWS).map(windowOf),
    queuedAt: new Date(Date.now() - minutes * MINUTE).toISOString(),
  });
  // A ticket as the card reads it.
  const seen = (t) => ({ ...t, availability: availabilityOf(t.windows) });
  const calendar = () => ({ dates: [tokyoDate(0), tokyoDate(1)], viewerAvailability: availabilityOf(myWindows) });
  function reset() {
    seq = 0;
    myWindows = [];
    made = {};
    tickets = waiting.map(ticket);
    games = {};
    joinedAt = null;
    arrived = 0;
    ptickets = practice.map((t) => ({ ...ticket({ ...t, categories: ["open"] }), eventId: null }));
  }
  reset();

  // The tickets an anchor could share an event with: there is room, and a
  // kind of four both would play that their genders together allow. Nearest
  // its level first (arrival order between equals).
  const poolFor = (anchor) =>
    tickets
      .filter(
        (t) =>
          t !== anchor &&
          anchor.players.length + t.players.length <= 4 &&
          shared([anchor, t]) !== null &&
          ["open", "mixed", "same"].some(
            (c) => accepts(anchor, c) && accepts(t, c) && admits(c, [...anchor.players, ...t.players]),
          ),
      )
      .map((t, i) => ({ t, i, gap: Math.abs(level(t) - level(anchor)) }))
      .sort((a, b) => a.gap - b.gap || a.i - b.i)
      .map((x) => x.t);

  // The next event the queue makes, if any: the longest-waiting ticket that is
  // ready, with the first four seats every one of whose tickets will play.
  function nextMatch() {
    const oldestFirst = tickets.slice().sort((a, b) => a.queuedAt.localeCompare(b.queuedAt));
    for (const anchor of oldestFirst) {
      const pool = poolFor(anchor);
      const overdue = Date.now() - Date.parse(anchor.queuedAt) >= maxWaitMinutes * MINUTE;
      const pick = (chosen, rest) => {
        const players = chosen.flatMap((t) => t.players);
        if (shared(chosen) === null) return null;
        if (players.length === 4) return chosen.every((t) => plays(t, players)) ? chosen : null;
        for (let i = 0; i < rest.length; i++) {
          if (players.length + rest[i].players.length > 4) continue;
          const found = pick([...chosen, rest[i]], rest.slice(i + 1));
          if (found) return found;
        }
        return null;
      };
      const found = pick([anchor], pool);
      if (!found) continue;
      const slot = shared(found);
      const soon = slot.start !== undefined && slot.start - Date.now() <= 3 * HOUR;
      if (!overdue && !soon && anchor.players.length + seats(pool) < minPlayers) continue;
      return { anchor, tickets: found, slot };
    }
    return null;
  }

  const queueView = () => ({
    id: QUEUE_ID,
    practice: false,
    activitySlug: "pickleball",
    minPlayers,
    maxWaitMinutes,
    location: VENUE,
    ...calendar(),
    tickets: tickets.map((t) => ({ ...seen(t), event: null, players: t.players.map((p) => ({ id: p.id })) })),
    members: membersNamed,
    viewerTicket: (() => {
      const mine = tickets.find((t) => t.players.some((p) => p.id === me.id));
      return mine ? { ...seen(mine), event: null, players: mine.players.map((p) => ({ id: p.id })) } : null;
    })(),
    viewerChoice: (() => {
      const mine = tickets.find((t) => t.players.some((p) => p.id === me.id));
      return mine ? mine.players.length + seats(poolFor(mine)) : null;
    })(),
  });

  const base = clubNotifyMocks({ role: "member" });

  // An event of the queue's, as the event page and the card read it.
  const eventOf = ({ id, title, tags, host, players, times }) => {
    const mine = players.some((p) => p.id === me.id);
    return {
      ...base.Event({ id: "Event_club-thursday-doubles" }),
      id,
      title,
      details: null,
      startDate: times.startDate,
      endDate: times.endDate,
      maxRsvps: 4,
      listed: false,
      tags,
      owner: { id: host.id },
      viewerIsAdmin: host.id === me.id,
      viewerHasRsvp: mine,
      viewerRsvpStatus: mine ? "Joined" : null,
      clubNotification: null,
      rsvps: connection(
        players.map((p) => ({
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
  };

  // The practice queue's matching: ends the wait of tickets whose game is
  // full, then puts tickets with no game on one that has room, or starts one
  // around the longest-waiting of them. As many seats as fit, each time.
  function runPractice() {
    const prune = () => {
      ptickets = ptickets.filter((t) => !t.eventId || games[t.eventId].players.length < 4);
    };
    const size = (list) => list.reduce((n, t) => n + t.players.length, 0);
    // The tickets among `pool` that fill the most of `free` seats.
    const fill = (pool, free) => {
      let best = [];
      const walk = (chosen, rest) => {
        if (size(chosen) > size(best)) best = chosen;
        rest.forEach((t, i) => {
          if (size(chosen) + t.players.length <= free) walk([...chosen, t], rest.slice(i + 1));
        });
      };
      walk([], pool);
      return best;
    };
    for (let round = 0; round < 10; round++) {
      prune();
      const unplaced = ptickets.filter((t) => !t.eventId);
      const open = Object.entries(games).filter(
        ([id, g]) => g.players.length < 4 && ptickets.some((t) => t.eventId === id),
      );
      let placed = false;
      for (const [id, game] of open) {
        // Only those who can play when the game is; any time, for a game
        // whose time is still to be settled.
        const able = unplaced.filter((t) => {
          const mine = stretches(t);
          if (mine === null) return true;
          if (game.times.tbd) return false;
          const [a, b] = [Date.parse(game.times.startDate), Date.parse(game.times.endDate)];
          return mine.some(([c, d]) => Math.min(b, d) - Math.max(a, c) >= 30 * MINUTE);
        });
        const joining = fill(able, 4 - game.players.length);
        if (joining.length === 0) continue;
        joining.forEach((t) => {
          t.eventId = id;
          game.players.push(...t.players);
        });
        placed = true;
        break;
      }
      if (placed) continue;
      for (const anchor of unplaced) {
        const able = unplaced.filter((t) => t !== anchor && shared([anchor, t]) !== null);
        let joining = fill(able, 4 - anchor.players.length);
        // Each shares a time with the anchor; together they may not.
        if (joining.length > 1 && shared([anchor, ...joining]) === null) joining = [joining[0]];
        if (joining.length === 0) continue;
        const id = `Event_practice-${Object.keys(games).length + 1}`;
        games[id] = { host: anchor.players[0], players: [], times: timesOf(shared([anchor, ...joining])) };
        [anchor, ...joining].forEach((t) => {
          t.eventId = id;
          games[id].players.push(...t.players);
        });
        placed = true;
        break;
      }
      if (!placed) break;
    }
    prune();
  }
  const practiceEvent = (id) =>
    eventOf({
      id,
      title: "Play Queue · Practice",
      tags: games[id].times.tbd ? ["queue", "tbd", "rec"] : ["queue", "rec"],
      host: games[id].host,
      players: games[id].players,
      times: games[id].times,
    });
  // Members who were going to join after you have, once their time comes.
  function arrive() {
    if (joinedAt === null) return;
    while (arrived < arrivals.length && Date.now() - joinedAt >= arrivals[arrived].afterSeconds * 1000) {
      const { players, windows } = arrivals[arrived++];
      const waitingIds = new Set(ptickets.flatMap((t) => t.players.map((p) => p.id)));
      if (players.some((p) => waitingIds.has(p.id))) continue;
      ptickets.push({ ...ticket({ players, windows, categories: ["open"] }), eventId: null });
      runPractice();
    }
  }
  const practiceView = () => {
    arrive();
    const shown = (t) => ({
      ...seen(t),
      players: t.players.map((p) => ({ id: p.id })),
      event: t.eventId ? { id: t.eventId } : null,
    });
    const mine = ptickets.find((t) => t.players.some((p) => p.id === me.id));
    return {
      id: `${QUEUE_ID}:practice`,
      practice: true,
      activitySlug: "pickleball",
      minPlayers: 2,
      maxWaitMinutes: 0,
      location: VENUE,
      members: membersNamed,
      ...calendar(),
      tickets: ptickets.map(shown),
      viewerTicket: mine ? shown(mine) : null,
      viewerChoice: null,
    };
  };
  const isPractice = (queueId) => String(queueId).endsWith(":practice");
  // Stretches with the given days replaced by what was sent for them.
  const setDays = (windows, days) => {
    const sent = new Set(days.map((d) => d.localDate));
    const kept = windows.filter(
      (w) => !sent.has(new Date(Date.parse(w.startDate) + 9 * HOUR).toISOString().slice(0, 10)),
    );
    return [...kept, ...windowsOfDays(days)];
  };

  // Turns a match into its event and takes its tickets out of the queue.
  function form(match) {
    tickets = tickets.filter((t) => !match.tickets.includes(t));
    const matched = match.tickets.flatMap((t) => t.players);
    const w = women(matched);
    const format = w === 4 ? "womens" : w === 0 ? "mens" : w === 2 ? "mixed" : "open";
    const title = { mixed: "Play Queue · Mixed", womens: "Play Queue · Women's", mens: "Play Queue · Men's", open: "Play Queue" }[format];
    const id = `Event_playqueue-${Object.keys(made).length + 1}`;
    const host = match.anchor.players[0];
    const mine = matched.some((p) => p.id === me.id);
    const times = timesOf(match.slot);
    made[id] = eventOf({
      id,
      title,
      tags: ["queue", ...(times.tbd ? ["tbd"] : []), "comp", ...(format === "open" ? [] : [format])],
      host,
      players: matched,
      times,
    });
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
        event: (source, args) =>
          made[args.id] || games[args.id] ? { id: args.id } : base.Query.event(source, args),
        // Who wants to play, by day (the venue page's day rows): whoever is
        // in the queue. With a time, on its days; with none, every day asked.
        availabilityUsersForDateRange: (_source, args) => {
          const dates = [];
          for (let t = Date.parse(args.fromDate); t <= Date.parse(args.toDate) && dates.length < 14; t += 24 * HOUR)
            dates.push(new Date(t).toISOString().slice(0, 10));
          return [...tickets, ...ptickets]
            .flatMap((t) => t.players.filter((p) => p.id !== me.id).map((p) => ({ t, p })))
            .flatMap(({ t, p }) =>
              (t.anytime
                ? dates.map((localDate) => ({ localDate, intervals: [{ startHour: 7, endHour: 23 }] }))
                : availabilityOf(t.windows)
              ).map((d) => ({
                id: `AvailabilityDay_queue-${p.id}-${d.localDate}`,
                localDate: d.localDate,
                intervals: d.intervals,
                user: { id: p.id },
                queueLocation: { id: VENUE_ID },
              })),
            );
        },
        // The venue's page, where the card is.
        location: (_source, args) => (args.id === VENUE_ID ? { id: VENUE_ID } : null),
        // A queue by its id: how the card reads one again and finds who can
        // be added to a party, wherever the queue was reached from.
        playQueue: (_source, args) =>
          args.id === QUEUE_ID
            ? queueView()
            : args.id === `${QUEUE_ID}:practice`
              ? practiceView()
              : null,
      },
      Location: (source) =>
        source.id === VENUE_ID
          ? {
              ...VENUE,
              details: null,
              address: "3-1 Shibaura, Minato City, Tokyo",
              links: [],
              playQueue: queueView,
              practiceQueue: practiceView,
            }
          : { playQueue: null, practiceQueue: null },
      Event: (source) =>
        made[source.id] ?? (games[source.id] ? practiceEvent(source.id) : base.Event(source)),
      PlayQueue: () => queueView(),
      Mutation: {
        ...base.Mutation,
        joinPlayQueue: (_source, { input }) => {
          const practising = isPractice(input.queueId);
          const refused = (message) => ({
            errors: [{ message }],
            ticket: null,
            event: null,
            playQueue: practising ? practiceView() : queueView(),
          });
          const partners = (input.partnerIds ?? []).map((id) => people[id]);
          if (partners.some((p) => !p)) return refused("PARTNER_NOT_A_MEMBER");
          if (partners.length > 2) return refused("PARTY_TOO_LARGE");
          const players = [me, ...partners];
          // No time in particular unless times are sent. With times, when you
          // play is your availability: what is sent replaces those days, and
          // some of it must still be ahead.
          const asked = input.days ?? [];
          const anytime = input.anytime ?? asked.length === 0;
          if (
            asked.some(
              (d) =>
                ![tokyoDate(0), tokyoDate(1)].includes(d.localDate) ||
                d.intervals.some((i) => !(i.startHour >= 0 && i.startHour < i.endHour && i.endHour <= 24)),
            )
          )
            return refused("INVALID_WINDOW");
          if (!anytime && asked.length > 0) myWindows = setDays(myWindows, asked);
          const stretches = anytime
            ? []
            : myWindows.filter(
                (w) => Date.parse(w.endDate) - Math.max(Date.parse(w.startDate), Date.now()) >= 30 * MINUTE,
              );
          if (!anytime && stretches.length === 0) return refused("TIME_REQUIRED");
          if (practising) {
            const there = new Set(ptickets.flatMap((t) => t.players.map((p) => p.id)));
            if (there.has(me.id)) return refused("ALREADY_QUEUED");
            if (partners.some((p) => there.has(p.id))) return refused("PARTNER_ALREADY_QUEUED");
            const mine = { ...ticket({ players, stretches, anytime, categories: ["open"] }), eventId: null };
            ptickets.push(mine);
            joinedAt = Date.now();
            runPractice();
            const view = practiceView();
            return {
              errors: null,
              ticket: view.viewerTicket,
              event: mine.eventId ? { id: mine.eventId } : null,
              playQueue: view,
            };
          }
          const waitingIds = new Set(tickets.flatMap((t) => t.players.map((p) => p.id)));
          if (waitingIds.has(me.id)) return refused("ALREADY_QUEUED");
          if (partners.some((p) => waitingIds.has(p.id))) return refused("PARTNER_ALREADY_QUEUED");
          if (input.categories.length === 0) return refused("NO_CATEGORIES");
          if (input.dupr && partners.some((p) => !p.dupr)) return refused("PARTNER_DUPR_REQUIRED");
          // A man and a woman queue for mixed doubles, whatever was asked.
          const both = women(players) > 0 && women(players) < players.length;
          const categories = both ? ["mixed"] : input.categories.includes("open") ? ["open"] : input.categories;
          if (!categories.every((c) => admits(c, players))) return refused("CATEGORY_MISMATCH");
          const mine = ticket({ players, categories, dupr: input.dupr, stretches, anytime });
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
        // While you wait: your availability on the days sent, and the queue
        // matched again with your place kept.
        setPlayQueueAvailability: (_source, { input }) => {
          const practising = isPractice(input.queueId);
          const view = () => (practising ? practiceView() : queueView());
          const refused = (message) => ({ errors: [{ message }], ticket: null, event: null, playQueue: view() });
          const mine = (practising ? ptickets : tickets).find((t) => t.players.some((p) => p.id === me.id));
          if (!mine) return refused("NOT_QUEUED");
          if (mine.players[0].id !== me.id) return refused("NOT_TICKET_OWNER");
          if (input.anytime) {
            mine.anytime = true;
            mine.windows = [];
          } else {
            const next = setDays(myWindows, input.days ?? []);
            if (!next.some((w) => Date.parse(w.endDate) - Math.max(Date.parse(w.startDate), Date.now()) >= 30 * MINUTE))
              return refused("TIME_REQUIRED");
            myWindows = next;
            mine.anytime = false;
            mine.windows = next;
          }
          let eventId = null;
          if (practising) {
            runPractice();
            eventId = mine.eventId ?? null;
          } else {
            eventId = runMatcher();
          }
          const after = view();
          return {
            errors: null,
            ticket: after.viewerTicket,
            event: eventId ? { id: eventId } : null,
            playQueue: after,
          };
        },
        leavePlayQueue: (_source, { queueId }) => {
          if (isPractice(queueId)) {
            const mine = ptickets.find((t) => t.players.some((p) => p.id === me.id));
            if (!mine) return { errors: [{ message: "NOT_QUEUED" }], playQueue: practiceView() };
            // Only the search stops: nobody is taken off the game.
            ptickets =
              mine.players[0].id === me.id
                ? ptickets.filter((t) => t !== mine)
                : ptickets.map((t) => (t === mine ? { ...t, players: t.players.filter((p) => p.id !== me.id) } : t));
            runPractice();
            return { errors: null, playQueue: practiceView() };
          }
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
