import { clubNotifyMocks, reset } from "./_club-notify-world.mjs";

// "Notify club" on the event page (ClubNotifyButton), as a host who is a full
// member of Shibaura Pickleball Club. One of your club events in each of the
// button's states:
// - Saturday Morning Drills (/events/Event_club-saturday-drills): never shared.
//   The dialog takes an optional note (up to 500 characters); Send reaches the
//   11 members who aren't on it ("Members notified: 11"), and the button then
//   waits three days, naming the send under it.
// - Tuesday Beginners Clinic (/events/Event_club-tuesday-clinic): Aki shared it
//   yesterday, so the button is greyed out until two days from now.
// - Friday Night Ladder (/events/Event_club-friday-ladder): every member is
//   already on it, so Send reaches nobody ("Every member is already on this
//   event"), and nothing starts the wait.
// Sends are kept until you activate the scenario again. As a full member you
// can also leave the club, at /clubs/shibaura-pc.
export default {
  description:
    "You host three Shibaura Pickleball Club events, each in one of Notify club's states: never shared (send it, with a note), shared by Aki yesterday (waiting three days), and one every member is already on (a send reaches nobody). As a full member, the club's page offers Leave club. Sends are kept until you activate the scenario again.",
  start: "/events/Event_club-saturday-drills",
  pages: [
    { label: "Never shared: send it", path: "/events/Event_club-saturday-drills" },
    { label: "Shared yesterday: waiting", path: "/events/Event_club-tuesday-clinic" },
    { label: "Everyone's on it: reaches nobody", path: "/events/Event_club-friday-ladder" },
    { label: "Leave club as a full member", path: "/clubs/shibaura-pc" },
  ],
  reset,
  mocks: clubNotifyMocks({ role: "host" }),
};
