import { cast, directMessage, me, sunday, thursday, wednesday, worldMocks } from "./_invites-world.mjs";

// Invitations among the rest of your week. You (Mika) have been invited to
// three games, each with a note, and hold every other standing too. Open:
// - /events, your own events list: the next seven days in date order (each
//   game falls on its next weekday, never today), each badged with your
//   standing, the same words your calendar feed puts in front of its title
//   (the feed itself is served by the backend, so it is not mocked here):
//   - Sunday Social Mixer (Saki): Invited, plenty of room;
//   - Monday Third-Shot Clinic (Lena): Pending, your request waits on her;
//   - Wednesday Ladder Night (Jun): Invited, but the game is full (8/8);
//   - Thursday Night Doubles (Aki): Invited;
//   - Friday Open Play (Takeshi): Waitlisted, you joined seventh of six;
//   - Saturday Morning Drills: Joined, the game you host.
// - the bell / /notifications: the three unread notes; each opens its
//   conversation at /messages/<host>, where you can reply.
// - an invited game's page (/events/Event_sunday-social): you're under
//   Invites, and the footer's "Claim spot" accepts. The full ladder
//   (/events/Event_wednesday-ladder) offers "Join waitlist (#1)" instead,
//   since an invitation holds no place. Back on /events the row's badge
//   follows: Joined, or Waitlisted on the ladder.
// - Decline, beside Claim spot on an invited game's page or as the row's
//   action on /events, turns the invitation down after a confirmation. No
//   one is notified (the host sees it on the game); the footer then offers
//   an ordinary Join and the row loses its badge.
export default {
  description:
    "Invited to three games among the rest of your week: /events badges each game with your standing (Invited ×3, one of them full; Pending; Waitlisted; Joined on the game you host), the bell holds the three invitation notes, each game's page accepts (Claim spot; Join waitlist on the full ladder), and Decline turns an invitation down.",
  start: "/events",
  mocks: worldMocks({
    moreGames: true,
    thursdayInvite: 2,
    inbox: [
      directMessage({
        id: "DM_jun_invite",
        copy: "received",
        from: cast.jun,
        to: me,
        about: wednesday,
        invite: true,
        read: false,
        minutes: 15,
        body: "Ladder's full this week, but someone usually drops out on Wednesdays. Join the waitlist and you'll probably get a game!",
      }),
      directMessage({
        id: "DM_saki_invite",
        copy: "received",
        from: cast.saki,
        to: me,
        about: sunday,
        invite: true,
        read: false,
        minutes: 3 * 60,
        body: "Sunday mixer at Komazawa, all levels. Would love to have you, and bring a friend if you like!",
      }),
      directMessage({
        id: "DM_aki_invite",
        copy: "received",
        from: cast.aki,
        to: me,
        about: thursday,
        invite: true,
        read: false,
        minutes: 26 * 60,
        body: "Hi Mika! We're one short for Thursday doubles at Shibaura, and your level would fit right in. Hope you can make it!",
      }),
    ],
  }),
};
