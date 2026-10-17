import { clubNotifyMocks } from "./_club-notify-world.mjs";

// A member's view of club notifications (NotificationRow's "Club Event" row).
// You are Mika, a member of Shibaura Pickleball Club. Its events were shared
// with the club ("Notify club" on their pages): Aki's Thursday doubles minutes
// ago, with a note (unread, so the bell shows it); Jun's Wednesday ladder
// yesterday, with none; Saki's Sunday mixer three days ago, with a note. Each
// row names who shared it and the club, the event, and the note, and opens the
// event, where Claim spot joins. The club's page is where the email's
// unsubscribe link lands: Leave club is the only way to stop these.
export default {
  description:
    "A member's notifications from Shibaura Pickleball Club: three of its events shared with the club, one unread with a note, one without a note, one older. Each row opens its event (Claim spot joins); the club's page, where the email's unsubscribe link lands, offers Leave club.",
  start: "/notifications",
  pages: [
    { label: "Notifications", path: "/notifications" },
    { label: "A shared event", path: "/events/Event_club-thursday-doubles" },
    { label: "The club's page (unsubscribe link)", path: "/clubs/shibaura-pc" },
  ],
  mocks: clubNotifyMocks({ role: "member" }),
};
