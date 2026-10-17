// Shared world for the club notification scenarios (club-notified.mjs,
// notify-club.mjs). Not a scenario itself (leading underscore).
//
// Shibaura Pickleball Club: Aki owns it, and everyone in the invites world is
// a member (people from _invites-world.mjs). An event's creator, or the club's
// owner or a full member, can tell the club's members about a club event with
// "Notify club" on its page (ClubNotifyButton), at most once every three days,
// with an optional note. Members who aren't on the event get it in their
// notifications (NotificationRow's "Club Event" row), and by push or email; the
// email's unsubscribe link is the club's page, since leaving the club is the
// only way to stop them.
//
// `role` picks who you are:
// - "member" (club-notified): Mika, a member. Three events were shared with the
//   club: Aki's Thursday doubles minutes ago with a note (unread), Jun's
//   ladder yesterday with none, Saki's mixer three days ago with a note. You're
//   on none of them, so each page offers Claim spot.
// - "host" (notify-club): Mika, a full member, hosting three club events:
//   Saturday drills, never shared; Tuesday's clinic, shared by Aki yesterday,
//   so Notify club waits two more days; Friday's ladder, which every member is
//   already on, so a send reaches nobody and starts no wait.
//
// notifyClubOfEvent answers the way the server does (src/rl/message/ClubNotify.re
// in the backend): only the event's admins, never within three days of the last
// send, and it reaches the club's members less the sender, the host and anyone
// already on the event. A send that reaches nobody records nothing. Sends are
// kept in the dev server's memory until the scenario is activated again
// (`reset`), so a reload shows the wait.
import { signedInViewer, emptyConnection } from "./_shared.mjs";
import { cast, me, tokyoAt } from "./_invites-world.mjs";

const MINUTE = 60 * 1000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;
const COOLDOWN = 3 * DAY;

export const SLUG = "shibaura-pc";
export const CLUB_ID = "Club_shibaura-pc";

const pickleball = { id: "Activity_pickleball", name: "Pickleball", slug: "pickleball" };
const ago = (ms) => new Date(Date.now() - ms).toISOString();
// Days from today to the next `weekday` in Tokyo (0 Sunday to 6 Saturday):
// 1 to 7, never today.
const daysUntil = (weekday) => ((weekday - new Date(Date.now() + 9 * HOUR).getUTCDay() + 6) % 7) + 1;
const connection = (nodes) => ({ ...emptyConnection, edges: nodes.map((node) => ({ cursor: node.id, node })) });

const shibaura = {
  id: "Location_shibaura",
  name: "Shibaura Sports Court",
  details: "Indoor, 6 courts on B1. Bring indoor shoes.",
  address: "3-2-1 Shibaura, Minato-ku, Tokyo",
  links: [],
  coords: { lat: 35.641, lng: 139.748 },
};

const directory = Object.fromEntries([me, ...Object.values(cast)].map((p) => [p.id, p]));
// Every member, you included. Aki owns the club.
const members = [me, ...Object.values(cast)];

// The club events. `going` are the players on it besides the host; a notice
// already sent is `lastSent` ({ hoursAgo, by }).
const games = {
  // The member's view: shared with the club by their hosts.
  "club-thursday-doubles": {
    title: "Thursday Night Doubles",
    host: cast.aki,
    weekday: 4,
    hour: 19,
    hours: 2,
    max: 12,
    details: "Rotating partners, games to 11. Intermediate (3.0–4.0). Balls provided.",
    going: [cast.lena, cast.jun, cast.noah, cast.saki, cast.takeshi],
  },
  "club-wednesday-ladder": {
    title: "Wednesday Ladder Night",
    host: cast.jun,
    weekday: 3,
    hour: 19,
    hours: 2,
    max: 8,
    details: "Ladder format: win and move up a court. 3.5 and above.",
    going: [cast.aki, cast.takeshi, cast.haruto],
  },
  "club-sunday-mixer": {
    title: "Sunday Social Mixer",
    host: cast.saki,
    weekday: 0,
    hour: 10,
    hours: 2,
    max: 16,
    details: "All levels, partners rotate every game. Stay for coffee after.",
    going: [cast.emma, cast.noah],
  },
  // The host's view: yours.
  "club-saturday-drills": {
    title: "Saturday Morning Drills",
    host: me,
    weekday: 6,
    hour: 9,
    hours: 2,
    max: 8,
    details: "Drills for the first hour (dinks, drops, resets), then match play. 3.0–3.8.",
    going: [cast.rina, cast.takeshi],
  },
  "club-tuesday-clinic": {
    title: "Tuesday Beginners Clinic",
    host: me,
    weekday: 2,
    hour: 19,
    hours: 1.5,
    max: 10,
    details: "Serves, returns and the kitchen rule. Paddles to borrow.",
    going: [cast.sora, cast.ken],
    lastSent: { hoursAgo: 26, by: cast.aki },
  },
  "club-friday-ladder": {
    title: "Friday Night Ladder",
    host: me,
    weekday: 5,
    hour: 19,
    hours: 2.5,
    max: 16,
    details: "The whole club, one ladder. Everyone's in.",
    going: Object.values(cast),
  },
};

const memberGames = ["club-thursday-doubles", "club-wednesday-ladder", "club-sunday-mixer"];
const hostGames = ["club-saturday-drills", "club-tuesday-clinic", "club-friday-ladder"];

// Notices sent from the page while the scenario is active: event key -> { at, by }.
const sent = new Map();
export const reset = () => sent.clear();

const lastNoticeOf = (key) => {
  if (sent.has(key)) return sent.get(key);
  const preset = games[key].lastSent;
  return preset ? { at: Date.now() - preset.hoursAgo * HOUR, by: preset.by } : null;
};

function rsvp(key, user) {
  return {
    id: `Rsvp_${key}_${user.id}`,
    listType: 0,
    joinTime: Date.now() - 2 * DAY,
    message: null,
    payment: null,
    user: { id: user.id },
    rating: { id: `Rating_${user.id}_${key}`, mu: 22, sigma: 4, ordinal: 10 },
  };
}

const playersOf = (key) => [games[key].host, ...games[key].going];
const startOf = (g) => tokyoAt(daysUntil(g.weekday), g.hour);
const endOf = (g) =>
  tokyoAt(daysUntil(g.weekday), Math.floor(g.hour + g.hours), Math.round(((g.hour + g.hours) % 1) * 60));

// An event as the API answers it, to `viewerIsAdmin` (the host's view).
function view(key, { viewerIsAdmin }) {
  const g = games[key];
  const players = playersOf(key);
  const last = lastNoticeOf(key);
  return {
    id: `Event_${key}`,
    title: g.title,
    details: g.details,
    startDate: startOf(g),
    endDate: endOf(g),
    timezone: "Asia/Tokyo",
    maxRsvps: g.max,
    price: 0,
    listed: true,
    shadow: false,
    deleted: null,
    externalUrl: null,
    minRating: null,
    cancelDeadline: null,
    chargesEnabled: false,
    viewerIsBanned: false,
    smartRsvpThreshold: null,
    tags: ["rec"],
    activity: pickleball,
    location: shibaura,
    club: { id: CLUB_ID },
    owner: { id: g.host.id },
    viewerIsAdmin,
    viewerHasRsvp: players.some((p) => p.id === me.id),
    viewerRsvpStatus: players.some((p) => p.id === me.id) ? "Joined" : null,
    rsvps: connection(players.map((p) => rsvp(key, p))),
    // As the server answers it: only to those who may send one.
    clubNotification:
      viewerIsAdmin && last
        ? {
            lastSentAt: new Date(last.at).toISOString(),
            nextAvailableAt: new Date(last.at + COOLDOWN).toISOString(),
            lastSentBy: { id: last.by.id },
          }
        : null,
  };
}

// A club event shared with you, as an inbox row: the payload is the backend's
// ClubEventNotification DTO (NotificationRow decodes it).
function clubEventNotice({ id, key, sender, note = null, minutes, read = true }) {
  const g = games[key];
  return {
    id,
    topic: `${me.id}.inbox.club_event`,
    payload: JSON.stringify({
      clubId: CLUB_ID,
      clubSlug: SLUG,
      clubName: "Shibaura Pickleball Club",
      eventId: `Event_${key}`,
      eventTitle: g.title,
      startDate: startOf(g),
      endDate: endOf(g),
      timeZone: "Asia/Tokyo",
      locationName: shibaura.name,
      senderUserId: sender.id,
      senderName: sender.lineUsername,
      ...(note ? { note } : {}),
    }),
    createdAt: ago(minutes * MINUTE),
    isRead: read,
  };
}

const memberInbox = () => [
  clubEventNotice({
    id: "Notice_club_thursday",
    key: "club-thursday-doubles",
    sender: cast.aki,
    minutes: 20,
    read: false,
    note: "Two courts booked this week, so there's room for six more. 3.0–4.0, and newer players who can rally are welcome too.",
  }),
  clubEventNotice({ id: "Notice_club_wednesday", key: "club-wednesday-ladder", sender: cast.jun, minutes: 26 * 60 }),
  clubEventNotice({
    id: "Notice_club_sunday",
    key: "club-sunday-mixer",
    sender: cast.saki,
    minutes: 3 * 24 * 60,
    note: "Spots opened up after a few dropouts. Coffee's on me afterwards!",
  }),
];

/** The scenario's mocks; `role` is "member" or "host" (see the top). */
export function clubNotifyMocks({ role }) {
  const host = role === "host";
  const keys = host ? hostGames : memberGames;
  const inbox = host ? [] : memberInbox();
  const unread = inbox.filter((row) => !row.isRead).length;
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
      isAdmin: host,
      isOwner: false,
      status: "Active",
      user: { id: me.id },
      club: { id: CLUB_ID },
    },
    events: () =>
      connection(
        keys
          .map((key) => ({ key, start: startOf(games[key]) }))
          .sort((a, b) => a.start.localeCompare(b.start))
          .map(({ key }) => ({ id: `Event_${key}` })),
      ),
  };
  const keyOf = (eventId) => {
    const key = String(eventId ?? "").replace(/^Event_/, "");
    return keys.includes(key) ? key : null;
  };

  return {
    Query: {
      viewer: {},
      club: (_source, args) => (args.slug === SLUG ? { id: CLUB_ID } : null),
      event: (_source, args) => (keyOf(args.id) ? { id: args.id } : null),
      node: (_source, args) =>
        args.id === CLUB_ID
          ? { __typename: "Club", id: CLUB_ID }
          : keyOf(args.id)
            ? { __typename: "Event", id: args.id }
            : null,
      user: (_source, args) => (directory[args.id] ? { id: args.id } : null),
    },
    Viewer: signedInViewer({
      userId: me.id,
      viewerMetadata: { id: `ViewerMetadata_${me.id}`, unreadInboxCount: unread },
      inbox: (_source, args) => connection(inbox.slice(0, args.first ?? 50)),
      clubs: connection([{ id: CLUB_ID }]),
      adminClubs: host ? connection([{ id: CLUB_ID }]) : emptyConnection,
    }),
    Club: (source) => (source.id === CLUB_ID ? club : {}),
    Event: (source) => (keyOf(source.id) ? view(keyOf(source.id), { viewerIsAdmin: host }) : {}),
    User: (source) => directory[source.id] ?? {},
    Mutation: {
      notifyClubOfEvent: (_source, args) => {
        const key = keyOf(args.eventId);
        const refused = (message) => ({ errors: [{ message }], recipientCount: null, event: key ? { id: args.eventId } : null });
        if (!key) return refused("NOT_FOUND");
        if (!host) return refused("NOT_AUTHORIZED");
        const last = lastNoticeOf(key);
        if (last && Date.now() < last.at + COOLDOWN) return refused("COOLDOWN");
        if ((args.note ?? "").trim().length > 500) return refused("NOTE_TOO_LONG");
        const players = new Set(playersOf(key).map((p) => p.id));
        const recipients = members.filter((m) => m.id !== me.id && !players.has(m.id));
        // Nobody to tell: nothing is sent, and the last notice stands.
        if (recipients.length > 0) sent.set(key, { at: Date.now(), by: me });
        return { errors: null, recipientCount: recipients.length, event: { id: args.eventId } };
      },
      // Claim spot from a shared event's page.
      joinEvent: (_source, args) => ({
        errors: null,
        edge: {
          cursor: "joined",
          node: { id: `Rsvp_${String(args.eventId).replace(/^Event_/, "")}_${me.id}`, listType: 0, user: { id: me.id }, rating: null },
        },
        event: { id: args.eventId, viewerRsvpStatus: "Joined" },
      }),
      // Read, as the bell counts it until the next reload.
      markInboxRead: () => ({ errors: null, viewerMetadata: { id: `ViewerMetadata_${me.id}`, unreadInboxCount: 0 } }),
      markAllInboxRead: () => ({ errors: null, viewerMetadata: { id: `ViewerMetadata_${me.id}`, unreadInboxCount: 0 } }),
    },
  };
}
