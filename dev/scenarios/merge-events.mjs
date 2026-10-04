import { signedInViewer, emptyConnection } from "./_shared.mjs";
import { cast, me, tokyoAt } from "./_invites-world.mjs";

// Merging a club's events (ClubEventsList's "Select to merge", ClubEventsMerge)
// and what a merge leaves on event pages (EventMergeNotes, EventBookings).
//
// You are Mika Sato, a full member of Shibaura Pickleball Club, so its schedule
// at /clubs/shibaura-pc/events offers "Select to merge". Tomorrow is set up so
// every state of the merge bar and dialog can be reached:
//
//   17:00–18:00  Advanced Drills · Court 1   Jun's, 4.0+; above your level
//   18:00–19:00  Open Play · Court 3   yours
//   19:00–20:00  Open Play · Court 4   Aki's; back to back with Court 3
//   19:00–20:00  Open Play · Court 5   Ken's; at the same time as Court 4
//   20:00–21:00  Open Play · Court 6   Aki's; Takeshi paid for it and Court 4
//   21:30–22:30  Late Session          a gap after Court 6
//   18:00–20:00  Beginner Clinic       at Toyosu, another venue
//   19:00–21:00  Badminton Night       another sport
//   18:00–19:00  Open Play · Court 2   cancelled, so not selectable
//
// Courts 3 and 4 merge into 18:00–20:00 for 6 players; adding Court 5 makes it
// 12 (they overlap). Court 4 with Court 6 answers PAYMENT_CONFLICT, as the
// server does when someone has paid for two of the events.
//
// Advanced Drills requires a 4.0 rating, which you don't have: its page shows
// the level restriction (joining would put you on the pending list), and the
// schedule's level filter at 4.0 lists it alone. A court you booked at that
// time wouldn't join it automatically (the import never groups a booking
// into an event that would hold its booker), but as a full member you merge
// it by hand all the same — you could edit the restriction away anyway.
// Kept, it places Court 3's players as new RSVPs: below its level, they go
// on its pending list. Keep Court 3 instead and Jun's players come straight
// on; the 4.0+ goes with the absorbed event.
//
// The day after, Doubles Night is an earlier merge: Doubles Night · Court 2
// was merged into it. /events/Event_doubles-night lists both courts' bookings
// (a cancelled one struck through) and the event merged in;
// /events/Event_doubles-night-court-2 leads there, and ?stay=1 keeps the old
// page, with its note.
//
// A merge works as on the server (src/rl/event/Merge.re): the kept event spans
// all their times, its capacity is the most in use at once, its details come
// first and the others' follow, players and bookings move to it, and the
// others drop out of the schedule and lead to it. It keeps its host and its
// settings, and places whoever moves onto it as a new RSVP: players below
// its level go on its pending list.
//
// Unlike the other mock scenarios, merges are kept: in the dev server's memory,
// shared by every browser using this scenario, until it is activated again
// (/__dev/scenario/merge-events), the server restarts or this file changes.

const HOUR = 60 * 60 * 1000;
const SLUG = "shibaura-pc";
const CLUB_ID = "Club_shibaura-pc";

const pickleball = { id: "Activity_pickleball", name: "Pickleball", slug: "pickleball" };

// The app's internal rating (mu) for a DUPR level: the same line as
// Rating.duprToMu, which the create form uses to derive minRating from a
// level tag such as "4.0+".
const duprToMu = (dupr) => (dupr - 3.539018142582235) / 0.038187317186283626 + 25;
// Level tags, lowest first, with their DUPR value; the level filter keeps
// events tagged at or above the requested level.
const levelTags = ["2.5+", "3.0+", "3.5+", "4.0+", "4.5+", "5.0+"];
const levelOf = (tag) => Number(tag.slice(0, -1));
const levelTagOf = (e) => e.tags.find((tag) => levelTags.includes(tag));
const badminton = { id: "Activity_badminton", name: "Badminton", slug: "badminton" };

const shibaura = {
  id: "Location_shibaura",
  name: "Shibaura Sports Court",
  details: "Indoor, 6 courts on B1. Bring indoor shoes.",
  address: "3-2-1 Shibaura, Minato-ku, Tokyo",
  links: [],
  coords: { lat: 35.641, lng: 139.748 },
};
const toyosu = {
  id: "Location_toyosu",
  name: "Toyosu Park Courts",
  details: "Outdoor, 2 courts by the water.",
  address: "6-1 Toyosu, Koto-ku, Tokyo",
  links: [],
  coords: { lat: 35.652, lng: 139.794 },
};

const directory = Object.fromEntries([me, ...Object.values(cast)].map((p) => [p.id, p]));

// `hour` may be fractional: 21.5 is 21:30.
const at = (day, hour) => tokyoAt(day, Math.floor(hour), Math.round((hour % 1) * 60));
const connection = (nodes) => ({ ...emptyConnection, edges: nodes.map((node) => ({ cursor: node.id, node })) });

function rsvp(key, user) {
  return {
    id: `Rsvp_${key}_${user.id}`,
    listType: 0,
    joinTime: Date.now() - 2 * 24 * HOUR,
    message: null,
    payment: null,
    user: { id: user.id },
    rating: { id: `Rating_${user.id}_${key}`, mu: 22, sigma: 4, ordinal: 10 },
  };
}

// A court booking, as imported from a booking email. `.example` keeps the
// links off real sites; the card still names the site "Picklr".
function booking(court, day, from, to, { by, ref, cancelled = false }) {
  return {
    court,
    startDate: at(day, from),
    endDate: at(day, to),
    provider: "picklr",
    reference: ref,
    url: `https://picklr.example/reservations/${ref}`,
    bookedBy: { id: by.id },
    cancelled,
  };
}

// One event as the world holds it. `paid` (who has paid for it) isn't in the
// schema; it's what the merge's payment check reads. A level tag ("4.0+")
// sets the minimum rating, as the create form does.
function event(key, { title, day = 1, from, to, host, location = shibaura, activity = pickleball, going = [], cap = 6, details = "", price = 0, tags = [], cancelled = false, paid = [], bookings = [], mergedInto = null, mergedFrom = [] }) {
  const level = tags.find((tag) => levelTags.includes(tag));
  return {
    id: `Event_${key}`,
    key,
    title,
    startDate: at(day, from),
    endDate: at(day, to),
    host,
    location,
    activity,
    rsvps: going.map((user) => rsvp(key, user)),
    maxRsvps: cap,
    details,
    price,
    tags,
    minRating: level ? duprToMu(levelOf(level)) : null,
    smartRsvpThreshold: null,
    deleted: cancelled ? new Date(Date.now() - 3 * HOUR).toISOString() : null,
    paid: paid.map((user) => user.id),
    bookings,
    mergedInto,
    mergedFrom,
  };
}

function startingEvents() {
  const rotating = "Rotating partners, games to 11. Balls provided.";
  return [
    event("advanced-drills", {
      title: "Advanced Drills · Court 1",
      from: 17,
      to: 18,
      host: cast.jun,
      going: [cast.jun, cast.takeshi, cast.saki],
      cap: 4,
      tags: ["4.0+"],
      details: "Third-shot drops and resets, then games. 4.0 and up.",
      bookings: [booking("Court 1", 1, 17, 18, { by: cast.jun, ref: "RESC1E5A08" })],
    }),
    event("court-3", {
      title: "Open Play · Court 3",
      from: 18,
      to: 19,
      host: me,
      going: [me, cast.lena, cast.jun, cast.noah],
      details: rotating,
      bookings: [booking("Court 3", 1, 18, 19, { by: me, ref: "RESC3A7F21" })],
    }),
    event("court-4", {
      title: "Open Play · Court 4",
      from: 19,
      to: 20,
      host: cast.aki,
      going: [cast.aki, cast.saki, cast.takeshi, cast.rina],
      details: "Intermediate, 3.0–3.8. Court fee split four ways.",
      price: 1000,
      paid: [cast.saki, cast.takeshi],
      bookings: [booking("Court 4", 1, 19, 20, { by: cast.aki, ref: "RESC4B9E02" })],
    }),
    event("court-5", {
      title: "Open Play · Court 5",
      from: 19,
      to: 20,
      host: cast.ken,
      going: [cast.ken, cast.yui, cast.emma],
      // The same note as Court 3's: a merge keeps it once.
      details: rotating,
      bookings: [booking("Court 5", 1, 19, 20, { by: cast.ken, ref: "RESC5D3317" })],
    }),
    event("court-6", {
      title: "Open Play · Court 6",
      from: 20,
      to: 21,
      host: cast.aki,
      going: [cast.aki, cast.takeshi, cast.haruto],
      details: "Intermediate, 3.0–3.8. Court fee split four ways.",
      price: 1000,
      paid: [cast.takeshi],
    }),
    event("late-session", { title: "Late Session", from: 21.5, to: 22.5, host: cast.jun, going: [cast.jun, cast.noah] }),
    event("beginner-clinic", {
      title: "Beginner Clinic",
      from: 18,
      to: 20,
      host: cast.yui,
      location: toyosu,
      going: [cast.yui, cast.sora],
      cap: 8,
    }),
    event("badminton-night", {
      title: "Badminton Night",
      from: 19,
      to: 21,
      host: cast.daniel,
      activity: badminton,
      going: [cast.daniel],
      cap: 8,
    }),
    event("court-2", { title: "Open Play · Court 2", from: 18, to: 19, host: cast.ken, cancelled: true }),
    // An earlier merge, the day after.
    event("doubles-night", {
      day: 2,
      title: "Doubles Night · Courts 1 & 2",
      from: 19,
      to: 21,
      host: me,
      cap: 12,
      going: [me, cast.aki, cast.yui, cast.ken, cast.saki, cast.takeshi, cast.lena],
      details: "Doubles, 3.0–4.0. Balls provided.\n\nCourt 2 is the one by the window.",
      mergedFrom: ["Event_doubles-night-court-2"],
      bookings: [
        booking("Court 1", 2, 19, 21, { by: me, ref: "RESD1C4410" }),
        booking("Court 2", 2, 19, 21, { by: cast.aki, ref: "RESD2E8833" }),
        booking("Court 2", 2, 21, 22, { by: cast.aki, ref: "RESD2F1290", cancelled: true }),
      ],
    }),
    event("doubles-night-court-2", {
      day: 2,
      title: "Doubles Night · Court 2",
      from: 19,
      to: 21,
      host: cast.aki,
      cancelled: true,
      details: "Court 2 is the one by the window.",
      mergedInto: "Event_doubles-night",
    }),
  ];
}

let events;
function reset() {
  events = new Map(startingEvents().map((e) => [e.id, e]));
}
reset();

const ms = (iso) => new Date(iso).getTime();
const byStart = (a, b) => ms(a.startDate) - ms(b.startDate) || a.key.localeCompare(b.key);

// The schedule: what the server lists, so merged-in events are left out. A
// level filter keeps the events tagged at or above it; untagged ones are "all
// level" and don't match, as on the server.
const schedule = ({ level = null } = {}) =>
  [...events.values()]
    .filter((e) => e.mergedInto == null)
    .filter((e) => level == null || (levelTagOf(e) != null && levelOf(levelTagOf(e)) >= level - 0.001))
    .sort(byStart);

// The most capacity in use at once; ends before starts at the same moment,
// so back-to-back events don't add up.
function peakCapacity(selected) {
  const points = selected.flatMap((e) => [
    [ms(e.startDate), e.maxRsvps],
    [ms(e.endDate), -e.maxRsvps],
  ]);
  points.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  let running = 0;
  let peak = 0;
  for (const [, delta] of points) peak = Math.max(peak, (running += delta));
  return peak;
}

// Sorted by start, each begins no later than the latest end so far.
function contiguous(selected) {
  let latestEnd = null;
  for (const e of [...selected].sort(byStart)) {
    if (latestEnd != null && ms(e.startDate) > latestEnd) return false;
    latestEnd = Math.max(latestEnd ?? 0, ms(e.endDate));
  }
  return true;
}

// The kept event's details first, then the others' in start order; empty
// ones and text already there are skipped.
function combineDetails(ordered) {
  const parts = [];
  for (const e of ordered) {
    const text = (e.details ?? "").trim();
    if (text && !parts.some((p) => p.includes(text))) parts.push(text);
  }
  return parts.join("\n\n");
}

// The join gate (src/rl/event/Admission.re) for one person at one event, as
// the kept event places those who move onto it: the host and anyone already
// on it are admitted; otherwise its level is compared with their rating at
// one sigma (League.EffectiveRating), and Smart RSVP holds everyone. Club
// members are exempt from a price here (the club takes no card payments).
function hold(e, userId) {
  if (e.host.id === userId || e.rsvps.some((r) => r.user.id === userId)) return null;
  if (e.minRating != null) {
    const { mu, sigma } = directory[userId].rating();
    if (mu - sigma < e.minRating) return "HELD_LEVEL";
  }
  if (e.smartRsvpThreshold != null) return "HELD_SMART";
  return null;
}

// mergeEvents, with the server's checks in its order.
function merge({ eventIds, keepEventId }) {
  const fail = (message) => ({ event: null, errors: [{ message }] });
  const ids = [...new Set([...eventIds, keepEventId])];
  if (ids.length < 2) return fail("TOO_FEW");
  const selected = ids.map((id) => events.get(id));
  if (selected.some((e) => e == null || e.deleted != null || e.mergedInto != null)) return fail("UNAVAILABLE");
  if (new Set(selected.map((e) => e.location.id)).size > 1) return fail("DIFFERENT_VENUE");
  if (new Set(selected.map((e) => e.activity.id)).size > 1) return fail("DIFFERENT_SPORT");
  if (!contiguous(selected)) return fail("NOT_CONTIGUOUS");
  const payers = selected.flatMap((e) => e.paid);
  if (new Set(payers).size < payers.length) return fail("PAYMENT_CONFLICT");

  const keep = events.get(keepEventId);
  const absorbed = selected.filter((e) => e !== keep).sort(byStart);
  const start = selected.map((e) => e.startDate).sort((a, b) => ms(a) - ms(b))[0];
  // The kept event keeps its host, so it must not come to duplicate an
  // absorbed event of theirs.
  if (absorbed.some((e) => e.host.id === keep.host.id && e.title === keep.title && e.startDate === start)) {
    return fail("OWNER_CONFLICT");
  }
  // Someone on two of them keeps the place they already have on the kept one.
  // Each confirmed mover is placed by the kept event's gate: held ones go
  // on its pending list.
  const onKeep = new Set(keep.rsvps.map((r) => r.user.id));
  const moved = absorbed
    .flatMap((e) => e.rsvps)
    .filter((r) => !onKeep.has(r.user.id) && onKeep.add(r.user.id))
    .map((r) => (r.listType === 0 && r.user.id !== keep.host.id && hold(keep, r.user.id) ? { ...r, listType: 1 } : r));
  Object.assign(keep, {
    startDate: start,
    endDate: selected.map((e) => e.endDate).sort((a, b) => ms(b) - ms(a))[0],
    maxRsvps: peakCapacity(selected),
    details: combineDetails([keep, ...absorbed]),
    rsvps: [...keep.rsvps, ...moved],
    paid: [...new Set(payers)],
    bookings: [...keep.bookings, ...absorbed.flatMap((e) => e.bookings)].sort(
      (a, b) => ms(a.startDate) - ms(b.startDate),
    ),
    mergedFrom: [...keep.mergedFrom, ...absorbed.map((e) => e.id)],
  });
  const now = new Date().toISOString();
  for (const e of absorbed) Object.assign(e, { deleted: now, mergedInto: keep.id, rsvps: [], bookings: [] });
  return { event: { id: keep.id }, errors: null };
}

// An event as the API answers it. You're a full member, so you manage every
// club event.
function view(e) {
  return {
    id: e.id,
    title: e.title,
    details: e.details,
    startDate: e.startDate,
    endDate: e.endDate,
    timezone: "Asia/Tokyo",
    maxRsvps: e.maxRsvps,
    price: e.price,
    listed: true,
    shadow: false,
    deleted: e.deleted,
    externalUrl: e.bookings[0]?.url ?? null,
    minRating: e.minRating,
    cancelDeadline: null,
    chargesEnabled: false,
    viewerIsBanned: false,
    smartRsvpThreshold: e.smartRsvpThreshold,
    tags: e.tags,
    activity: e.activity,
    location: e.location,
    club: { id: CLUB_ID },
    owner: { id: e.host.id },
    viewerIsAdmin: true,
    viewerHasRsvp: e.rsvps.some((r) => r.user.id === me.id),
    rsvps: connection(e.rsvps),
    bookings: e.bookings,
    mergedInto: e.mergedInto && { id: e.mergedInto },
    mergedFrom: e.mergedFrom.map((id) => ({ id })),
  };
}

const club = {
  id: CLUB_ID,
  name: "Shibaura Pickleball Club",
  slug: SLUG,
  description: "Weeknight open play and weekend doubles at Shibaura Sports Court.",
  shareLink: null,
  defaultActivity: pickleball,
  viewerMembership: {
    id: "Mb_mika_shibaura",
    isAdmin: true,
    isOwner: false,
    status: "Active",
    user: { id: me.id },
    club: { id: CLUB_ID },
  },
  events: (_source, args) => connection(schedule({ level: args.filters?.level }).map((e) => ({ id: e.id }))),
};

export default {
  description:
    "You're a full member of Shibaura Pickleball Club: merge its events at /clubs/shibaura-pc/events (back to back, overlapping, a gap, another venue or sport, a payment conflict, a 4.0+ event that puts movers on its pending list), and see an earlier merge at /events/Event_doubles-night. Merges are kept until you activate the scenario again.",
  reset,
  mocks: {
    Query: {
      viewer: {},
      club: (_source, args) => (args.slug === SLUG ? { id: CLUB_ID } : null),
      event: (_source, args) => (events.has(args.id) ? { id: args.id } : null),
      node: (_source, args) =>
        args.id === CLUB_ID
          ? { __typename: "Club", id: CLUB_ID }
          : events.has(args.id)
            ? { __typename: "Event", id: args.id }
            : null,
    },
    Viewer: signedInViewer({
      userId: me.id,
      clubs: connection([{ id: CLUB_ID }]),
      adminClubs: connection([{ id: CLUB_ID }]),
    }),
    Club: (source) => (source.id === CLUB_ID ? club : {}),
    Event: (source) => (events.has(source.id) ? view(events.get(source.id)) : {}),
    User: (source) => directory[source.id] ?? {},
    Mutation: {
      mergeEvents: (_source, args) => merge(args.input),
    },
  },
};
