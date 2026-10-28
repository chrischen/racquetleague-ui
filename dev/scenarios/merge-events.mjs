import { signedInViewer, emptyConnection, topCourtDupr } from "./_shared.mjs";
import { cast, me, tokyoAt } from "./_invites-world.mjs";

// Merging a club's events (ClubEventsList's "Select to merge", ClubEventsMerge)
// and what a merge leaves on event pages (EventMergeNotes, EventBookings).
//
// You are Mika Sato, a full member of Shibaura Pickleball Club, so its schedule
// at /clubs/shibaura-pc/events offers "Select to merge". Tomorrow is set up so
// every state of the merge bar, its title chooser and its Undo can be reached:
//
//   17:00–18:00  Advanced Drills · Court 1   Jun's, 4.0+; above your level
//   18:00–19:00  Open Play · Court 3   yours
//   19:00–20:00  Open Play · Court 4   Aki's; back to back with Court 3
//   19:00–20:00  Open Play · Court 5   Ken's; at the same time as Court 4
//   20:00–21:00  Open Play · Court 6   Aki's; Takeshi was charged for it
//   21:30–22:30  Late Session          a gap after Court 6
//   18:00–20:00  Beginner Clinic       at Toyosu, another venue
//   19:00–21:00  Badminton Night       another sport
//   18:00–19:00  Open Play · Court 2   cancelled, so not selectable
//
// Courts 3 and 4 merge into a new 18:00–20:00 event for 6 players; adding
// Court 5 makes it 12 (they overlap). Their titles differ, so Merge first asks
// whose title and settings it takes. Court 4 is priced, with cards saved but
// nobody charged, so it merges; Court 6 answers COLLECTED_PAYMENTS, as the
// server does once the organizer has charged someone, until it's refunded
// events. After a merge the schedule offers Undo for a while, and the merged
// event's page offers Undo merge (refused with MERGE_IN_USE once you join it).
//
// Advanced Drills requires a 4.0 rating, which you don't have: its page shows
// the level restriction (joining would put you on the pending list), and the
// schedule's level filter at 4.0 lists it alone. A court you booked at that
// time wouldn't join it automatically (the import never groups a booking
// into an event that would hold its booker), but as a full member you merge
// it by hand all the same — you could edit the restriction away anyway.
// As the basis, it places Court 3's players as new RSVPs: below its level,
// they go on its pending list (and back on Court 3, confirmed, if the merge
// is undone). With Court 3 as the basis Jun's players come straight on; the
// 4.0+ stays with its hidden event.
//
// The day after, Doubles Night is a merge from before merges could be undone:
// Doubles Night · Court 2 was merged into it in place. /events/Event_doubles-night
// lists both courts' bookings (a cancelled one struck through) and the event
// merged in, without Undo merge; /events/Event_doubles-night-court-2 leads
// there, and ?stay=1 keeps the old page, with its note.
//
// A merge works as on the server (src/rl/event/Merge.re): it makes a new event
// with the basis's title, host and settings, spanning all their times, with
// the most capacity in use at once and the basis's details followed by the
// others'. Each person's best place is copied onto it; the events are hidden
// (out of the schedule, leading to it) and keep their places and bookings,
// which the new event's page lists. A copy from an event other than the basis
// is placed as a new RSVP: below its level, pending. Undoing deletes the new
// event and its copies and brings the events back as they were, unless
// someone joined or left the new event since.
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

// One event as the world holds it. `charged` (whom the organizer has
// charged for it) isn't in the schema; it's what the merge's payment check
// reads. A level tag ("4.0+") sets the minimum rating, as the create form
// does.
function event(key, { title, day = 1, from, to, host, location = shibaura, activity = pickleball, going = [], cap = 6, details = "", price = 0, tags = [], cancelled = false, charged = [], bookings = [], mergedInto = null, mergedFrom = [], mergedAt = null }) {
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
    charged: charged.map((user) => user.id),
    bookings,
    mergedInto,
    mergedFrom,
    mergedAt,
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
      charged: [cast.takeshi],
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

// The basis's details first, then the others' in start order; empty ones and
// text already there are skipped.
function combineDetails(ordered) {
  const parts = [];
  for (const e of ordered) {
    const text = (e.details ?? "").trim();
    if (text && !parts.some((p) => p.includes(text))) parts.push(text);
  }
  return parts.join("\n\n");
}

// The join gate (src/rl/event/Admission.re) for one person at an event with
// these settings, as the merged event places those who move onto it: its
// host is admitted; otherwise its level is compared with their rating at one
// sigma (League.EffectiveRating), and Smart RSVP holds everyone. Club members
// are exempt from a price here (the club takes no card payments).
function holds(settings, userId) {
  if (settings.host.id === userId) return false;
  if (settings.minRating != null) {
    const { mu, sigma } = directory[userId].rating();
    if (mu - sigma < settings.minRating) return true;
  }
  return settings.smartRsvpThreshold != null;
}

// Which of a person's places is copied (Merge.Rsvp.precedence): going over
// pending over invited, then the earlier join, then the basis's.
const rank = ({ r, from }, basis) => [r.listType, r.joinTime, from === basis ? 0 : 1];
const byRank = (basis) => (a, b) => {
  const [x, y] = [rank(a, basis), rank(b, basis)];
  for (let i = 0; i < x.length; i++) if (x[i] !== y[i]) return x[i] - y[i];
  return 0;
};

let mergeSeq = 0;

// mergeEvents, with the server's checks in its order.
function merge({ eventIds, basisEventId }) {
  const fail = (message) => ({ event: null, errors: [{ message }] });
  const ids = [...new Set([...eventIds, basisEventId])];
  if (ids.length < 2) return fail("TOO_FEW");
  const selected = ids.map((id) => events.get(id));
  if (selected.some((e) => e == null || e.deleted != null || e.mergedInto != null)) return fail("UNAVAILABLE");
  if (new Set(selected.map((e) => e.location.id)).size > 1) return fail("DIFFERENT_VENUE");
  if (new Set(selected.map((e) => e.activity.id)).size > 1) return fail("DIFFERENT_SPORT");
  if (!contiguous(selected)) return fail("NOT_CONTIGUOUS");
  // A collected payment can't be copied: refund it first.
  if (selected.some((e) => e.charged.length > 0)) return fail("COLLECTED_PAYMENTS");

  const basis = events.get(basisEventId);
  const others = selected.filter((e) => e !== basis).sort(byStart);
  const start = selected.map((e) => e.startDate).sort((a, b) => ms(a) - ms(b))[0];
  // The new event takes the basis's title and host at the earliest start; the
  // parts are hidden, so only a live event elsewhere can be its twin.
  const twin = [...events.values()].some(
    (e) =>
      !selected.includes(e) && e.deleted == null && e.host.id === basis.host.id && e.title === basis.title &&
      e.startDate === start && e.location.id === basis.location.id,
  );
  if (twin) return fail("TWIN_EXISTS");

  const now = new Date().toISOString();
  const key = `merged-${++mergeSeq}`;
  // Each person's best place is copied (the originals stay on the hidden
  // events); a copy from another event is placed by the basis's gate.
  const byPerson = new Map();
  for (const from of selected)
    for (const r of from.rsvps) byPerson.set(r.user.id, [...(byPerson.get(r.user.id) ?? []), { r, from }]);
  const copies = [...byPerson.values()].map((own) => {
    const { r, from } = [...own].sort(byRank(basis))[0];
    const held = r.listType === 0 && from !== basis && holds(basis, r.user.id);
    return { ...r, id: `${r.id}_copy_${key}`, listType: held ? 1 : r.listType };
  });
  const made = {
    ...event(key, { title: basis.title, from: 0, to: 0, host: basis.host }),
    startDate: start,
    endDate: selected.map((e) => e.endDate).sort((a, b) => ms(b) - ms(a))[0],
    location: basis.location,
    activity: basis.activity,
    rsvps: copies,
    maxRsvps: peakCapacity(selected),
    details: combineDetails([basis, ...others]),
    price: basis.price,
    tags: basis.tags,
    minRating: basis.minRating,
    smartRsvpThreshold: basis.smartRsvpThreshold,
    charged: [],
    mergedFrom: [...selected].sort(byStart).map((e) => e.id),
    mergedAt: now,
  };
  events.set(made.id, made);
  for (const e of selected) Object.assign(e, { deleted: now, mergedInto: made.id });
  return { event: { id: made.id }, errors: null };
}

// unmergeEvents, with the server's checks.
function unmerge({ eventId }) {
  const fail = (message) => ({ events: [], errors: [{ message }] });
  const made = events.get(eventId);
  if (made == null) return fail("UNAVAILABLE");
  if (made.mergedAt == null) return fail("NOT_UNDOABLE");
  const parts = made.mergedFrom.map((id) => events.get(id));
  // Everyone the merge copied, and nobody else: anyone who joined or left
  // since makes it a different event now, as does a charge on it.
  const copied = new Set(parts.flatMap((p) => p.rsvps.map((r) => r.user.id)));
  const onIt = new Set(made.rsvps.map((r) => r.user.id));
  const changed = onIt.size !== copied.size || [...onIt].some((id) => !copied.has(id));
  if (made.deleted != null || made.mergedInto != null || changed || made.charged.length > 0) {
    return fail("MERGE_IN_USE");
  }
  const twin = parts.some((p) =>
    [...events.values()].some(
      (e) =>
        e !== made && !parts.includes(e) && e.deleted == null && e.host.id === p.host.id && e.title === p.title &&
        e.startDate === p.startDate && e.location.id === p.location.id,
    ),
  );
  if (twin) return fail("TWIN_EXISTS");
  for (const p of parts) Object.assign(p, { deleted: p.deleted === made.mergedAt ? null : p.deleted, mergedInto: null });
  events.delete(made.id);
  return { events: [...parts].sort(byStart).map((p) => ({ id: p.id })), errors: null };
}

// An event's bookings: its own and those of every event merged into it.
function bookingsOf(e) {
  return [e, ...e.mergedFrom.map((id) => events.get(id)).filter(Boolean)]
    .flatMap((x) => (x === e ? x.bookings : bookingsOf(x)))
    .sort((a, b) => ms(a.startDate) - ms(b.startDate));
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
    externalUrl: bookingsOf(e)[0]?.url ?? null,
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
    viewerRsvpStatus: standingOf(e),
    topCourtDupr: topCourtDupr(e.rsvps, e.maxRsvps),
    rsvps: connection(e.rsvps),
    bookings: bookingsOf(e),
    mergedInto: e.mergedInto && { id: e.mergedInto },
    mergedFrom: e.mergedFrom.map((id) => ({ id })),
    mergedAt: e.mergedAt,
  };
}

// Your standing in an event, as the server judges it (Event.viewerRsvpStatus):
// a request or invite by its list type, a going RSVP by its place in join
// order against the capacity.
function standingOf(e) {
  const mine = e.rsvps.find((r) => r.user.id === me.id);
  if (!mine || mine.listType === 3) return null;
  if (mine.listType === 1) return "Pending";
  if (mine.listType === 2) return "Invited";
  const place = e.rsvps
    .filter((r) => (r.listType ?? 0) === 0)
    .sort((a, b) => a.joinTime - b.joinTime)
    .findIndex((r) => r.user.id === me.id);
  return e.maxRsvps != null && place >= e.maxRsvps ? "Waitlist" : "Joined";
}

const club = {
  id: CLUB_ID,
  name: "Shibaura Pickleball Club",
  slug: SLUG,
  description: "Weeknight open play and weekend doubles at Shibaura Sports Court.",
  shareLink: null,
  defaultActivity: pickleball,
  eventsForwardingAddress: `${SLUG}@pkuru.com`,
  eventsInboxAddress: `${SLUG}.3f9a1c@pkuru.com`,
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
    "You're a full member of Shibaura Pickleball Club: merge its events at /clubs/shibaura-pc/events (back to back, overlapping, a gap, another venue or sport, a payment conflict, a 4.0+ event that puts movers on its pending list) and undo the merge, see a merge from before undo existed at /events/Event_doubles-night, and the club's two booking emails at /clubs/shibaura-pc. Merges are kept until you activate the scenario again.",
  start: "/clubs/shibaura-pc/events",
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
      unmergeEvents: (_source, args) => unmerge(args),
    },
  },
};
