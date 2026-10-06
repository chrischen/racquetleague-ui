import { cast, directMessage, eventNotice, expired, me, saturday, thursday, worldMocks } from "./_invites-world.mjs";

// Private messages in every state. Their rows are on /notifications and in
// the bell; each opens its conversation at /messages/<person>. You are
// Mika, and you host Saturday Morning Drills (/events/Event_saturday-drills):
// Rina and Takeshi are going, Ken and Yui invited. As its host you may write
// first to anyone on it; anyone else you can only answer, so a conversation
// starts with an invite note or with a message from the host.
// - Aki (/messages/User_aki): invited you to his Thursday game; you wrote
//   back from your Saturday page (he's going to that too), then about
//   Thursday; he answered (unread). Each part of the conversation shows its
//   event in its first bubble and is faintly highlighted. Reply works. Your
//   reply shows "Read".
// - Yui (/messages/User_yui): answered your invite with a long,
//   multi-line message (unread).
// - Takeshi (/messages/User_takeshi): you wrote to him first from Saturday's
//   page, as its host, so the conversation is about that game, and he
//   answered. His going pill on Saturday carries the chat segment.
// - Rina (/messages/User_rina): on your game, no conversation yet. Her pill's
//   menu offers Message, which opens her page from the event: the first
//   message is about Saturday. Opened any other way (her profile, the URL),
//   it is about nothing.
// - Ken (/messages/User_ken): you invited him and he hasn't written back
//   or read it: no "Read" under your note, but you host his game, so you can
//   follow up. Only your sent note exists, which is not a notification, so
//   open his conversation by URL.
// - Haruto (/messages/User_haruto): you invited him to Aki's game, which you
//   don't host, and he hasn't written back: no box, only "You can reply once
//   Haruto writes back".
// - Daniel (/messages/User_daniel): his message is too old to answer;
//   sending a reply shows the
//   "no longer available" error.
// - Rina joined your Saturday game: an event notification among them.
export default {
  description:
    "Private conversations in every state: unread replies, a long message, one you started as a host, one awaiting their reply, and one too old to answer. You host Saturday Morning Drills, so you can write first to its players (Rina has no conversation yet). Their rows are on /notifications; each opens /messages/<person>.",
  start: "/notifications",
  mocks: worldMocks({
    // You took Aki up on his invite, so you're going (and may invite others).
    thursdayInvite: 0,
    // Aki is coming to your game too, so his conversation spans both.
    saturdayAlsoGoing: [cast.aki],
    inbox: [
      directMessage({
        id: "DM_aki_followup",
        copy: "received",
        from: cast.aki,
        to: me,
        about: thursday,
        replyTo: "DM_mika_reply_aki",
        read: false,
        minutes: 2,
        body: "Great! I'll put you on court 2 with Lena to start. Bring indoor shoes.",
      }),
      directMessage({
        id: "DM_mika_reply_aki",
        copy: "sent",
        seen: true,
        from: me,
        to: cast.aki,
        about: thursday,
        replyTo: "DM_aki_invite",
        minutes: 10,
        body: "Thanks Aki, I'd love to! Is it 7 sharp, or can I arrive at 7:15?",
      }),
      // Written from your Saturday page: an answer to his invite, but about
      // your game, which you run and he's on.
      directMessage({
        id: "DM_mika_saturday_aki",
        copy: "sent",
        from: me,
        to: cast.aki,
        about: saturday,
        replyTo: "DM_aki_invite",
        seen: true,
        minutes: 15,
        body: "Thanks for signing up for my Saturday drills too! Could you bring your ball machine?",
      }),
      directMessage({
        id: "DM_aki_invite",
        copy: "received",
        from: cast.aki,
        to: me,
        about: thursday,
        invite: true,
        minutes: 25,
        body: "Hi Mika! We're one short for Thursday doubles at Shibaura, and your level would fit right in. Hope you can make it!",
      }),
      directMessage({
        id: "DM_yui_reply",
        copy: "received",
        from: cast.yui,
        to: me,
        about: saturday,
        replyTo: "DM_invite_yui",
        read: false,
        minutes: 40,
        body:
          "Thanks for the invite, Mika!\n\nI'm in if I can get to Toyosu by 9. Is there parking near the courts, or is the Yurikamome easier from Shimbashi?\n\nAlso happy to bring a spare paddle if anyone needs one.",
      }),
      directMessage({
        id: "DM_takeshi_reply",
        copy: "received",
        from: cast.takeshi,
        to: me,
        about: saturday,
        replyTo: "DM_mika_to_takeshi",
        minutes: 70,
        body: "Sure, I'll bring the hopper. See you at 9.",
      }),
      // Written first from Saturday's page, as its host: it answers nothing
      // and is about the game.
      directMessage({
        id: "DM_mika_to_takeshi",
        copy: "sent",
        from: me,
        to: cast.takeshi,
        about: saturday,
        seen: true,
        minutes: 90,
        body: "Hi Takeshi, could you bring the ball hopper on Saturday? Ours is broken.",
      }),
      directMessage({
        id: "DM_invite_ken",
        copy: "sent",
        from: me,
        to: cast.ken,
        about: saturday,
        invite: true,
        minutes: 2 * 60,
        body: "Hi Ken, we run drills on Saturday mornings at Toyosu and have a spot open. Your level looks like a good fit. Join us?",
      }),
      directMessage({
        id: "DM_invite_yui",
        copy: "sent",
        seen: true,
        from: me,
        to: cast.yui,
        about: saturday,
        invite: true,
        minutes: 3 * 60,
        body: "Yui! Saturday drills at Toyosu, 9 to 11. We need one more lefty to keep things interesting. Want in?",
      }),
      directMessage({
        id: "DM_invite_haruto",
        copy: "sent",
        from: me,
        to: cast.haruto,
        about: thursday,
        invite: true,
        minutes: 4 * 60,
        body: "Haruto, Aki's Thursday doubles at Shibaura has a spot left. Want to come along?",
      }),
      eventNotice({ id: "Notice_rina_joined", about: saturday, activityType: "rsvp_created", actor: cast.rina, minutes: 5 * 60 }),
      expired(
        directMessage({
          id: "DM_daniel_late",
          copy: "received",
          from: cast.daniel,
          to: me,
          replyTo: "DM_invite_daniel",
          minutes: (29 * 24 + 22) * 60,
          body: "Sorry I missed Sunday, my flight got moved. Any games before the 20th?",
        }),
      ),
      directMessage({
        id: "DM_invite_daniel",
        copy: "sent",
        seen: true,
        from: me,
        to: cast.daniel,
        invite: true,
        minutes: (29 * 24 + 23) * 60,
        body: "Hi Daniel, we have a Sunday game at Odaiba while you're in town. Would you like to come?",
      }),
    ],
  }),
};
