// Shared world for the invite and private-message scenarios (invited.mjs,
// invited-several.mjs, invite-host.mjs, messages.mjs). Not a scenario itself
// (leading underscore).
//
// You are Mika Sato. Aki Tanaka hosts Thursday Night Doubles and has invited
// you; you host Saturday Morning Drills and have invited Ken and Yui. The games
// fall on the next Thursday and Saturday in Tokyo, so they always lie ahead.
// With `moreGames`, the rest of your week fills in (see `moreGames` below):
// two more invitations, one to a full game, a game you're waitlisted on and
// a request waiting on its organizer.
//
// Private messages are stored as inbox items: topic "User_<owner>.inbox.direct"
// for one you received, "User_<owner>.sent.direct" for your own copy of one
// you sent, with a JSON payload (see src/lib/DirectMessage.res). An invite's
// note is a private message with context "rsvp_invited". As on the server,
// `viewer.inbox` lists notifications only (a message you received is one, your
// own sent copy is not), and `viewer.directMessages` returns conversations:
// a message row on /notifications opens /messages/<person>.
//
// The mutations below answer the way the server would, so inviting, replying,
// joining and leaving work on the page. Nothing is stored: a reload brings
// back the scenario's starting state.
import { signedInViewer, emptyConnection, topCourtDupr } from "./_shared.mjs";

const MINUTE = 60 * 1000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

// A Tokyo wall-clock time `days` after today, as ISO. Tokyo has no DST.
export function tokyoAt(days, hour, minute = 0) {
  const tokyoNow = new Date(Date.now() + 9 * HOUR);
  return new Date(
    Date.UTC(tokyoNow.getUTCFullYear(), tokyoNow.getUTCMonth(), tokyoNow.getUTCDate() + days, hour - 9, minute),
  ).toISOString();
}
const ago = (ms) => new Date(Date.now() - ms).toISOString();
// Today's date in Tokyo plus `days`, as YYYY-MM-DD.
const tokyoDate = (days) => new Date(Date.now() + 9 * HOUR + days * DAY).toISOString().slice(0, 10);
// Days from today to the next `weekday` in Tokyo (0 Sunday to 6 Saturday):
// 1 to 7, never today. Called per request, so a long-running server keeps up.
const daysUntil = (weekday) => ((weekday - new Date(Date.now() + 9 * HOUR).getUTCDay() + 6) % 7) + 1;
const SUNDAY = 0;
const MONDAY = 1;
const WEDNESDAY = 3;
const THURSDAY = 4;
const FRIDAY = 5;
const SATURDAY = 6;

// --- People ------------------------------------------------------------------

// mu/sigma on the app's internal scale; dupr on DUPR's.
function person(id, name, gender, { mu = 22, sigma = 4, dupr = null, bio = null, extra = {} } = {}) {
  return {
    id,
    lineUsername: name,
    fullName: name,
    picture: null,
    gender,
    locale: "en",
    biography: bio,
    selfRating: mu,
    dupr: dupr && {
      duprId: `D${id.slice(-4).toUpperCase()}`,
      doubles: dupr,
      singles: null,
      doublesReliable: true,
      singlesReliable: false,
      doublesReliability: 60,
      syncedAt: ago(3 * DAY),
    },
    rating: () => ({ id: `Rating_${id}`, mu, sigma, ordinal: mu - 3 * sigma }),
    eventRating: (_source, args) => ({ id: `EventRating_${id}_${args.eventId}`, mu, sigma, ordinal: mu - 3 * sigma }),
    stripeAccountId: null,
    stripeChargesEnabled: false,
    ...extra,
  };
}

export const me = person("User_mika", "Mika Sato", "female", {
  mu: 23.5,
  dupr: 3.6,
  bio: "Doubles most weeknights. Working on my third-shot drop.",
  extra: { email: "mika@example.com" },
});

export const cast = {
  aki: person("User_aki", "Aki Tanaka", "male", { mu: 25.5, dupr: 3.9, bio: "Runs the Thursday group at Shibaura." }),
  ken: person("User_ken", "Ken Watanabe", "male", { mu: 21.5, dupr: 3.4, bio: "New to Tokyo, looking for regular games." }),
  yui: person("User_yui", "Yui Nakamura", "female", { mu: 23, dupr: 3.6, bio: "Lefty. Happy to play any side." }),
  daniel: person("User_daniel", "Daniel Brooks", "male", { mu: 24, bio: "Visiting from Melbourne until the 20th." }),
  emma: person("User_emma", "Emma Clarke", "female", { mu: 23.4, dupr: 3.55, bio: "Former tennis player, two years of pickleball." }),
  haruto: person("User_haruto", "Haruto Kobayashi", "male", { mu: 24.2, dupr: 3.7, bio: "Weekend mornings work best for me." }),
  sora: person("User_sora", "Sora Yamamoto", "female", { mu: 20.5, sigma: 7, bio: null }),
  rina: person("User_rina", "Rina Matsumoto", "female", { mu: 22.8, dupr: 3.5 }),
  takeshi: person("User_takeshi", "Takeshi Ito", "male", { mu: 24.6, dupr: 3.75 }),
  lena: person("User_lena", "Lena Fischer", "female", { mu: 23.9 }),
  jun: person("User_jun", "Jun Sasaki", "male", { mu: 25.1, dupr: 3.85 }),
  noah: person("User_noah", "Noah Kim", "male", { mu: 22.2 }),
  saki: person("User_saki", "Saki Endo", "female", { mu: 24.4, dupr: 3.7 }),
};

const directory = Object.fromEntries([me, ...Object.values(cast)].map((p) => [p.id, p]));

// Everyone on your Saturday game, going or invited, before a scenario adds
// anyone (`saturdayAlsoGoing`).
const saturdayPlayers = [cast.rina, cast.takeshi, cast.ken, cast.yui];

// --- Events ------------------------------------------------------------------

const pickleball = { id: "Activity_pickleball", name: "Pickleball", slug: "pickleball" };

// listType: 0 going, 1 pending approval, 2 invited by the host, 4 an
// invitation declined (only an event's admins are sent these). Going RSVPs
// hold places in join order, so `hoursAgo` decides who is past the capacity.
function rsvp(eventKey, user, listType = 0, { hoursAgo = 48 } = {}) {
  return {
    id: `Rsvp_${eventKey}_${user.id}`,
    listType,
    joinTime: Date.now() - hoursAgo * HOUR,
    message: null,
    payment: null,
    user: { id: user.id },
    rating: { id: `Rating_${user.id}_${eventKey}`, mu: 22, sigma: 4, ordinal: 10 },
  };
}

const connection = (nodes) => ({ ...emptyConnection, edges: nodes.map((node) => ({ cursor: node.id, node })) });

// Your standing in an event, as the server judges it (Event.viewerRsvpStatus,
// the badge on your events list and the label in your calendar feed): a
// request or an invitation by its list type, a going RSVP by its place in join
// order against the capacity.
function standingOf(rsvps, maxRsvps) {
  const mine = rsvps.find((r) => r.user.id === me.id);
  if (!mine || mine.listType === 3) return null;
  if (mine.listType === 1) return "Pending";
  if (mine.listType === 2) return "Invited";
  const place = rsvps
    .filter((r) => r.listType === 0)
    .sort((a, b) => a.joinTime - b.joinTime)
    .findIndex((r) => r.user.id === me.id);
  return maxRsvps != null && place >= maxRsvps ? "Waitlist" : "Joined";
}

// What an organizer changed in place this session (updateEvent), by event
// id, laid over the event as built. Cleared when a scenario on this world is
// activated (its `reset`).
const eventEdits = {};
export function resetEventEdits() {
  for (const id of Object.keys(eventEdits)) delete eventEdits[id];
}

function event(key, built, rsvps) {
  const fields = { ...built, ...(eventEdits[`Event_${key}`] ?? {}) };
  return {
    id: `Event_${key}`,
    timezone: "Asia/Tokyo",
    listed: true,
    deleted: null,
    shadow: false,
    externalUrl: null,
    minRating: null,
    cancelDeadline: null,
    // Free, so joining skips the card step (a price above 0 asks for one).
    price: 0,
    chargesEnabled: false,
    viewerIsBanned: false,
    smartRsvpThreshold: null,
    club: null,
    activity: pickleball,
    tags: [],
    rsvps: connection(rsvps),
    viewerRsvpStatus: standingOf(rsvps, fields.maxRsvps),
    topCourtDupr: topCourtDupr(rsvps, fields.maxRsvps),
    ...fields,
  };
}

const venues = {
  shibaura: {
    id: "Location_shibaura",
    name: "Shibaura Sports Court",
    details: "Indoor, 4 courts on B1. Bring indoor shoes.",
    address: "3-2-1 Shibaura, Minato-ku, Tokyo",
    links: [],
    coords: { lat: 35.641, lng: 139.748 },
  },
  toyosu: {
    id: "Location_toyosu",
    name: "Toyosu Park Courts",
    details: "Outdoor, 2 courts by the water. Parking at the Toyosu Park lot.",
    address: "6-1 Toyosu, Koto-ku, Tokyo",
    links: [],
    coords: { lat: 35.652, lng: 139.794 },
  },
  ariake: {
    id: "Location_ariake",
    name: "Ariake Coliseum Courts",
    details: "Outdoor, 6 courts. Lights until 22:00.",
    address: "2-2-22 Ariake, Koto-ku, Tokyo",
    links: [],
    coords: { lat: 35.636, lng: 139.789 },
  },
  ebisu: {
    id: "Location_ebisu",
    name: "Ebisu Garden Gym",
    details: "Indoor, 3 courts on 4F. Showers available.",
    address: "4-20-3 Ebisu, Shibuya-ku, Tokyo",
    links: [],
    coords: { lat: 35.642, lng: 139.713 },
  },
  komazawa: {
    id: "Location_komazawa",
    name: "Komazawa Olympic Park Courts",
    details: "Outdoor, 4 courts beside the running track.",
    address: "1-1 Komazawa-koen, Setagaya-ku, Tokyo",
    links: [],
    coords: { lat: 35.625, lng: 139.661 },
  },
};

export const thursday = { key: "thursday-doubles", title: "Thursday Night Doubles" };
export const saturday = { key: "saturday-drills", title: "Saturday Morning Drills" };

// Aki's game; you hold an invite unless `viewerListType` says otherwise
// (null: you have no RSVP).
export function thursdayEvent({ viewerListType = 2 } = {}) {
  const going = [cast.aki, cast.lena, cast.jun, cast.noah, cast.saki, cast.takeshi];
  return event(
    thursday.key,
    {
      title: thursday.title,
      details: "Rotating partners, games to 11. Intermediate (3.0–4.0). Balls provided.",
      startDate: () => tokyoAt(daysUntil(THURSDAY), 19),
      endDate: () => tokyoAt(daysUntil(THURSDAY), 21),
      maxRsvps: 12,
      tags: ["rec"],
      viewerIsAdmin: false,
      owner: { id: cast.aki.id },
      location: venues.shibaura,
    },
    [
      ...going.map((u) => rsvp(thursday.key, u)),
      ...(viewerListType == null ? [] : [rsvp(thursday.key, me, viewerListType)]),
    ],
  );
}

// Your game: three going, Ken and Yui invited, three seats open; a scenario
// may put more people on the going list, and list invitations declined.
export function saturdayEvent({ alsoGoing = [], declined = [] } = {}) {
  return event(
    saturday.key,
    {
      title: saturday.title,
      details: "Drills for the first hour (dinks, drops, resets), then match play. 3.0–3.8.",
      startDate: () => tokyoAt(daysUntil(SATURDAY), 9),
      endDate: () => tokyoAt(daysUntil(SATURDAY), 11),
      maxRsvps: 8,
      viewerIsAdmin: true,
      owner: { id: me.id },
      location: venues.toyosu,
    },
    [
      rsvp(saturday.key, me),
      rsvp(saturday.key, cast.rina),
      rsvp(saturday.key, cast.takeshi),
      rsvp(saturday.key, cast.ken, 2),
      rsvp(saturday.key, cast.yui, 2),
      ...alsoGoing.map((p) => rsvp(saturday.key, p)),
      ...declined.map((p) => rsvp(saturday.key, p, 4)),
    ],
  );
}

// --- The rest of your week (`moreGames`) ----------------------------------

export const sunday = { key: "sunday-social", title: "Sunday Social Mixer" };
export const wednesday = { key: "wednesday-ladder", title: "Wednesday Ladder Night" };
export const friday = { key: "friday-open", title: "Friday Open Play" };
export const monday = { key: "monday-clinic", title: "Monday Third-Shot Clinic" };

// Someone else's game on the next `weekday`, `going` in join order (the host
// first), and you on it with `mine` ({ listType, hoursAgo }) unless null.
function othersGame(game, { host, weekday, hour, hours, max, venue, details, tags = [], going, mine, cancelHours = null }) {
  return event(
    game.key,
    {
      title: game.title,
      details,
      startDate: () => tokyoAt(daysUntil(weekday), hour),
      // tokyoAt takes whole hours; a game may end on the half hour.
      endDate: () => tokyoAt(daysUntil(weekday), Math.floor(hour + hours), Math.round(((hour + hours) % 1) * 60)),
      maxRsvps: max,
      tags,
      viewerIsAdmin: false,
      owner: { id: host.id },
      location: venue,
      // ms before the start, as Event.cancelDeadline.
      cancelDeadline: cancelHours == null ? null : cancelHours * HOUR,
    },
    [
      ...[host, ...going].map((u) => rsvp(game.key, u)),
      ...(mine == null ? [] : [rsvp(game.key, me, mine.listType, { hoursAgo: mine.hoursAgo ?? 30 })]),
    ],
  );
}

// Saki's mixer, plenty of room: you're invited, unless `invited` is false.
// `cancelHours` puts a cancellation deadline that many hours before it.
export const sundayEvent = ({ invited = true, cancelHours = null } = {}) =>
  othersGame(sunday, {
    host: cast.saki,
    weekday: SUNDAY,
    hour: 10,
    hours: 2,
    max: 16,
    venue: venues.komazawa,
    details: "All levels, partners rotate every game. Stay for coffee after.",
    tags: ["rec"],
    going: [cast.lena, cast.noah, cast.emma, cast.haruto],
    mine: invited ? { listType: 2 } : null,
    cancelHours,
  });

// Jun's ladder is full: you're invited, and accepting puts you on the
// waitlist, since an invitation holds no place.
export const wednesdayEvent = () =>
  othersGame(wednesday, {
    host: cast.jun,
    weekday: WEDNESDAY,
    hour: 19,
    hours: 2.5,
    max: 8,
    venue: venues.ariake,
    details: "Ladder format: win and move up a court. 3.5 and above.",
    going: [cast.aki, cast.takeshi, cast.saki, cast.haruto, cast.emma, cast.lena, cast.noah],
    mine: { listType: 2 },
  });

// Takeshi's open play filled up before you joined: you're seventh of six.
export const fridayEvent = () =>
  othersGame(friday, {
    host: cast.takeshi,
    weekday: FRIDAY,
    hour: 19,
    hours: 2,
    max: 6,
    venue: venues.ebisu,
    details: "Open play, winners stay on. Indoor shoes only.",
    going: [cast.jun, cast.lena, cast.noah, cast.saki, cast.aki],
    mine: { listType: 0, hoursAgo: 3 },
  });

// Lena's clinic takes requests: yours waits on her.
export const mondayEvent = () =>
  othersGame(monday, {
    host: cast.lena,
    weekday: MONDAY,
    hour: 20,
    hours: 1.5,
    max: 8,
    venue: venues.ebisu,
    details: "Drops and resets for 3.0–3.5 players. Lena approves each request.",
    going: [cast.emma, cast.noah, cast.haruto],
    mine: { listType: 1 },
  });

// --- Inbox -------------------------------------------------------------------

// A private message as an inbox row. `copy` is "received" (from them to you)
// or "sent" (your own copy). `minutes` is how long ago it was written. `seen`
// is the read receipt on a sent copy: the other person has read it.
export function directMessage({ id, copy, from, to, body, minutes, read = true, seen = false, about = null, invite = false, replyTo = null }) {
  const owner = copy === "received" ? to : from;
  return {
    id,
    topic: `${owner.id}.${copy === "received" ? "inbox" : "sent"}.direct`,
    payload: JSON.stringify({
      fromUserId: from.id,
      fromUserName: from.lineUsername,
      toUserId: to.id,
      toUserName: to.lineUsername,
      body,
      ...(replyTo ? { replyTo } : {}),
      ...(about ? { eventId: `Event_${about.key}`, eventName: about.title } : {}),
      ...(invite ? { context: "rsvp_invited" } : {}),
    }),
    createdAt: () => ago(minutes * MINUTE),
    isRead: read,
    isReadByRecipient: copy === "sent" && seen,
    // Not part of the schema: what the mutations below need to answer a reply.
    meta: { from, about, expired: false },
  };
}

// An event notification (src/components/molecules/NotificationRow.res).
export function eventNotice({ id, about, activityType, actor, minutes, read = true, details = null }) {
  return {
    id,
    topic: `${me.id}.inbox.${activityType}`,
    payload: JSON.stringify({
      eventId: ["Event", about.key],
      eventName: about.title,
      activityType,
      actorUserName: actor.lineUsername,
      ...(details ? { details } : {}),
    }),
    createdAt: () => ago(minutes * MINUTE),
    isRead: read,
    meta: {},
  };
}

// --- Mocks -------------------------------------------------------------------

// The candidates the invite tools offer on your Saturday game.
const availability = (user, intervals) => ({
  id: `AvailabilityDay_${user.id}`,
  activityId: pickleball.id,
  localDate: tokyoDate(daysUntil(SATURDAY)),
  updatedAt: ago(DAY),
  userId: user.id,
  user: { id: user.id },
  intervals,
});

const recommendation = (user, { availability, fit, strong = false, dupr, established = true, openInvites = 0, shortfall = 0, score }) => ({
  availability,
  fit,
  strong,
  score,
  shortfall,
  openInvites,
  nearestGoingDupr: 3.6,
  rating: { dupr, established, mu: 23, sigma: established ? 3 : 7, source: established ? "dupr" : "self" },
  user: { id: user.id },
});

/**
 * Builds a scenario's mocks. `inbox` is newest-first; `thursdayInvite` is your
 * RSVP on Aki's game (2 invited, 0 going, null none); `moreGames` adds the
 * rest of your week (Sunday, Monday, Wednesday and Friday above).
 */
export function worldMocks({
  inbox,
  thursdayInvite = 2,
  saturdayAlsoGoing = [],
  saturdayDeclined = [],
  moreGames = false,
  // Saki's Sunday mixer: whether you hold an invite, and its cancel window.
  sunday: sundayOptions = {},
}) {
  // The people you may write to first (User.viewerCanMessage): everyone on
  // your Saturday game, since you host it. Anyone else you can only answer.
  const yourPlayers = new Set([...saturdayPlayers, ...saturdayAlsoGoing].map((p) => p.id));
  const SATURDAY_ID = `Event_${saturday.key}`;
  const byId = Object.fromEntries(inbox.map((m) => [m.id, m]));
  const rows = () => inbox.map(({ meta, ...row }) => row);
  // As the server answers: your own sent copies are not notifications, and a
  // private message belongs to the conversation with whoever is on the other
  // side of it.
  const isDirect = (row) => row.topic.endsWith(".direct");
  const isSentCopy = (row) => row.topic.endsWith(".sent.direct");
  const counterpartOf = (row) => {
    const payload = JSON.parse(row.payload);
    return isSentCopy(row) ? payload.toUserId : payload.fromUserId;
  };
  const notifications = () => rows().filter((row) => !isSentCopy(row));
  const unread = notifications().filter((m) => !m.isRead).length;
  const events = {
    [`Event_${thursday.key}`]: () => thursdayEvent({ viewerListType: thursdayInvite }),
    [`Event_${saturday.key}`]: () => saturdayEvent({ alsoGoing: saturdayAlsoGoing, declined: saturdayDeclined }),
    ...(moreGames
      ? {
          [`Event_${sunday.key}`]: () => sundayEvent(sundayOptions),
          [`Event_${monday.key}`]: mondayEvent,
          [`Event_${wednesday.key}`]: wednesdayEvent,
          [`Event_${friday.key}`]: fridayEvent,
        }
      : {}),
  };

  return {
    Query: {
      viewer: {},
      event: (_source, args) => events[args.id]?.() ?? null,
      // Your own events list (/events), as the server builds it: every game
      // you hold an RSVP on or host, soonest first, each badged with your
      // standing.
      events: (_source, args) =>
        args.filters?.viewer
          ? connection(
              Object.values(events)
                .map((make) => make())
                .filter((e) => e.viewerRsvpStatus != null || e.owner.id === me.id)
                .sort((a, b) => a.startDate().localeCompare(b.startDate())),
            )
          : emptyConnection,
      // A person's profile (the conversation page and player page ask for it);
      // the User mock below fills it in.
      user: (_source, args) => (directory[args.id] ? { id: args.id } : null),
      availabilityUsersForDay: () => [
        availability(cast.haruto, [{ startHour: 8, endHour: 12 }]),
        availability(cast.emma, [{ startHour: 9, endHour: 11 }]),
        availability(cast.sora, [{ startHour: 14, endHour: 17 }]),
      ],
      inviteRecommendations: () => ({
        freeSeats: 3,
        femaleSeatsNeeded: 1,
        errors: null,
        recommendations: [
          recommendation(cast.emma, { availability: "available", fit: "balanced", dupr: 3.55, score: 0.94 }),
          recommendation(cast.haruto, { availability: "available", fit: "balanced", strong: true, dupr: 3.7, score: 0.9 }),
          recommendation(cast.saki, { availability: "unknown", fit: "balanced", dupr: 3.7, openInvites: 1, score: 0.71 }),
          recommendation(cast.sora, { availability: "unavailable", fit: "unbalanced", dupr: 3.1, established: false, shortfall: 0.3, score: 0.42 }),
        ],
      }),
    },
    Viewer: signedInViewer({
      userId: me.id,
      viewerMetadata: { id: `ViewerMetadata_${me.id}`, unreadInboxCount: unread },
      inbox: (_source, args) => connection(notifications().slice(0, args.first ?? 50)),
      // Newest first, like the inbox list it is cut from.
      directMessages: (_source, args) =>
        connection(
          rows().filter((row) => isDirect(row) && (args.withUserId == null || counterpartOf(row) === args.withUserId)),
        ),
    }),
    User: (source) =>
      directory[source.id] ? { ...directory[source.id], viewerCanMessage: yourPlayers.has(source.id) } : {},
    Mutation: {
      // The invite becomes an "invited" RSVP on the event.
      inviteToEvent: (_source, args) => ({
        errors: null,
        edge: {
          cursor: `Rsvp_${args.eventId}_${args.userId}`,
          node: { id: `Rsvp_${args.eventId.replace(/^Event_/, "")}_${args.userId}`, listType: 2, user: { id: args.userId }, rating: null },
        },
      }),
      // A reply answers a message you received, back to its sender.
      // A message that answers nothing may only start a conversation with
      // someone on your game. Written from its page (`eventId`), a message to
      // someone on it is about the game, as on the server; a reply written
      // anywhere else keeps the event of the message it answers.
      sendDirectMessage: (_source, { input }) => {
        const body = (input.body ?? "").trim();
        if (!body) return { errors: [{ message: "EMPTY_MESSAGE" }], message: null };
        let to, about, replyTo;
        if (input.replyToMessageId != null) {
          const original = byId[input.replyToMessageId];
          if (!original || original.meta.expired) return { errors: [{ message: "MESSAGE_NOT_FOUND" }], message: null };
          const organised = input.eventId === SATURDAY_ID && yourPlayers.has(original.meta.from.id);
          [to, about, replyTo] = [original.meta.from, organised ? saturday : original.meta.about, original.id];
        } else if (input.eventId != null && input.eventId !== SATURDAY_ID) {
          return { errors: [{ message: "REPLIES_ONLY" }], message: null };
        } else if (yourPlayers.has(input.recipientId)) {
          [to, about, replyTo] = [directory[input.recipientId], input.eventId != null ? saturday : null, null];
        } else {
          return { errors: [{ message: "REPLIES_ONLY" }], message: null };
        }
        const sent = directMessage({
          id: `DM_sent_${Date.now()}`,
          copy: "sent",
          from: me,
          to,
          body,
          minutes: 0,
          about,
          replyTo,
        });
        const { meta, ...message } = sent;
        return { errors: null, message: { ...message, createdAt: new Date().toISOString() } };
      },
      // Opening a conversation marks it read for the other person's receipt.
      // The inbox is separate, so the bell keeps its count.
      markDirectMessagesRead: () => ({ success: true, errors: null }),
      // Joining converts your invite into a going RSVP, under the same id. On
      // a full game that RSVP is past the capacity: you're waitlisted.
      joinEvent: (_source, args) => {
        const game = events[args.eventId]?.();
        const others = (game?.rsvps.edges ?? []).filter((e) => e.node.listType === 0 && e.node.user.id !== me.id);
        const full = game?.maxRsvps != null && others.length >= game.maxRsvps;
        return {
          errors: null,
          edge: {
            cursor: "joined",
            // joinTime: the leave grace past the cancel deadline runs from it.
            node: { id: `Rsvp_${args.eventId.replace(/^Event_/, "")}_${me.id}`, listType: 0, joinTime: Date.now(), user: { id: me.id }, rating: null },
          },
          event: { id: args.eventId, viewerRsvpStatus: full ? "Waitlist" : "Joined" },
        };
      },
      // Edit in place: updateEvent replaces the event's editable fields, as
      // the server does, and they stay until the scenario is activated again.
      updateEvent: (_source, { eventId, input }) => {
        eventEdits[eventId] = {
          title: input.title,
          details: input.details ?? null,
          tags: input.tags ?? [],
          maxRsvps: input.maxRsvps ?? null,
          minRating: input.minRating ?? null,
        };
        return { errors: null, rsvps: [], event: events[eventId]?.() ?? null };
      },
      // Declining keeps the RSVP (as declined, for the event's admins) but
      // drops it from your view of the event, and your standing with it.
      declineInvite: (_source, args) => ({
        errors: null,
        rsvpIds: [`Rsvp_${args.eventId.replace(/^Event_/, "")}_${me.id}`],
        event: { id: args.eventId, viewerRsvpStatus: null },
      }),
      leaveEvent: (_source, args) => ({
        errors: null,
        eventIds: [`Rsvp_${args.eventId.replace(/^Event_/, "")}_${me.id}`],
        event: { id: args.eventId, viewerRsvpStatus: null },
      }),
    },
  };
}

// Marks a message as too old to answer: the server has cleared it out.
export function expired(message) {
  return { ...message, meta: { ...message.meta, expired: true } };
}
