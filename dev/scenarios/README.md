# Mocked UI states: dev scenarios and Storybook

Some UI only appears under conditions that are tedious to create for real: a
signed-in player whose profile is incomplete, a full event with a saved card, a
club admin. Two tools reach those states, and both are fed by the same mock
data, so a state described once can be used in either:

- **Dev scenarios** put the running dev server into a named state for your
  browser only. You get the real app: routing, SSR, hydration, layout.
- **Storybook** shows one component at a time, in as many states as you like,
  with controls, an accessibility panel and play-function tests.

Both execute the component's real GraphQL operation against
`data/schema.graphql` with the mock engine in `dev/scenario/engine.mjs`. You
only state the fields that matter; every other selected field gets a
well-formed default.

## Dev scenarios

### Using one

Start the dev server as usual (`yarn start`, or `NODE_ENV=development node server`), then open:

| URL | Effect |
| --- | --- |
| `/__dev/scenario` | Lists the scenarios, with links to the pages each one sets up, and shows the active one; each scenario's link lands on the page it is about. |
| `/__dev/scenario/payment-confirm` | Activates `payment-confirm` for this browser, then goes to its page (`start` in the scenario file, else the first of its `pages`; `/` when it has neither). |
| `/__dev/scenario/new-user?to=/availability` | Activates `new-user`, then goes to `/availability` instead. |
| `/__dev/scenario/off?to=/` | Back to the real backend. |

While a scenario is active a red badge sits in the bottom-left corner, with an
**exit** link. The selection is a cookie (`pkuru_scenario`), so it only affects
the browser that set it. Other browsers, other Playwright contexts and other
people on the same dev server keep seeing real data. The backend on :4555 is
never replaced.

Scripts can skip the cookie and send a header instead:

```sh
curl -s http://localhost:3000/graphql -H 'content-type: application/json' \
  -H 'x-pkuru-scenario: new-user' \
  -d '{"query":"{ viewer { user { id } profile { email } } }"}'
```

In Playwright, set either one on the context:

```ts
await context.addCookies([{ name: "pkuru_scenario", value: "new-user", url: "http://localhost:3000" }]);
// or
await context.setExtraHTTPHeaders({ "x-pkuru-scenario": "new-user" });
```

The page is server-rendered before React hydrates it, so a click that lands
before hydration does nothing. Wait for
`typeof window.__RELAY_DATA?.push === "function"`, and retry the first click
until it has an effect.

### Scenarios included

| Name | Mode | State |
| --- | --- | --- |
| `new-user` | mock | Signed in, profile incomplete. Gated actions (saving availability, joining an event) open the profile modal. |
| `signed-out` | mock | No session. |
| `me-incomplete-profile` | overlay | Your real session and data, but your own profile reads as empty everywhere: name, email, bio, gender and rating. Sign in first. Saving a profile writes to your dev account. |
| `me-no-saved-card` | overlay | Your real session and data, but no card on file: joining a priced event opens the Stripe card form, and a joined-but-unpaid spot offers "Save card" instead of "Join with saved card". Saving uses Stripe test mode (card 4242 4242 4242 4242) on your dev account. |
| `invited` | mock | Aki has invited you to Thursday Night Doubles. His note is unread in the bell and on `/notifications`; clicking it opens your conversation at `/messages/User_aki`, with a reply box. On `/events/Event_thursday-doubles` you're listed under Invites, and Claim spot accepts. Your own events list (`/events`) badges that game Invited and your Saturday game Joined, the same standing your calendar feed labels them with. |
| `invited-several` | mock | Invited to three games among the rest of your week. `/events` badges each game with your standing: Invited on Saki's Sunday mixer, Jun's full Wednesday ladder and Aki's Thursday doubles, Pending on Lena's Monday clinic, Waitlisted on Takeshi's Friday open play, Joined on the Saturday game you host. The three notes are unread in the bell; each game's page accepts with Claim spot, or Join waitlist on the full ladder, and Decline turns an invitation down. |
| `late-join` | mock | Saki's Sunday Social Mixer is past its cancellation deadline and you're not on it. Claim spot at `/events/Event_sunday-social`: Leave event stays available for 30 minutes after joining, and the banner counts the minutes down. |
| `invite-host` | mock | You host Saturday Morning Drills with three seats open, Ken and Yui invited, and Daniel's invitation declined: he's under Declined, which only organizers see. `/events/Event_saturday-drills` shows the invite tools: available and recommended players, the note composer and Swipe invites. **Edit in place** outlines the title, level, player limit and notes; edits are kept until you activate the scenario again. |
| `messages` | mock | A conversation in each state: unread replies, a long multi-line message, one you started as a host, one waiting for the other person to write back, one too old to answer. You host Saturday Morning Drills, so you can write first to its players. `/notifications` lists their rows and an event notification; each row opens `/messages/<person>`. |
| `merge-events` | mock | You're a full member of Shibaura Pickleball Club. Its schedule, `/clubs/shibaura-pc/events`, has events to merge in every combination the merge bar and dialog handle; `/events/Event_doubles-night` shows an earlier merge. Merges are kept until you activate the scenario again. |
| `payment-declined` | mock | Aki charged your saved card for Sunday Open Play and the bank declined it: `/events/Event_sunday-open-play` says so in the footer and offers "Save a different card". |
| `payment-confirm` | mock | Aki's charge of your saved card needs your authentication (3-D Secure): the footer offers "Confirm payment", which opens the modal, and "Use a different card". |
| `payment-host` | mock | You host Sunday Open Play with a player in every payment state; charge, retry, capture and refund one at a time, or "Charge all" and read the banks' answers under each name. |
| `payment-card-refused` | mock | Your card on file is Diners Club and Aki's account can't take it: your request waits on a card with no one-click join, and "Save a different card" opens the form, which names the brands Aki can't take. |
| `payment-card-accepted` | mock | Your Visa on file is a card Aki's account takes: your request waits on a card, and "Join with saved card" holds your spot in one click. |
| `dupr-unlinked` | mock | No DUPR link. `/settings/profile` offers Log in with DUPR, through a stand-in for DUPR's login. Joining Aki's DUPR event, `/events/Event_dupr-ladder`, asks you to link first. |
| `dupr-linked` | mock | DUPR linked as test player 8K5K5Q (3.62 doubles). Settings shows the link and rating, and Aki's DUPR event lets you join. |
| `dupr-event` | mock | You host today's DUPR Match Day with three other linked players. The round-robin tool, `/league/events/Event_dupr-match-day/pickleball/manager`, sends synced results to DUPR, updates edited ones and withdraws deleted ones. |
| `club-notified` | mock | You're a member of Shibaura Pickleball Club, and three of its events were shared with the club: `/notifications` and the bell list them as Club Event rows (one unread with a note, one without, one older). Each opens its event; the club's page, where the email's unsubscribe link lands, offers Leave club. |
| `play-queue` | mock | You're a member of Shibaura Pickleball Club, whose page (`/clubs/shibaura-pc`) has the matchmaking card: choose Competitive or Practice, say when you can play (Today and/or Tomorrow with a stretch of hours, or Anytime) and who with, then join. Competitive: Aki and Jun wait for tomorrow evening, Emma for tomorrow morning, Yui for any time. Join for Anytime or Tomorrow > Evening and you land on a new event at 19:00 tomorrow (a real time, so no Date to be confirmed); join for Tomorrow > Morning and you wait (your time, running clock, Leave queue) unless Rina is in your party, which makes four. Add Daniel and the card says a man and a woman play mixed doubles. Practice: Haruto waits for tomorrow evening: join for then or Anytime and the two of you get an unrated event at once while staying in the queue (2 of 4, with a link to the event); Sora is added about 20 seconds later and Noah at about 45, when the card says the game is set. Join for tomorrow morning instead and you wait until Ken, who also said tomorrow morning, arrives at about 70 seconds. The queues are kept until you activate the scenario again. |
| `play-queue-match` | mock | The same club's play queue one player short of a match: five wait for any time, held until there are six to choose from. Choose Competitive, Anytime and join: you land at once on the new event (Mixed, as it turns out), dated tomorrow and tagged Date to be confirmed; two keep waiting. Say a time instead and the event is at that time. The queue is kept until you activate the scenario again. |
| `notify-club` | mock | You're a full member hosting three of the club's events, one per state of **Notify club**: never shared (send it, with a note), shared by Aki yesterday (greyed out for two more days), and one every member is already on (a send reaches nobody). Sends are kept until you activate the scenario again. |
| `club-owner` | mock | You own Shibaura Pickleball Club. On its page, `/clubs/shibaura-pc`, **Edit in place** in the header outlines the club's name and description; click one to edit it and Save. Edits are kept until you activate the scenario again. |
| `invite-suggestions` | mock | Settings (`/settings/profile`) with the **Invite suggestions** card: whether organizers see you among the players they're suggested to invite. You start on Anyone; picking Nobody (or Anyone again) is saved at once and kept until you activate the scenario again. |

#### Invites and private messages

`invited`, `invited-several`, `late-join`, `invite-host` and `messages` share one world, defined in
`_invites-world.mjs`. You are Mika Sato. Aki hosts Thursday Night Doubles
next Thursday; you host Saturday Morning Drills next Saturday (Tokyo dates,
never today), so both events stay in the future. Both event pages load in
every one of these scenarios; your RSVP on Thursday's game and the inbox
differ. `invited-several` also fills in the rest of your week (Sunday,
Monday, Wednesday and Friday games, see `moreGames`). Each game's badge on
`/events` is derived from its RSVPs the way the server judges it.

| To check | Scenario | Open |
| --- | --- | --- |
| Receiving an invite note | `invited` | `/__dev/scenario/invited?to=/notifications` |
| Replying to it | `invited` | `/__dev/scenario/invited?to=/messages/User_aki` |
| Accepting an invite | `invited` | `/__dev/scenario/invited?to=/events/Event_thursday-doubles` |
| An invite on your own events list | `invited` | `/__dev/scenario/invited?to=/events` |
| Several invites among your other games | `invited-several` | `/__dev/scenario/invited-several` |
| Accepting an invite to a full game | `invited-several` | `/__dev/scenario/invited-several?to=/events/Event_wednesday-ladder` |
| Declining an invite | `invited-several` | `/__dev/scenario/invited-several?to=/events/Event_sunday-social` |
| A declined invite, as the host | `invite-host` | `/__dev/scenario/invite-host` |
| Leaving within 30 minutes of a late join | `late-join` | `/__dev/scenario/late-join` |
| Editing the title, level, player limit and notes in place | `invite-host` | `/__dev/scenario/invite-host`, then **Edit in place** |
| Inviting with a note, the swipe deck | `invite-host` | `/__dev/scenario/invite-host?to=/events/Event_saturday-drills` |
| Message notifications among event notifications | `messages` | `/__dev/scenario/messages?to=/notifications` |
| Conversation states: replied, with your reply read, and moving between his Thursday game and your Saturday one (Aki), long message (Yui), started by you as host (Takeshi), your invite unread but you host the game (Ken), waiting on them on a game you don't host (Haruto), expired (Daniel) | `messages` | `/__dev/scenario/messages?to=/messages/User_aki` (or `User_yui`, `User_takeshi`, `User_ken`, `User_haruto`, `User_daniel`) |
| Writing first, as the host: a Message item on your players' pills, a chat segment on a going player you've written to (Takeshi), and a box on an empty conversation (Rina); someone not on your game gets neither (Emma) | `messages` | `/__dev/scenario/messages?to=/events/Event_saturday-drills`, then `/messages/User_rina` and `/messages/User_emma`. Opened from Saturday's pills, the box says "About Saturday Morning Drills", and a reply to Aki from there is about Saturday |

The mocks answer the way the server does: `viewer.inbox` lists notifications
but not your own sent messages, `viewer.directMessages` returns one
conversation, inviting adds an invited RSVP, Claim spot turns your invite
into a going RSVP, a reply appears in its conversation, and replying to
Daniel's 29-day-old message returns `MESSAGE_NOT_FOUND`. You host Saturday, so
`User.viewerCanMessage` is true for its four players and you may write to
them first; a first message to anyone else returns `REPLIES_ONLY`. Nothing is stored,
so a reply is gone once you leave the conversation, and a reload starts over. Editing
`_invites-world.mjs` needs a dev server restart, like `_shared.mjs`.

#### Merging events

`merge-events` borrows the invites world's people: you are Mika Sato again, a
full member of Shibaura Pickleball Club, so its schedule offers **Select to
merge**. Tomorrow's events cover each state of the merge bar, its title
chooser (shown only when the selected events' titles differ) and its Undo:

| Event (tomorrow) | Time | Merges with |
| --- | --- | --- |
| Advanced Drills · Court 1 (Jun) | 17:00–18:00 | Court 3, back to back. Tagged 4.0+, above your level — its page shows the level restriction, and the **All levels** filter at 4.0 lists it alone — but a full member merges it all the same. As the basis, it puts Court 3's players on its pending list; with Court 3 as the basis Jun's players come straight on |
| Open Play · Court 3 (yours) | 18:00–19:00 | Court 4, back to back: 18:00–20:00, still 6 players |
| Open Play · Court 4 (Aki) | 19:00–20:00 | Court 5, at the same time: 12 players |
| Open Play · Court 5 (Ken) | 19:00–20:00 | Court 4; its note repeats Court 3's, so a merge keeps it once |
| Open Play · Court 6 (Aki) | 20:00–21:00 | Nothing: Takeshi was charged for it, so merging answers `COLLECTED_PAYMENTS` until it's refunded (Court 4 is priced too, but cards saved aren't charges) |
| Late Session | 21:30–22:30 | Nothing: there's a gap before it, so the bar says why |
| Beginner Clinic | 18:00–20:00 | Nothing: another venue (Toyosu) |
| Badminton Night | 19:00–21:00 | Nothing: another sport |
| Open Play · Court 2 | 18:00–19:00 | Nothing: cancelled, so it can't be selected |

| To check | Open |
| --- | --- |
| Selecting and merging, then **Undo** in the bar that follows | `/__dev/scenario/merge-events?to=/clubs/shibaura-pc/events` |
| An event above your level | `/__dev/scenario/merge-events?to=/events/Event_advanced-drills` |
| A merge from before undo existed: bookings (one cancelled), the event merged in, no **Undo merge** | `/__dev/scenario/merge-events?to=/events/Event_doubles-night` |
| The club's booking emails: `<slug>@` to forward to, and the signed one for booking sites | `/__dev/scenario/merge-events?to=/clubs/shibaura-pc` |
| A new merge's page: **Merged from N events**, **Undo merge** (refused once you join it) | merge, then open the new event from the schedule |
| An old link leading to the merged event | `/__dev/scenario/merge-events?to=/events/Event_doubles-night-court-2` |
| The old page itself, where its chat stays | `/__dev/scenario/merge-events?to=/events/Event_doubles-night-court-2%3Fstay%3D1` |

A merge answers the way the server does (`src/rl/event/Merge.re` in the
backend). It makes a new event with the basis's title, host and settings
(capacity included), spanning all the merged events' times. The basis's
details come first, followed by the others'. Each
person's best place is copied onto it; the merged events drop out of the
schedule, keep their places and bookings (which the new event lists) and lead
to it. Undo deletes the new event and its copies and brings the others back as
they were, unless someone joined or left it since (`MERGE_IN_USE`).

Unlike the other mock scenarios, merges are kept between requests, so the
list refreshes without them and the merged event's page shows what it took
in. They live in the dev server's memory, shared by every browser using the
scenario, until it is activated again, the server restarts, or the file
changes.

#### Payments

The `payment-*` scenarios share one world, `_payments-world.mjs`: Aki
Tanaka hosts Sunday Open Play next Sunday at Shibaura, ¥1,500 a head,
collected to his Stripe account. It is a Japanese account JCB has not
approved, so it can't be charged on JCB, Diners Club, Discover or UnionPay
cards (`Event.blockedCardBrands`): a card of one of those doesn't hold a
spot, whether it is the card on file or one typed into the card form. Every
player has a card on file; what Aki's charges did to each of them is the
point. The marks on the chips:

| Player | Payment status | Mark | Organizer's menu |
| --- | --- | --- | --- |
| Lena, Rina, Emma, Jun | 5 · card on file | grey ¥ | Charge payment |
| Takeshi | 1 · charged | green ¥ | Refund payment |
| Noah | 3 · declined | red ¥ | Retry charge |
| Saki | 6 · the issuer wants the player (3-D Secure) | amber ¥ | "Waiting for the player…", no retry |
| Ken | 0 · a hold from the old flow | grey ¥ | Capture payment |

| To check | Scenario | Open |
| --- | --- | --- |
| The declined player's footer: "Your card was declined", "Save a different card" (you keep your spot) | `payment-declined` | `/__dev/scenario/payment-declined?to=/events/Event_sunday-open-play` |
| The 3-D Secure player's footer: "Confirm payment" opens the modal; "Use a different card" | `payment-confirm` | `/__dev/scenario/payment-confirm?to=/events/Event_sunday-open-play` |
| The organizer: every mark, each chip's menu, and **Charge all payments** | `payment-host` | `/__dev/scenario/payment-host?to=/events/Event_sunday-open-play` |
| A card on file the organizer can't take: no "Join with saved card", the footer says why, and **Save a different card** opens the form with the brands Aki can't take | `payment-card-refused` | `/__dev/scenario/payment-card-refused` |
| A card on file the organizer takes: **Join with saved card** holds the spot in one click | `payment-card-accepted` | `/__dev/scenario/payment-card-accepted` |

In both card-on-file scenarios you, Mika, have asked to join and the request
waits on a card (the pending list, nothing paid). **Withdraw request** and
then **Claim spot** shows the join itself: with the refused Diners card on
file the card form opens straight after joining, as for someone with no card;
with the Visa the footer offers the one-click join. "Join with saved card" is
also refused by the mock the way the server refuses it
(`CARD_BRAND_NOT_ACCEPTED:diners`), should the page ever offer it.

The mutations answer the way the server does, as far as a mock can without
Stripe, and the world is kept in memory until the scenario is activated
again (like merges). As the host, Charge all charges the saved cards and the
hold one at a time in join order: Lena and Ken are charged, Rina's issuer
asks for her (amber), Emma's card is declined and Jun's Diners is not
accepted by your account (both red), each error under the player's name.
Retry charge on Noah succeeds; Refund on Takeshi refunds; a charge on Saki
is refused with "Payment needs the player's authentication".

Two steps run in Stripe.js and need a real intent behind them: the card form
("Save a different card", "Use a different card") and the 3-D Secure step
("Confirm payment"). Give the dev server a Stripe **test** secret key and the
world makes those intents on Stripe test mode:

```sh
STRIPE_SECRET_KEY=sk_test_… yarn start   # the backend's .env has one
```

The card form then takes `4242 4242 4242 4242` (any future date, any CVC)
and, since cards are saved with 3-D Secure asked for, shows Stripe's test
challenge; "Confirm payment" opens the modal and Confirm shows the same
challenge for a "3-D Secure 2 required" test card. A card of a brand Aki
can't take is refused when the form is confirmed, as the server refuses it:
Diners `3056 9300 0902 0004`, JCB `3566 0020 2036 0505`, Discover
`6011 1111 1111 1117` show "This organizer can't take … cards" under the
footer's buttons, and nothing of the card is kept. **Complete** charges the
payment (the footer goes back to the joined state, the mark turns green);
**Fail** shows the bank's refusal under the buttons, and the next Confirm runs
a fresh challenge — a failed intent is spent, exactly as on the server. A key
that is not `sk_test_…` is ignored.

Without a key the mock stops short: "Save a different card" records a Visa
as saved at once (the server's "setup Stripe had already completed" answer)
and the page refreshes into the joined state; "Confirm payment" opens the
modal, but there is no intent behind the mock's secret, so Confirm shows
Stripe's "No such setupintent".

#### DUPR

`dupr-unlinked`, `dupr-linked` and `dupr-event` share one world, defined in
`_dupr-world.mjs`. You are Mika Sato again. Aki hosts DUPR Doubles Ladder
next Thursday. It is tagged `dupr`, so only players with a linked DUPR
account may join. In `dupr-event` you also host DUPR Match Day, under way
today, with Aki, Ken and Yui. All four of you are linked, as DUPR's four UAT
test players, and DUPR already holds one match.

| To check | Scenario | Open |
| --- | --- | --- |
| Linking: Log in with DUPR, an id already linked to someone else, a message the app can't read | `dupr-unlinked` | `/__dev/scenario/dupr-unlinked?to=/settings/profile` |
| The DUPR gate on joining, and the join going ahead once you link | `dupr-unlinked` | `/__dev/scenario/dupr-unlinked?to=/events/Event_dupr-ladder` |
| A linked account: the card, the rating in place of the level picker, Disconnect | `dupr-linked` | `/__dev/scenario/dupr-linked?to=/settings/profile` |
| Joining a DUPR event while linked | `dupr-linked` | `/__dev/scenario/dupr-linked?to=/events/Event_dupr-ladder` |
| A DUPR+ event: you're DUPR-verified but not DUPR+, so joining answers `DUPR_PLUS_REQUIRED` and the dialog says how to get DUPR+ | `dupr-linked` | `/__dev/scenario/dupr-linked?to=/events/Event_dupr-plus-showcase` |
| Approving a player who hasn't linked DUPR: Lena is pending on DUPR Match Day; Approve RSVP in her menu is refused | `dupr-event` | `/__dev/scenario/dupr-event?to=/events/Event_dupr-match-day` |
| Sending results: check in all four, Generate, tap a team to enter the score, Sync Scores; the DUPR panel under it sends, and lists what DUPR holds with Withdraw. A winner picked by long press syncs but is held back from DUPR | `dupr-event` | `/__dev/scenario/dupr-event?to=/league/events/Event_dupr-match-day/pickleball/manager` |

DUPR's real test login can't be used from dev. In these scenarios, Log in
with DUPR opens `/__dev/dupr-sso` instead, a stand-in served by
`dev/scenario/middleware.mjs`. It posts made-up tokens to the app the way DUPR
does, and the scenario's `connectDupr` links the DUPR id they name.

The mocks answer the way the server does:

- Joining the ladder while unlinked returns `DUPR_LINK_REQUIRED`.
- A DUPR id another player holds returns `DUPR_ALREADY_LINKED`.
- Joining Aki's DUPR+ Showcase returns `DUPR_PLUS_REQUIRED`: you're DUPR-verified (`access: basic`), not DUPR+ (Aki and Yui are, `access: plus`).
- Sending follows the plan in the backend's `src/rl/dupr/Submission.re`:
  - A match is created in DUPR once, and updated when its score changes.
  - A deleted match is withdrawn first.
  - A withdrawn match is never sent again.
  - A match with a player who isn't linked, no score (a winner picked by
    long press), a tied score, a winner under 6 points, or a player on both
    sides is held back. Disconnect DUPR in settings to see the first of
    these.
  - A match DUPR already holds stays there, even after a player unlinks.

Like `merge-events`, these keep state between requests: your link, joins,
recorded matches and what DUPR holds. Each scenario keeps its own, in the dev
server's memory, until you activate it again. The round-robin tool also keeps
its own copy of the session in the browser (IndexedDB), and activating the
scenario doesn't clear it. Editing `_dupr-world.mjs` needs a dev server
restart, like `_shared.mjs`.

#### Club notifications

`club-notified` and `notify-club` share one world, `_club-notify-world.mjs`,
with the invites world's people: you are Mika Sato again, and everyone is a
member of Shibaura Pickleball Club, which Aki owns. A club event's creator, or
the club's owner or a full member, tells its members about it with **Notify
club** on its page, at most once every three days, with an optional note
(up to 500 characters). Members who aren't on the event get a Club Event row
in their notifications, and a push or an email. The email isn't part of these
scenarios (the backend builds it); its links sign the member in, and its
unsubscribe link is the club's page, since leaving the club is the only way
to stop them.

| To check | Scenario | Open |
| --- | --- | --- |
| Club Event rows among your notifications: who shared it, the club, the event, the note | `club-notified` | `/__dev/scenario/club-notified` |
| A row's event, as someone not on it (Claim spot joins) | `club-notified` | `/__dev/scenario/club-notified?to=/events/Event_club-thursday-doubles` |
| Where the email's unsubscribe link lands: Leave club, as a member | `club-notified` | `/__dev/scenario/club-notified?to=/clubs/shibaura-pc` |
| Sending: the dialog and its note, "Members notified: 11", then the wait (reload to see it named under the button) | `notify-club` | `/__dev/scenario/notify-club` |
| Shared by Aki yesterday: greyed out, last sent and when it can go again | `notify-club` | `/__dev/scenario/notify-club?to=/events/Event_club-tuesday-clinic` |
| Every member is already on it: a send reaches nobody and starts no wait | `notify-club` | `/__dev/scenario/notify-club?to=/events/Event_club-friday-ladder` |
| Leave club as a full member (owners can't leave) | `notify-club` | `/__dev/scenario/notify-club?to=/clubs/shibaura-pc` |

`notifyClubOfEvent` answers the way the server does
(`src/rl/message/ClubNotify.re` in the backend): `NOT_AUTHORIZED` unless you
may send it, `COOLDOWN` within three days of the last send, and otherwise the
number of members it reached, the club's members less you, the host and anyone
already on the event. A send that reaches nobody records nothing. Like
`merge-events`, sends are kept in the dev server's memory until you activate
the scenario again; a Club Event row's payload is the backend's
`ClubEventNotification` DTO.

### Writing one

A scenario is a file `dev/scenarios/<name>.mjs` (lowercase letters, digits,
`-` and `_`). Files starting with `_` are helpers, not scenarios.

```js
import { signedInViewer } from "./_shared.mjs";

export default {
  description: "One line for the index page.",
  // Optional. The page the scenario is about: where the index page's link
  // and /__dev/scenario/<name> land when no ?to= is given. Default "/".
  start: "/events/Event_thursday-doubles",
  mode: "mock", // "mock" (default) or "overlay"
  // Optional. The pages that show the scenario, listed under it on the index
  // page. Without `start`, activating it with no ?to= lands on the first.
  pages: [{ label: "Join a game", path: "/events/Event_thursday-doubles" }],
  mocks: {
    Query: { viewer: {} },
    Viewer: signedInViewer(),
    User: { lineUsername: "Aki", email: null },
  },
  // Optional. Runs on every response's data; required for overlay mode.
  // context: { operation: "query" | "mutation", viewerId } where viewerId is
  // the signed-in user's id (from the response, or looked up once per session).
  patch: (operationName, data, variables, context) => data,
  // Optional. Called when the scenario is activated (/__dev/scenario/<name>),
  // for a scenario that keeps state between requests (merge-events).
  reset: () => {},
};
```

Edits to a scenario file apply on the next request; no restart. Edits to
`_shared.mjs` or `dev/scenario/*` need a dev server restart.

**mock** mode answers `/graphql` without the backend. **overlay** mode sends
the request to the real backend with your real cookie, then passes the response
through `patch`. Use overlay when the state you want is "my account, but with
one thing different". A streamed (`@defer`) response is passed through
unpatched; only `/defertest` uses `@defer`.

In overlay mode, patch records by id, not by path. The app keeps one record
per id, and the same user or event usually arrives under several paths:
`viewer.user` and `viewer.profile`, RSVP lists, mutation payloads. Blanking
one path loses to any unpatched copy in the same or a later response.
`patchRecords` from `_shared.mjs` changes every object with a given id,
touching only fields the query selected:

```js
import { patchRecords } from "./_shared.mjs";

patch: (_op, data, _vars, { operation, viewerId }) =>
  operation === "mutation" ? data : patchRecords(data, viewerId, { email: null, lineUsername: "" }),
```

Leaving mutation responses alone lets a flow finish naturally: save the
profile and the page shows what you saved until the next reload. Overlay
mutations are real writes to the local dev database.

### The mock vocabulary

`mocks` is keyed by GraphQL type name. Each entry is either an object of field
values or a function that returns one. The function form runs once per object
of that type, with the parent object as its argument. A field value may itself
be a function `(source, args, info) => value`, for fields whose answer depends
on arguments, such as `User.rating(activitySlug:)`.

For each field the engine uses the first of:

1. a value already on the object, including an explicit `null`, such as
   `Viewer: { user: { id: "user-1" } }` giving the user its id;
2. the mock for the object's type, then for the interfaces it implements;
3. a default.

| Field type | Default |
| --- | --- |
| nullable object or scalar | `null`. So `Query.viewer` is signed out unless a scenario says otherwise. |
| any list | `[]` |
| non-null object, interface or union | `{}`, filled in field by field |
| `ID!` | `"<Type>:<path>"`, unique per object |
| `String!` / `Int!`, `Float!` / `Boolean!` | `""` / `0` / `false` |
| enum | its first value |
| `Datetime!` | `2026-01-01T00:00:00.000Z` |

A field called with an `id` argument (`node(id:)`, `event(id:)`) returns an
object with that id unless the scenario gives it another. Root fields like
`event`, `user`, `club` and `location` are nullable, so by the rule above they
are null until a mock supplies an object: `Query: { event: {} }` (the id is
filled in from the argument), or a function such as
`Query: { user: (_, args) => ({ id: args.id }) }`. Abstract types
resolve to `__typename` when the mock sets one, otherwise to the type named in
a default id, otherwise to the first possible type.

Rules that keep Relay happy:

- **The session user and the profile are one record.** `viewer.user` and
  `viewer.profile` must have the same `id` (`signedInViewer()` does this). If
  they differ, Relay stores two users and the fields selected under one never
  reach the other.
- **Never give two objects the same id** unless they really are the same
  record. Relay merges records by id, so list items sharing an id collapse into
  one. The defaults are already unique.
- **Keep `User.locale` matching the URL's language** (`"en"` for unprefixed
  paths). The app redirects when they differ.

GraphQL errors from a mock, such as a string where an object was selected or
`null` on a non-null field, are logged in the dev server console with the
scenario's name.

### How it works

`server.js` mounts `dev/scenario/middleware.mjs` ahead of Vite in development
only. With no scenario selected, `/graphql` passes through to Vite's proxy
untouched. That middleware must not read the request body before calling
`next()`, or the proxied request hangs. In development the server render also
fetches from this server (`SSR_API_ENDPOINT`, read in
`server/NetworkUtils.res`), so SSR and the browser always see the same backend,
real or mocked. As a side effect SSR now follows `API_PROXY_TARGET` like the
browser does.

`/api/auth` is not intercepted, so better-auth screens (login, email
verification) still reflect your real session.

## Storybook

```sh
nvm use                 # Node 22, from .nvmrc
yarn storybook          # http://localhost:6006
yarn storybook:smoke    # with Storybook running: render every story, fail on errors
yarn build-storybook    # static build in storybook-static/
```

Storybook 10 needs Node 20.19+ or 22.12+. The repo's `.nvmrc` pins Node 22,
the same major as the production image. nvm's global default is left alone,
so run `nvm use` in each new terminal; on an older Node, Storybook exits with a
message saying so. `yarn lint` needs it too: the Storybook lint plugin is
ESM-only, and Node 20 fails to load it with `ERR_REQUIRE_ESM`.

Stories live in `src/stories/<level>/`, one `<Component>.stories.tsx` per
component beside the ReScript wrapper it renders, `<Component>Story.res`.
Keeping them out of `src/components` keeps the component folders readable.
`.storybook/preview.tsx` wraps every story in what the app provides: Tailwind,
the English catalogs, the language provider, a router, and a Relay environment.

- **Theme:** the toolbar's Theme switch renders the story in light or dark
  mode. It sets the same `dark` class the app's layout does, on `<html>`, so
  dialogs and drawers are themed too.
- **Router:** components that read the URL or their route's loader data take
  `parameters.router`, e.g.
  `{ path: "events/:eventId", url: "/events/evt-1", loaderData: {...} }`.
  Without it the story renders at `/`.
- **Smoke test:** `yarn storybook:smoke [words...] [--dark] [--mobile] [--shots=dir]`
  renders every story, or those whose id contains a word, in Chrome. A story
  fails when it doesn't finish rendering, its play function throws, or the
  page logs an error. Mock warnings, meaning a mock of the wrong shape, are
  listed too. A failed story is retried once and listed as flaky if it then
  passes. `--mobile` renders at 390px and reports play functions that expect
  the desktop layout as notes instead of failures. It drives the
  preview directly because Storybook's own test runner needs vitest 3+.
- **Story helpers:** `src/stories/support.ts` has `must(value, what)` in place
  of `!` assertions and `pending()` for a request that never answers.

### The organism collection

`src/stories/organisms/` has stories for 96 of the 113 organisms, 563 in all.
They cover each component's real states, and every one passes
`yarn storybook:smoke` in light and dark. The rest are unused, or render no UI
of their own.

Shared fixtures live beside the stories. Import them rather than building new
rosters:

| Module | What it gives you |
| --- | --- |
| `StoryFixturesEvent` | A 14-player Tokyo roster with initials avatars, plus builders for RSVP, user, payment and connection mocks. |
| `StoryFixturesEventPage` | Activity feeds, invite candidates, recommendations and availability days for the event page sections. |
| `StoryFixturesDiscovery` | A fortnight of events, venues and court openings seen from Wed 14 Oct 2026, and `shiftClock` to pin "today" for date-grouped lists. |
| `StoryFixturesProfile` | A 22-player roster with generated portraits for ratings, match history and member search. |
| `StoryFixturesMatch` | A 20-player roster, `eventMock`, and hooks that turn RSVPs into `Rating.Player.t` with real avatar fragment refs. |
| `StoryFixturesSession` | Check-ins, guests, seed adjustments, recorded rounds and a sample event-state export. |
| `StoryFixturesTools` | Saved evenings for EventManager and the wait for its storage to load. |
| `StoryFixturesServices` | Stand-ins for the kiosk camera and analysis sidecar, Google Places, Stripe and the AI assistant. Nothing reaches a real service. |

When a component logs a genuine React error, a story may mute exactly that
message with a decorator, as `EventFullNames.stories.tsx` does. Record the bug
instead of hiding it silently.

### A story with Relay data

A component that takes a fragment ref needs a query to get one. Add a small
ReScript wrapper next to the component that runs a query spreading the
fragment and renders the component. `@genType` gives the story typed props and
the operation to hand to Storybook:

```rescript
// src/stories/organisms/ProfileModalStory.res
module Query = %relay(`
  query ProfileModalStoryQuery {
    ...ProfileModal_viewer
  }
`)

@genType.import(("relay-runtime", "ConcreteRequest"))
type concreteRequest

@genType
let query: concreteRequest = ProfileModalStoryQuery_graphql.node->Obj.magic

@genType @react.component
let make = (~isOpen=true) => {
  let data = Query.use(~variables=())
  <ProfileModal isOpen onClose={() => ()} query=data.fragmentRefs />
}
```

Then run `yarn rescript-relay-compiler` and `yarn res:build`, and write the
story against the generated `ProfileModalStory.gen.tsx`:

```tsx
import { make as ProfileModalStory, query } from "./ProfileModalStory.gen";

export default {
  component: ProfileModalStory,
  parameters: { relay: { query, scenario: "new-user" } },
};

export const EmailOnFile = {
  parameters: {
    relay: { query, scenario: "new-user", mocks: { User: { email: "player@example.com" } } },
  },
};
```

`parameters.relay` takes:

- `query`: the operation to load before the story renders.
- `variables`: optional.
- `scenario`: optional. Starts from that dev scenario's `mocks`.
- `mocks`: optional, merged over the scenario type by type and field by field.

Storybook deep-merges a story's parameters into its component's, so a story
can override single fields: `parameters: { relay: { mocks: { Event: { price: 1500 } } } }`
keeps the component-level query and every other mock.

A component without Relay data still gets a small wrapper when its props are
ReScript records or variants: build the fixtures in ReScript, where the types
are checked, and expose a `~state` poly-variant prop that picks one, so each
story is one preset.

The query result is in the store before the first render, so the component
never suspends and a play function can assert immediately. Later requests from
the story, such as refetches and mutations, are answered from the same mocks.
See `ProfileModal.stories.tsx` and `DuprConnectCard.stories.tsx`.
