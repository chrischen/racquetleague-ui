%%raw("import { t } from '@lingui/macro'")
open LangProvider.Router

/* The play queues, as a card. Joining is three steps down the card: choose
   Competitive or Practice, say when you can play and with whom, join.

   A queue belongs to a place, not to a club: anyone signed in can queue
   where they play, whichever clubs they are in. The card takes a venue and
   shows that venue's queues (a venue with none shows nothing), or a region
   and shows the region's own: whoever joins those plays at any of its
   venues, with players who queued at one or on an event that is open there.

   Either way the queue looks for a game with room for the whole party: an
   event anyone can join that fits (the party goes on it as anyone joining
   would: on its pending list when it is to be paid for), or others in the
   queue, for whom an event is made. Only the top of `make` knows where the queues come from.
   Everything below it works on a queue by its id (reading it again, finding
   who can be added to a party), so a queue reached another way (a region's,
   say) would only change the top.

   Competitive is one pool players join for a rated doubles game, alone or
   with up to two others. A player is put in any four near their level; what
   kind of four is the party's make-up to decide, and "Prefer DUPR" leans the
   choice towards other DUPR players. When a game is made its event is held at
   the venue and belongs to no club, so there is no page of its own to go to.

   Practice is unrated. Its event is made as soon as two can play at the same
   time (a party counts once it has anyone else), and whoever is on it goes on
   waiting, the card showing the event and who is on it, while the queue adds
   players until there are four.

   When: the venue's week ahead, a day at a time, and on each day three
   times of day (morning, afternoon, evening). Those are the only choices,
   so players who tick one have ticked the same hours. A player ticks every
   time they could play and gets one game, with others who ticked the same
   one. Each time shows how many of the queue's players have it, and is
   coloured by how busy it is. What they tick is kept as their availability
   (the same hours the availability pages keep), and while they wait they
   can tick and untick, keeping their place.

   While the viewer waits the card asks the server again every few seconds: a
   match is made by whoever joins next, or by the queue's time limit, not by
   anything the viewer does. */

module LocationFragment = %relay(`
  fragment PlayQueueCard_location on Location {
    id
    playQueue { ...PlayQueueCard_queue }
    practiceQueue { ...PlayQueueCard_queue }
  }
`)

/* A region's own queues: for playing at any of its venues. */
module RegionFragment = %relay(`
  fragment PlayQueueCard_region on PlayQueueRegion {
    id
    playQueue { ...PlayQueueCard_queue }
    practiceQueue { ...PlayQueueCard_queue }
  }
`)

module QueueFragment = %relay(`
  fragment PlayQueueCard_queue on PlayQueue {
    id
    practice
    minPlayers
    maxWaitMinutes
    location { id name }
    viewerChoice
    dates
    viewerAvailability { localDate intervals { startHour endHour } }
    viewerTicket {
      id
      queuedAt
      categories
      dupr
      availability { localDate intervals { startHour endHour } }
      players { id lineUsername picture }
      event {
        id
        startDate
        endDate
        tags
        rsvps(first: 10) {
          edges {
            node {
              id
              listType
              user { id lineUsername }
            }
          }
        }
      }
    }
    tickets {
      id
      players { id }
      availability { localDate intervals { startHour endHour } }
    }
  }
`)

module ViewerFragment = %relay(`
  fragment PlayQueueCard_viewer on Viewer {
    user {
      id
      dupr { access needsReconnect }
    }
    # The session's user carries no gender (it is built from the sign-in
    # session, not the database); the profile is the stored user.
    profile {
      id
      gender
    }
  }
`)

module RefreshQuery = %relay(`
  query PlayQueueCardRefreshQuery($id: ID!) {
    playQueue(id: $id) {
      ...PlayQueueCard_queue
    }
  }
`)

module JoinMutation = %relay(`
  mutation PlayQueueCardJoinMutation($input: JoinPlayQueueInput!) {
    joinPlayQueue(input: $input) {
      errors { message }
      event { id }
      playQueue { ...PlayQueueCard_queue }
    }
  }
`)

module SetTimesMutation = %relay(`
  mutation PlayQueueCardSetTimesMutation($input: SetPlayQueueAvailabilityInput!) {
    setPlayQueueAvailability(input: $input) {
      errors { message }
      event { id }
      playQueue { ...PlayQueueCard_queue }
    }
  }
`)

module LeaveMutation = %relay(`
  mutation PlayQueueCardLeaveMutation($queueId: ID!) {
    leavePlayQueue(queueId: $queueId) {
      errors { message }
      playQueue { ...PlayQueueCard_queue }
    }
  }
`)

/* How often the queue is read again while the viewer waits. */
let pollMs = 15000
/* A ticket's players: the viewer and up to two they add. */
let maxPartners = 2

let link = "font-semibold text-lime-300 hover:underline focus:outline-none focus-visible:ring-2 focus-visible:ring-lime-300"
let chip = "inline-flex items-center rounded border border-gray-700 px-2 py-0.5 font-mono text-[10px] text-gray-300"

/* The server answers a refused join with a code; the wording is ours. */
let errorCopy = (code: string): string => {
  let ts = Lingui.UtilString.t
  switch code {
  | "NOT_LOGGED_IN" => ts`Sign in to use the play queue.`
  | "NOT_A_MEMBER" => ts`You can't use this play queue.`
  | "QUEUE_UNAVAILABLE" | "INVALID_QUEUE" => ts`The play queue isn't available.`
  | "GENDER_REQUIRED" => ts`Set your gender in your profile to use the play queue.`
  | "PARTNER_GENDER_REQUIRED" =>
    ts`Someone in your party hasn't set their gender in their profile yet.`
  | "CATEGORY_MISMATCH" => ts`Your party can't play one of the kinds of game you chose.`
  | "PARTY_TOO_LARGE" => ts`A party can be three players at most.`
  | "PARTNER_NOT_A_MEMBER" | "INVALID_PARTNER" | "PARTNER_IS_SELF" | "PARTNER_DUPLICATE" =>
    ts`Everyone in your party must be able to use this queue.`
  | "ALREADY_QUEUED" => ts`You're already in this queue.`
  | "PARTNER_ALREADY_QUEUED" => ts`Someone in your party is already in this queue.`
  | "DUPR_LINK_REQUIRED" => ts`Link your DUPR account to queue for DUPR matches.`
  | "DUPR_UNVERIFIED" => ts`DUPR didn't confirm your account just now. Try again in a moment.`
  | "DUPR_RECONNECT_REQUIRED" =>
    ts`Your DUPR connection has expired. Reconnect DUPR in your settings to queue for DUPR matches.`
  | "DUPR_NO_RATING" => ts`Your DUPR account has no doubles rating yet, so it can't queue for DUPR matches.`
  | "DUPR_RESTRICTED" => ts`DUPR doesn't allow your account to play rated matches.`
  | "PARTNER_DUPR_REQUIRED" =>
    ts`Everyone in your party needs a linked DUPR account for DUPR matches.`
  | "NOT_QUEUED" => ts`You're not in this queue.`
  | "TIME_REQUIRED" => ts`Choose when you can play.`
  | "NOT_TICKET_OWNER" => ts`Only whoever queued your party can change when it plays.`
  | "INVALID_WINDOW" => ts`Choose a start and an end time for each day.`
  | _ => ts`Something went wrong. Try again.`
  }
}

/* A stretch of time, roughly: "45 min", "4 h". */
let span = (minutes: int): string => {
  let ts = Lingui.UtilString.t
  minutes < 60
    ? max(1, minutes)->Int.toString ++ " " ++ ts`min`
    : ((minutes + 30) / 60)->Int.toString ++ " " ++ ts`h`
}

/* Time on a running clock: "04:07", "1:12:30". */
let elapsed = (seconds: int): string => {
  let two = n => n->Int.toString->String.padStart(2, "0")
  let s = max(0, seconds)
  s >= 3600
    ? (s / 3600)->Int.toString ++ ":" ++ two(mod(s / 60, 60)) ++ ":" ++ two(mod(s, 60))
    : two(s / 60) ++ ":" ++ two(mod(s, 60))
}

/* Someone the viewer can add to their party. */
type partner = {
  id: string,
  name: string,
  picture: option<string>,
  gender: option<RelaySchemaAssets_graphql.enum_Gender>,
}

let initials = (name: string): string =>
  name
  ->String.trim
  ->String.split(" ")
  ->Array.filterMap(word => word->String.charAt(0) == "" ? None : Some(word->String.charAt(0)))
  ->Array.slice(~start=0, ~end=2)
  ->Array.join("")
  ->String.toUpperCase

/* Who can be added to a party: anyone, so there is no list to pick from, and
   a player is found by typing some of their name. The queue answers with
   each one's gender, so the card knows what the party can play. Asked for as
   the name is typed, not with the page. */
module MembersQuery = %relay(`
  query PlayQueueCardMembersQuery($id: ID!, $search: String) {
    playQueue(id: $id) {
      id
      members(search: $search) {
        id
        lineUsername
        fullName
        picture
        gender
      }
    }
  }
`)

/* The fewest letters the server looks a name up from. */
let minSearch = 2

module MemberResults = {
  @react.component
  let make = (
    ~queueId: string,
    ~search: string,
    ~excludeIds: array<string>,
    ~onSelected: partner => unit,
  ) => {
    open Lingui.Util
    let data = MembersQuery.use(~variables={id: queueId, search})
    let shown =
      data.playQueue
      ->Option.map(q => q.members)
      ->Option.getOr([])
      ->Array.map((m): partner => {
        id: m.id,
        name: switch (m.lineUsername, m.fullName) {
        | (Some(name), _) if name != "" => name
        | (_, Some(name)) if name != "" => name
        | _ => "?"
        },
        picture: m.picture,
        gender: m.gender,
      })
      ->Array.filter(m => !(excludeIds->Array.includes(m.id)))
    shown->Array.length == 0
      ? <li className="px-3 py-3 text-center text-xs text-gray-500"> {t`No players found`} </li>
      : shown
        ->Array.map(m =>
          <li key=m.id>
            <button
              type_="button"
              onClick={_ => onSelected(m)}
              className="flex w-full items-center gap-2.5 px-3 py-2 text-left transition-colors hover:bg-gray-800 focus:bg-gray-800 focus:outline-none">
              {switch m.picture {
              | Some(src) if src != "" =>
                <img src alt="" className="h-6 w-6 flex-shrink-0 rounded-full object-cover" />
              | _ =>
                <span
                  className="flex h-6 w-6 flex-shrink-0 items-center justify-center rounded-full bg-gray-700 font-mono text-[9px] font-bold text-gray-200">
                  {initials(m.name)->React.string}
                </span>
              }}
              <span className="min-w-0 truncate text-xs font-medium text-gray-100">
                {m.name->React.string}
              </span>
            </button>
          </li>
        )
        ->React.array
  }
}

module MemberPicker = {
  @react.component
  let make = (
    ~queueId: string,
    ~excludeIds: array<string>,
    ~onSelected: partner => unit,
    ~onClose: unit => unit,
  ) => {
    open Lingui.Util
    let ts = Lingui.UtilString.t
    let (search, setSearch) = React.useState(() => "")
    // What is asked of the server: what was typed, once the typing pauses.
    let (wanted, setWanted) = React.useState(() => "")
    React.useEffect(() => {
      let timer = setTimeout(() => setWanted(_ => search->String.trim), 250)
      Some(() => clearTimeout(timer))
    }, [search])
    let note = text => <li className="px-3 py-3 text-center text-xs text-gray-500"> {text} </li>
    <div>
      <div
        className="flex items-center gap-2 rounded-lg border border-gray-700 bg-[#0d1116] px-3 py-2 focus-within:border-lime-300">
        <Lucide.Search size=14 className="flex-shrink-0 text-gray-500" \"aria-hidden"="true" />
        <input
          autoFocus=true
          type_="text"
          value=search
          ariaLabel={ts`Search players...`}
          placeholder={ts`Search players...`}
          onChange={evt => {
            let value = JsxEvent.Form.target(evt)["value"]
            setSearch(_ => value)
          }}
          onKeyDown={evt => JsxEvent.Keyboard.key(evt) == "Escape" ? onClose() : ()}
          className="min-w-0 flex-1 border-0 bg-transparent p-0 text-sm text-white placeholder-gray-500 focus:outline-none focus:ring-0"
        />
        <button
          type_="button"
          ariaLabel={ts`Close`}
          onClick={_ => onClose()}
          className="flex-shrink-0 text-gray-500 hover:text-gray-200 focus:outline-none focus-visible:ring-2 focus-visible:ring-lime-300">
          <Lucide.X size=14 \"aria-hidden"="true" />
        </button>
      </div>
      <ul className="mt-1 max-h-48 overflow-y-auto rounded-lg border border-gray-800 bg-[#0d1116] py-1">
        {wanted->String.length < minSearch
          ? note(t`Type a name to find a player`)
          : <React.Suspense fallback={note(t`Searching...`)}>
              <MemberResults queueId search=wanted excludeIds onSelected />
            </React.Suspense>}
      </ul>
    </div>
  }
}

/* The two queues' colours. Whole class names, so the stylesheet has them. */
type accent = {
  text: string,
  border: string,
  bg: string,
  tint: string,
  ring: string,
  hover: string,
  check: string,
}
let lime = {
  text: "text-lime-300",
  border: "border-lime-300",
  bg: "bg-lime-300",
  tint: "bg-lime-300/10",
  ring: "focus-visible:ring-lime-300",
  hover: "hover:border-lime-300 hover:text-lime-300",
  check: "text-lime-400 focus:ring-lime-300",
}
let cyan = {
  text: "text-cyan-300",
  border: "border-cyan-300",
  bg: "bg-cyan-300",
  tint: "bg-cyan-300/10",
  ring: "focus-visible:ring-cyan-300",
  hover: "hover:border-cyan-300 hover:text-cyan-300",
  check: "text-cyan-400 focus:ring-cyan-300",
}

/* Messages with numbers in them, each in a function of its own: a name a
   message uses must be bound once where it is written, or the compiled
   output renames it and the message with it. */
let waitingText = (n: int): string => {
  let ts = Lingui.UtilString.t
  let count = n->Int.toString
  ts`${count} waiting`
}
let holdText = (~players: int, ~minutes: int): string => {
  let ts = Lingui.UtilString.t
  let needed = players->Int.toString
  let wait = span(minutes)
  ts`Matches at ${needed} players, or after ${wait}`
}
let readyOfText = (~ready: int, ~slots: int): string => {
  let ts = Lingui.UtilString.t
  let readyText = ready->Int.toString
  let slotsText = slots->Int.toString
  ts`${readyText}/${slotsText} ready`
}
let playersOfText = (~on: int, ~slots: int): string => {
  let ts = Lingui.UtilString.t
  let joined = on->Int.toString
  let size = slots->Int.toString
  ts`${joined}/${size} players`
}
let soFarText = (~on: int, ~slots: int): string => {
  let ts = Lingui.UtilString.t
  let joined = on->Int.toString
  let size = slots->Int.toString
  ts`${joined} of ${size} players so far. Members who join the queue are added to your game until it's full.`
}
let heldText = (~players: int, ~minutesLeft: int): string => {
  let ts = Lingui.UtilString.t
  let needed = players->Int.toString
  let left = span(minutesLeft)
  ts`Your game is made once ${needed} players who can play together are waiting. In ${left}, it's made as soon as any four can.`
}
let partyOfText = (n: int): string => {
  let ts = Lingui.UtilString.t
  let members = n->Int.toString
  ts`Party of ${members}`
}
let competitiveBlurb = (): string => {
  let ts = Lingui.UtilString.t
  ts`Rated doubles with players near your level. You're put on an open event that fits, or one is created for four of you, at a time you picked.`
}
let practiceBlurb = (): string => {
  let ts = Lingui.UtilString.t
  ts`Unrated play and drilling. You're put on an open event that fits, or one is created as soon as two of you can play at the same time and filled to four.`
}

let two = (n: int): string => n->Int.toString->String.padStart(2, "0")
let clock = (d: Date.t): string => two(d->Date.getHours) ++ ":" ++ two(d->Date.getMinutes)
let dayStart = (d: Date.t): float =>
  Date.makeWithYMD(
    ~year=d->Date.getFullYear,
    ~month=d->Date.getMonth,
    ~date=d->Date.getDate,
  )->Date.getTime

/* A stretch of time as the viewer's own clock has it: "Today · 19:00–22:00". */
let whenText = (~now: float, startDate: Date.t, endDate: Date.t): string => {
  let ts = Lingui.UtilString.t
  let days = Math.round((dayStart(startDate) -. dayStart(Date.fromTime(now))) /. 86400000.)
  let day =
    days == 0. ? ts`Today` : days == 1. ? ts`Tomorrow` : startDate->Date.toLocaleDateString
  day ++ " · " ++ clock(startDate) ++ "–" ++ clock(endDate)
}

/* The times of day a player queues for, on the venue's clock: the only
   choices there are, so that those who tick one have ticked the same. */
type part = {id: string, startHour: int, endHour: int}
let parts: array<part> = [
  {id: "morning", startHour: 9, endHour: 12},
  {id: "afternoon", startHour: 13, endHour: 17},
  {id: "evening", startHour: 18, endHour: 22},
]
let partLabel = (p: part): string => {
  let ts = Lingui.UtilString.t
  switch p.id {
  | "morning" => ts`Morning`
  | "afternoon" => ts`Afternoon`
  | _ => ts`Evening`
  }
}
let partHours = (p: part): string =>
  TimeWindow.hourLabel(p.startHour->Float.fromInt) ++ "–" ++ TimeWindow.hourLabel(p.endHour->Float.fromInt)
/* A time of day on a date (YYYY-MM-DD), as one string. */
let pickKey = (date: string, p: part): string => date ++ "|" ++ p.id
/* Hours (start, end) put someone in a time of day when they cover a game's
   length of it: the hour a game leaves over of a morning does not. */
let gameHours = 2
let within = (p: part, hours: array<(int, int)>): bool =>
  hours->Array.some(((startHour, endHour)) =>
    Math.Int.min(p.endHour, endHour) - Math.Int.max(p.startHour, startHour) >= gameHours
  )
let playersText = (n: int): string => {
  let ts = Lingui.UtilString.t
  let count = n->Int.toString
  n == 1 ? ts`1 player` : ts`${count} players`
}

/* The hour it is now, on the viewer's clock. */
let hourNow = (): float => {
  let d = Date.make()
  Float.fromInt(d->Date.getHours) +. Float.fromInt(d->Date.getMinutes) /. 60.
}
/* Whether enough of a time of day is still ahead today to play in: the
   server's rule (half an hour), so the card can say so before it is asked. */
let stillAhead = (p: part): bool =>
  Float.fromInt(p.endHour) -. Math.max(Float.fromInt(p.startHour), hourNow()) >= 0.5

/* How busy a time is, as a colour over its card: nothing for nobody, then
   from a cool green through amber to a hot red as it nears `busiest`, and
   stronger with it. */
let heatStyle = (~players: int, ~busiest: int): option<ReactDOM.Style.t> =>
  if players <= 0 {
    None
  } else {
    let heat = Math.min(1., players->Int.toFloat /. Math.Int.max(busiest, 1)->Int.toFloat)
    let hue = (205. -. 190. *. heat)->Float.toFixed(~digits=0)
    let deep = (175. -. 190. *. heat)->Float.toFixed(~digits=0)
    let strong = (0.22 +. 0.5 *. heat)->Float.toFixed(~digits=2)
    let faint = (0.08 +. 0.2 *. heat)->Float.toFixed(~digits=2)
    Some(
      ReactDOM.Style.make(
        ~backgroundImage=`linear-gradient(135deg, hsla(${hue}, 85%, 50%, ${strong}), hsla(${deep}, 90%, 40%, ${faint}))`,
        (),
      ),
    )
  }

module Step = {
  @react.component
  let make = (~n: int, ~label: string, ~accent: accent=?) =>
    <div className="mb-3 flex items-center gap-3">
      <span
        className={"flex h-6 w-6 items-center justify-center rounded-full border font-mono text-[10px] font-bold " ++
        switch accent {
        | Some(a) => a.border ++ " " ++ a.text
        | None => "border-gray-600 text-gray-300"
        }}>
        {n->Int.toString->React.string}
      </span>
      <span className="font-mono text-[10px] font-bold uppercase tracking-[0.14em] text-gray-400">
        {label->React.string}
      </span>
      <span className="h-px flex-1 bg-gray-800" ariaHidden=true />
    </div>
}

module Connector = {
  @react.component
  let make = (~accent: accent) =>
    <div className="mx-auto flex h-8 w-4 items-center justify-center" ariaHidden=true>
      <span className={"h-full border-l border-dashed " ++ accent.border} />
    </div>
}

/* One of the two queues, to choose. */
module QueueChoice = {
  @react.component
  let make = (
    ~accent: accent,
    ~selected: bool,
    ~icon: React.element,
    ~title: string,
    ~blurb: string,
    ~footer: string,
    ~onSelect: unit => unit,
  ) =>
    <button
      type_="button"
      role="radio"
      ariaChecked={selected ? #"true" : #"false"}
      onClick={_ => onSelect()}
      className={"group relative overflow-hidden rounded-lg border px-5 py-4 text-left transition-colors focus:outline-none focus-visible:ring-2 " ++
      accent.ring ++
      " " ++ (
        selected
          ? accent.border ++ " " ++ accent.tint
          : "border-gray-700 bg-[#11151b] hover:border-gray-500"
      )}>
      <span
        className={"absolute bottom-0 left-0 top-0 w-1 " ++ (selected ? accent.bg : "bg-gray-700")}
        ariaHidden=true
      />
      <span className="flex items-start gap-4">
        <span
          className={"flex h-11 w-11 flex-shrink-0 items-center justify-center rounded-md border " ++ (
            selected
              ? accent.border ++ " " ++ accent.tint ++ " " ++ accent.text
              : "border-gray-700 text-gray-500"
          )}>
          {icon}
        </span>
        <span className="min-w-0">
          <span className="block text-lg font-extrabold"> {title->React.string} </span>
          <span className="mt-1 block text-sm leading-relaxed text-gray-400">
            {blurb->React.string}
          </span>
        </span>
      </span>
      <span className="mt-4 block font-mono text-[10px] uppercase text-gray-500">
        {footer->React.string}
      </span>
    </button>
}

@react.component
let make = (
  /* The venue the card was opened from: its queues are the ones shown. */
  ~location: RescriptRelay.fragmentRefs<[> #PlayQueueCard_location]>=?,
  /* Or the region: its own queues, for playing at any of its venues. */
  ~region: RescriptRelay.fragmentRefs<[> #PlayQueueCard_region]>=?,
  ~viewer: option<RescriptRelay.fragmentRefs<[> #PlayQueueCard_viewer]>>,
) => {
  open Lingui.Util
  let ts = Lingui.UtilString.t
  let location = LocationFragment.useOpt(location)
  let region = RegionFragment.useOpt(region)
  let viewer = ViewerFragment.useOpt(viewer)
  let environment = RescriptRelay.useEnvironmentFromContext()
  let navigate = LangProvider.Router.useNavigate()
  let (commitJoin, joining) = JoinMutation.use()
  let (commitLeave, leaving) = LeaveMutation.use()

  let (commitTimes, settingTimes) = SetTimesMutation.use()

  // Where the queues come from: the venue's. This is the only place that
  // knows; a queue reached another way would be read here.
  let competitive = QueueFragment.useOpt(
    switch region {
    | Some(r) => r.playQueue->Option.map(q => q.fragmentRefs)
    | None => location->Option.flatMap(l => l.playQueue)->Option.map(q => q.fragmentRefs)
    },
  )
  let practice = QueueFragment.useOpt(
    switch region {
    | Some(r) => r.practiceQueue->Option.map(q => q.fragmentRefs)
    | None => location->Option.flatMap(l => l.practiceQueue)->Option.map(q => q.fragmentRefs)
    },
  )
  let anywhere = region->Option.isSome
  // Both of an owner's queues play at one venue, so they share their days and
  // the viewer's availability on them.
  let anyQueue = competitive->Option.orElse(practice)
  let dates = anyQueue->Option.map(q => q.dates)->Option.getOr([])
  let today = dates->Array.get(0)

  let (dupr, setDupr) = React.useState(() => false)
  // When: the times of day they tick, each as `pickKey`. It starts as what
  // their availability already says for the queue's days.
  let (picked, setPicked) = React.useState((): array<string> =>
    anyQueue
    ->Option.map(q => q.viewerAvailability)
    ->Option.getOr([])
    ->Array.flatMap(d => {
      let hours = d.intervals->Array.map(i => (i.startHour, i.endHour))
      parts->Array.filter(p => within(p, hours))->Array.map(p => pickKey(d.localDate, p))
    })
  )
  // The day whose times are shown: the first, until they choose another.
  let (shownDate, setShownDate) = React.useState((): option<string> => None)
  let (partners, setPartners) = React.useState((): array<partner> => [])
  let (adding, setAdding) = React.useState(() => false)
  let (error, setError) = React.useState((): option<string> => None)
  // The viewer's ticket went without their leaving: they were matched, or
  // their practice game has its four.
  let (matched, setMatched) = React.useState(() => false)
  let (filled, setFilled) = React.useState(() => false)
  let leftByChoice = React.useRef(false)
  let (now, setNow) = React.useState(() => Date.now())

  let queueIds = [competitive, practice]->Array.filterMap(q => q->Option.map(q => q.id))
  let queueKey = queueIds->Array.join(" ")
  let waitingCompetitive = competitive->Option.flatMap(q => q.viewerTicket)->Option.isSome
  let waitingPractice = practice->Option.flatMap(q => q.viewerTicket)->Option.isSome
  // Which queue is shown, by whether it is the practice one: the one the
  // viewer waits in, the only one there is, or none until they choose.
  let (chosen, setChosen) = React.useState((): option<bool> =>
    if waitingPractice && !waitingCompetitive {
      Some(true)
    } else if waitingCompetitive {
      Some(false)
    } else {
      switch (competitive, practice) {
      | (Some(_), None) => Some(false)
      | (None, Some(_)) => Some(true)
      | _ => None
      }
    }
  )
  let queue = switch chosen {
  | Some(true) => practice
  | Some(false) => competitive
  | None => None
  }
  let ticket = queue->Option.flatMap(q => q.viewerTicket)
  let waiting = waitingCompetitive || waitingPractice

  // While the viewer waits: the clock every second, the queue every few.
  React.useEffect2(() =>
    if waiting {
      let clock = setInterval(() => setNow(_ => Date.now()), 1000)
      let poll = setInterval(() =>
        queueIds->Array.forEach(id =>
          RefreshQuery.fetch(
            ~environment,
            ~variables={id: id},
            ~fetchPolicy=RescriptRelay.NetworkOnly,
            ~onResult=_ => (),
          )
        )
      , pollMs)
      Some(
        () => {
          clearInterval(clock)
          clearInterval(poll)
        },
      )
    } else {
      None
    }
  , (waiting, queueKey))

  let wasWaiting = React.useRef(waitingCompetitive)
  React.useEffect1(() => {
    if wasWaiting.current && !waitingCompetitive && !leftByChoice.current {
      setMatched(_ => true)
    }
    wasWaiting.current = waitingCompetitive
    leftByChoice.current = false
    None
  }, [waitingCompetitive])
  let wasPractising = React.useRef(waitingPractice)
  React.useEffect1(() => {
    if wasPractising.current && !waitingPractice && !leftByChoice.current {
      setFilled(_ => true)
    }
    wasPractising.current = waitingPractice
    leftByChoice.current = false
    None
  }, [waitingPractice])

  let gender = viewer->Option.flatMap(v => v.profile)->Option.flatMap(u => u.gender)
  // A man and a woman who queue together are queueing for mixed doubles:
  // that is what their party is, and the server makes it so.
  let partyGenders = Array.concat([gender], partners->Array.map(p => p.gender))
  let bothGenders =
    partyGenders->Array.some(g => g == Some(Female)) &&
      partyGenders->Array.some(g => g == Some(Male))

  let countOf = (q: option<QueueFragment.Types.fragment>): int =>
    q
    ->Option.map(q => q.tickets->Array.reduce(0, (n, ticket) => n + ticket.players->Array.length))
    ->Option.getOr(0)

  // A time of day that can still be played in: any on a later day, today's
  // while enough of it is left.
  let ahead = (date: string, p: part): bool => Some(date) != today || stillAhead(p)
  let isPicked = (date: string, p: part): bool =>
    picked->Array.includes(pickKey(date, p)) && ahead(date, p)
  let togglePick = (date: string, p: part) => {
    setError(_ => None)
    let key = pickKey(date, p)
    setPicked(current =>
      current->Array.includes(key) ? current->Array.filter(k => k != key) : Array.concat(current, [key])
    )
  }
  let timeReady = dates->Array.some(date => parts->Array.some(p => isPicked(date, p)))
  // Times of day as the days of availability the server takes: every one of
  // the queue's days, one with nothing ticked as empty, so that what is
  // stored is what is shown.
  let daysInput = (on: (string, part) => bool): array<
    RelaySchemaAssets_graphql.input_AvailabilityDayInput,
  > =>
    dates->Array.map((localDate): RelaySchemaAssets_graphql.input_AvailabilityDayInput => {
      localDate,
      intervals: parts
      ->Array.filter(p => on(localDate, p))
      ->Array.map((p): RelaySchemaAssets_graphql.input_IntervalInput => {
        startHour: p.startHour,
        endHour: p.endHour,
      }),
    })
  // How many of a queue's players can play at a time of day.
  let playersAt = (queue: QueueFragment.Types.fragment, date: string, p: part): int =>
    queue.tickets->Array.reduce(0, (n, ticket) =>
      ticket.availability->Array.some(d =>
        d.localDate == date && within(p, d.intervals->Array.map(i => (i.startHour, i.endHour)))
      )
        ? n + ticket.players->Array.length
        : n
    )
  // A date on the venue's calendar, read as a day on the viewer's own.
  let dayOf = (date: string): Date.t => Date.fromString(date ++ "T00:00:00")
  let dateLabel = (date: string): string =>
    Some(date) == today
      ? ts`Today`
      : Some(date) == dates->Array.get(1)
      ? ts`Tomorrow`
      : dayOf(date)->Date.toLocaleDateStringWithLocaleAndOptions(
          "default",
          {weekday: #short, month: #short, day: #numeric},
        )
  // The times that are on, soonest first, each with what to call it.
  let timesOf = (on: (string, part) => bool): array<(string, string)> =>
    dates->Array.flatMap(date =>
      parts
      ->Array.filter(p => on(date, p))
      ->Array.map(p => (pickKey(date, p), dateLabel(date) ++ " · " ++ partLabel(p) ++ " " ++ partHours(p)))
    )

  // Anyone signed in may use a venue's queues; the server decides.
  switch (competitive->Option.orElse(practice), viewer->Option.flatMap(v => v.user)) {
  | (Some(_), Some(user)) =>
    // `unverified` only means DUPR hasn't been asked about this player in the
    // last day, which is the usual state: joining asks again, and answers
    // with DUPR_UNVERIFIED or DUPR_RESTRICTED if it comes to that.
    let duprAccess = user.dupr->Option.map(d => d.access)
    // The link has no token left to ask DUPR with: joining for DUPR would be
    // refused (DUPR_RECONNECT_REQUIRED) once DUPR's last answer is a day old.
    let duprReconnect = user.dupr->Option.map(d => d.needsReconnect)->Option.getOr(false)
    let duprReady = switch duprAccess {
    | Some(Restricted) | None => false
    | Some(_) => !duprReconnect
    }
    let accentOf = (practice: bool) => practice ? cyan : lime

    let choose = (practice: bool) => {
      setError(_ => None)
      setChosen(_ => Some(practice))
    }

    let join = (queue: QueueFragment.Types.fragment) => {
      setError(_ => None)
      setMatched(_ => false)
      setFilled(_ => false)
      commitJoin(
        ~variables={
          input: {
            queueId: queue.id,
            // Any four: what kind is the party's make-up to decide.
            categories: [Open],
            dupr: !queue.practice && dupr && duprReady,
            partnerIds: partners->Array.map(p => p.id),
            days: daysInput(isPicked),
          },
        },
        ~onCompleted=({joinPlayQueue}, _) =>
          switch (joinPlayQueue.errors->Option.flatMap(e => e->Array.get(0)), joinPlayQueue.event) {
          | (Some(e), _) => setError(_ => Some(errorCopy(e.message)))
          // A competitive game is complete: go to it. A practice one may
          // still be filling, and the card is where that shows.
          | (None, Some(event)) if !queue.practice => navigate("/events/" ++ event.id, None)
          | (None, _) =>
            setPartners(_ => [])
            setAdding(_ => false)
            setNow(_ => Date.now())
          },
        ~onError=_ => setError(_ => Some(errorCopy(""))),
      )->RescriptRelay.Disposable.ignore
    }

    // While waiting: the viewer's times, set to those that are `on`. Their
    // place in the queue is kept.
    let setTimes = (queue: QueueFragment.Types.fragment, on: (string, part) => bool) => {
      setError(_ => None)
      commitTimes(
        ~variables={input: {queueId: queue.id, days: daysInput(on)}},
        ~onCompleted=({setPlayQueueAvailability: r}, _) =>
          switch (r.errors->Option.flatMap(e => e->Array.get(0)), r.event) {
          | (Some(e), _) => setError(_ => Some(errorCopy(e.message)))
          | (None, Some(event)) if !queue.practice => navigate("/events/" ++ event.id, None)
          | (None, _) => setNow(_ => Date.now())
          },
        ~onError=_ => setError(_ => Some(errorCopy(""))),
      )->RescriptRelay.Disposable.ignore
    }

    let leave = (queue: QueueFragment.Types.fragment) => {
      setError(_ => None)
      leftByChoice.current = true
      commitLeave(
        ~variables={queueId: queue.id},
        ~onCompleted=({leavePlayQueue}, _) =>
          switch leavePlayQueue.errors->Option.flatMap(e => e->Array.get(0)) {
          | Some(e) => setError(_ => Some(errorCopy(e.message)))
          | None => ()
          },
        ~onError=_ => setError(_ => Some(errorCopy(""))),
      )->RescriptRelay.Disposable.ignore
    }

    // When: a day of the queue's week, then that day's three times of day,
    // each a card to tick. `cols` is how the cards sit side by side.
    let slotPicker = (
      ~queue: QueueFragment.Types.fragment,
      ~accent: accent,
      ~on: (string, part) => bool,
      ~toggle: (string, part) => unit,
      ~busy: bool,
      ~cols: string,
    ) => {
      let shown = switch shownDate {
      | Some(date) if dates->Array.includes(date) => date
      | _ => today->Option.getOr("")
      }
      // What a card's colour is measured against: the week's busiest time,
      // and no fewer than the four a game takes.
      let busiest = dates->Array.reduce(4, (most, date) =>
        parts->Array.reduce(most, (most, p) => Math.Int.max(most, playersAt(queue, date, p)))
      )
      <div className="mt-3">
        <div className="grid grid-cols-7 gap-1 sm:gap-1.5" role="tablist">
          {dates
          ->Array.map(date => {
            let selected = date == shown
            let day = dayOf(date)
            let mine = parts->Array.some(p => on(date, p))
            let players = parts->Array.reduce(0, (most, p) => Math.Int.max(most, playersAt(queue, date, p)))
            <button
              key=date
              type_="button"
              role="tab"
              ariaSelected=selected
              onClick={_ => setShownDate(_ => Some(date))}
              className={"relative flex min-w-0 flex-col items-center rounded-lg border px-0.5 py-2 transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-white " ++ (
                selected
                  ? accent.border ++ " " ++ accent.tint ++ " text-white"
                  : "border-gray-700 bg-[#0d1116] text-gray-400 hover:border-gray-500 hover:text-white"
              )}>
              <span className="w-full truncate text-center font-mono text-[9px] font-bold uppercase">
                {(
                  Some(date) == today
                    ? ts`Today`
                    : day->Date.toLocaleDateStringWithLocaleAndOptions("default", {weekday: #short})
                )->React.string}
              </span>
              <span className="mt-0.5 text-base font-extrabold leading-none">
                {day->Date.getDate->Int.toString->React.string}
              </span>
              <span className="mt-1.5 flex h-3 items-center gap-0.5 font-mono text-[9px] text-gray-400">
                {players > 0
                  ? <>
                      <Lucide.Users size=9 \"aria-hidden"="true" />
                      {players->Int.toString->React.string}
                    </>
                  : React.null}
              </span>
              {mine
                ? <span
                    className={"absolute right-1 top-1 h-1.5 w-1.5 rounded-full " ++ accent.bg}
                    ariaHidden=true
                  />
                : React.null}
            </button>
          })
          ->React.array}
        </div>
        <div className={"mt-3 grid gap-3 " ++ cols}>
          {parts
          ->Array.map(p => {
            let open_ = ahead(shown, p)
            let selected = open_ && on(shown, p)
            let players = playersAt(queue, shown, p)
            <button
              key=p.id
              type_="button"
              ariaPressed={selected ? #"true" : #"false"}
              disabled={busy || !open_}
              onClick={_ => toggle(shown, p)}
              style=?{open_ ? heatStyle(~players, ~busiest) : None}
              className={"relative flex min-h-[7.5rem] flex-col justify-between overflow-hidden rounded-xl border-2 bg-[#0d1116] p-4 text-left transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-white disabled:cursor-not-allowed " ++ (
                !open_
                  ? "border-gray-800 opacity-40"
                  : selected
                  ? accent.border ++ " text-white shadow-lg shadow-black/40"
                  : "border-gray-700 text-gray-100 hover:border-gray-400"
              )}>
              <span className="flex items-start justify-between gap-3">
                <span className="min-w-0">
                  <span className="block text-lg font-extrabold leading-tight">
                    {partLabel(p)->React.string}
                  </span>
                  <span className="mt-1 block font-mono text-xs text-gray-300">
                    {partHours(p)->React.string}
                  </span>
                </span>
                <span
                  className={"flex h-7 w-7 flex-shrink-0 items-center justify-center rounded-md border-2 " ++ (
                    selected
                      ? accent.border ++ " " ++ accent.bg ++ " text-gray-950"
                      : "border-gray-500 bg-gray-950/40"
                  )}
                  ariaHidden=true>
                  {selected ? <Lucide.Check size=16 /> : React.null}
                </span>
              </span>
              <span className="mt-4 flex items-center gap-2">
                {!open_
                  ? <span className="text-xs font-semibold text-gray-400"> {t`Passed`} </span>
                  : players == 0
                  ? <span className="text-xs font-semibold text-gray-400"> {t`No one yet`} </span>
                  : <>
                      <Lucide.Users size=18 \"aria-hidden"="true" />
                      <span className="text-2xl font-extrabold leading-none">
                        {playersText(players)->React.string}
                      </span>
                    </>}
              </span>
            </button>
          })
          ->React.array}
        </div>
        <p className="mt-2 text-[11px] text-gray-500"> {t`Warmer colors mean more players.`} </p>
      </div>
    }

    let partyBlock = (~queueId: string, accent: accent) =>
      <div className="mt-5 border-t border-gray-800 pt-4">
        <div className="flex flex-wrap items-center gap-3">
          <span className="text-xs font-bold text-gray-300"> {t`Your party`} </span>
          <div className="flex items-center -space-x-1">
            <span
              className={"relative z-10 flex h-10 w-10 items-center justify-center rounded-full border-2 text-gray-950 " ++
              accent.border ++
              " " ++
              accent.bg}>
              <Lucide.Users size=16 \"aria-hidden"="true" />
            </span>
            {partners
            ->Array.map(p => {
              let name = p.name
              <button
                key=p.id
                type_="button"
                title=name
                ariaLabel={ts`Remove` ++ ": " ++ name}
                onClick={_ => setPartners(ps => ps->Array.filter(x => x.id != p.id))}
                className="relative z-10 flex h-10 w-10 items-center justify-center rounded-full border-2 border-[#11151b] bg-gray-700 font-mono text-[10px] font-bold text-white transition-colors hover:bg-red-900 focus:outline-none focus-visible:ring-2 focus-visible:ring-white">
                {initials(name)->React.string}
              </button>
            })
            ->React.array}
            {Belt.Array.range(0, maxPartners - partners->Array.length - 1)
            ->Array.map(index =>
              <button
                key={"empty-" ++ index->Int.toString}
                type_="button"
                ariaLabel={ts`Add a player`}
                title={ts`Add a player`}
                onClick={_ => setAdding(open_ => !open_)}
                className={"relative z-0 flex h-10 w-10 items-center justify-center rounded-full border-2 border-dashed border-gray-600 bg-[#0d1116] text-gray-400 transition-colors hover:z-20 focus:z-20 focus:outline-none focus-visible:ring-2 focus-visible:ring-white " ++
                accent.hover}>
                <Lucide.Plus size=16 \"aria-hidden"="true" />
              </button>
            )
            ->React.array}
          </div>
          <span className="text-[11px] text-gray-500">
            {t`Add up to two players. You'll be put in the same game; they're told, and can leave.`}
          </span>
        </div>
        {adding && partners->Array.length < maxPartners
          ? <div className="mt-3 max-w-sm">
              <MemberPicker
                queueId
                excludeIds={Array.concat([user.id], partners->Array.map(p => p.id))}
                onSelected={member => {
                  setPartners(ps => Array.concat(ps, [member]))
                  setAdding(_ => false)
                }}
                onClose={() => setAdding(_ => false)}
              />
            </div>
          : React.null}
      </div>

    // Steps two and three, for the queue that was chosen.
    let details = (queue: QueueFragment.Types.fragment) => {
      let accent = accentOf(queue.practice)
      let holds = !queue.practice && queue.minPlayers > 4
      let icon = (className: string) =>
        queue.practice
          ? <Lucide.Dumbbell className \"aria-hidden"="true" />
          : <Lucide.Swords className \"aria-hidden"="true" />
      <div>
        <Connector accent />
        <div className="mx-auto max-w-4xl">
          <Step n=2 label={ts`Confirm details`} accent />
          <div
            className={"relative overflow-hidden rounded-lg border bg-[#11151b] px-4 py-5 md:px-5 " ++
            accent.border}>
            <div className={"absolute bottom-0 left-0 top-0 w-1 " ++ accent.bg} ariaHidden=true />
            <div className="flex gap-4">
              <span
                className={"hidden h-12 w-12 flex-shrink-0 items-center justify-center rounded-lg border sm:flex " ++
                accent.border ++
                " " ++
                accent.tint ++
                " " ++
                accent.text}>
                {icon("h-6 w-6")}
              </span>
              <div className="min-w-0 flex-1">
                <p
                  className={"font-mono text-[10px] font-bold uppercase tracking-[0.16em] " ++
                  accent.text}>
                  {queue.practice ? t`Practice queue` : t`Competitive queue`}
                </p>
                <h2 id="play-queue-title" className="mt-1 text-xl font-extrabold">
                  {queue.practice ? t`Find players to practice with` : t`Find your next ranked match`}
                </h2>
                <p className="mt-1.5 max-w-2xl text-sm leading-relaxed text-gray-400">
                  {(queue.practice ? practiceBlurb() : competitiveBlurb())->React.string}
                </p>
              </div>
            </div>

            {queue.practice
              ? React.null
              : <label
                  className={"mt-5 flex items-start gap-3 rounded-lg border border-gray-700 bg-[#0d1116] px-3.5 py-3 transition-colors " ++ (
                    duprReady ? "cursor-pointer hover:border-gray-500" : "cursor-not-allowed opacity-70"
                  )}>
                  <input
                    type_="checkbox"
                    className={"mt-0.5 h-4 w-4 flex-shrink-0 rounded border-gray-600 bg-gray-900 " ++
                    accent.check}
                    checked={dupr && duprReady}
                    disabled={!duprReady}
                    onChange={evt => {
                      let value = JsxEvent.Form.target(evt)["checked"]
                      setDupr(_ => value)
                    }}
                  />
                  <span className="min-w-0">
                    <span className="block text-sm font-bold text-gray-200"> {t`Prefer DUPR`} </span>
                    <span className="mt-0.5 block text-xs leading-relaxed text-gray-500">
                      {duprReady
                        ? t`Leans your match towards players who also play for DUPR. When all four do, the results go to DUPR.`
                        : duprAccess == Some(Restricted)
                        ? t`DUPR doesn't allow your account to play rated matches.`
                        : duprReconnect
                        ? <>
                          {t`Your DUPR connection has expired.`}
                          {" "->React.string}
                          <Link to="/settings/profile" className=link> {t`Reconnect DUPR`} </Link>
                        </>
                        : <>
                          {t`Needs a linked DUPR account in good standing.`}
                          {" "->React.string}
                          <Link to="/settings/profile" className=link> {t`Link DUPR`} </Link>
                        </>}
                    </span>
                  </span>
                </label>}

            <fieldset className="mt-5 border-t border-gray-800 pt-5">
              <legend className="text-xs font-bold text-gray-300"> {t`When can you play?`} </legend>
              <p className="mt-2 text-xs leading-relaxed text-gray-500">
                {t`Pick every time you could play. You get one game, with players who picked the same time.`}
              </p>
              {anywhere
                ? <p className="mt-1 text-xs leading-relaxed text-gray-500">
                    {t`Your game can be at any venue in Tokyo: wherever the players or the open event you're matched with are.`}
                  </p>
                : React.null}
              {slotPicker(
                ~queue,
                ~accent,
                ~on=isPicked,
                ~toggle=togglePick,
                ~busy=false,
                ~cols="sm:grid-cols-3",
              )}
            </fieldset>

            <div
              className="mt-5 flex flex-wrap items-center gap-x-5 gap-y-2 border-y border-gray-800 py-3 font-mono text-[10px] text-gray-400">
              <span className="inline-flex items-center gap-1.5">
                <Lucide.Users size=13 className=accent.text \"aria-hidden"="true" />
                {waitingText(countOf(Some(queue)))->React.string}
              </span>
              {holds
                ? <span className="inline-flex items-center gap-1.5">
                    <Lucide.Clock3 size=13 \"aria-hidden"="true" />
                    {holdText(~players=queue.minPlayers, ~minutes=queue.maxWaitMinutes)->React.string}
                  </span>
                : React.null}
              <span className="inline-flex items-center gap-1.5">
                <Lucide.ShieldCheck className="h-3.5 w-3.5" \"aria-hidden"="true" />
                {queue.practice
                  ? t`Unrated`
                  : dupr && duprReady
                  ? t`Rating · prefers DUPR`
                  : t`Rating`}
              </span>
            </div>

            {partyBlock(~queueId=queue.id, accent)}
            {!queue.practice && bothGenders
              ? <p className="mt-3 text-xs text-gray-400">
                  {t`A party of men and women plays mixed doubles.`}
                </p>
              : React.null}
          </div>
        </div>

        <Connector accent />

        <div className="mx-auto max-w-md rounded-lg border border-gray-700 bg-[#11151b] p-4 text-center md:p-5">
          <p className={"font-mono text-[10px] font-bold uppercase tracking-[0.14em] " ++ accent.text}>
            {t`Ready to queue`}
          </p>
          <div className="mt-2 flex flex-wrap items-center justify-center gap-x-3 gap-y-1 text-xs text-gray-400">
            <span>
              {(partners->Array.length > 0 ? partyOfText(partners->Array.length + 1) : ts`Solo`)
                ->React.string}
            </span>
            <span ariaHidden=true> {"·"->React.string} </span>
            <span> {queue.practice ? t`Unrated` : t`Rated`} </span>
          </div>
          {switch timesOf(isPicked) {
          | [] =>
            <p className="mt-2 text-xs font-medium text-amber-300"> {t`Choose when you can play`} </p>
          | times =>
            <div className="mt-2 space-y-1 font-mono text-xs font-bold text-gray-200">
              {times->Array.map(((key, text)) => <p key> {text->React.string} </p>)->React.array}
            </div>
          }}
          <button
            type_="button"
            disabled={joining || !timeReady}
            onClick={_ => join(queue)}
            className={"mt-4 inline-flex h-12 w-full items-center justify-center gap-2 rounded-md px-5 text-sm font-extrabold text-gray-950 transition-opacity hover:opacity-90 focus:outline-none focus-visible:ring-2 focus-visible:ring-white disabled:cursor-not-allowed disabled:opacity-50 " ++
            accent.bg}>
            {icon("h-4 w-4")}
            {joining ? t`Joining...` : queue.practice ? t`Join practice` : t`Join competitive`}
          </button>
          <p className="mt-3 text-[11px] leading-relaxed text-gray-500">
            {t`We'll notify you when your match is ready.`}
          </p>
        </div>
      </div>
    }

    // The viewer's wait in the queue that is shown.
    let searching = (
      queue: QueueFragment.Types.fragment,
      mine: QueueFragment.Types.fragment_viewerTicket,
    ) => {
      let accent = accentOf(queue.practice)
      let seconds =
        ((now -. mine.queuedAt->Util.Datetime.toDate->Date.getTime) /. 1000.)->Float.toInt
      // Only whoever queued a ticket says when it plays, and one that has its
      // event is no longer looking for a time.
      let editable =
        mine.players->Array.get(0)->Option.map(p => p.id) == Some(user.id) && mine.event->Option.isNone
      // The times of day the ticket plays at: its availability, read as them.
      let mineOn = (date: string, p: part): bool =>
        ahead(date, p) &&
        within(
          p,
          mine.availability
          ->Array.filter(d => d.localDate == date)
          ->Array.flatMap(d => d.intervals->Array.map(i => (i.startHour, i.endHour))),
        )
      let change = (date: string, p: part) => {
        let had = mineOn(date, p)
        setTimes(queue, (d, q) => d == date && q.id == p.id ? !had : mineOn(d, q))
      }
      // Practice: who is on the event, if there is one yet; until then, the
      // party. Competitive: how many the game would be chosen from.
      let onEvent =
        mine.event->Option.map(event =>
          event.rsvps
          ->Option.flatMap(r => r.edges)
          ->Option.getOr([])
          ->Array.filterMap(edge => edge->Option.flatMap(e => e.node))
          ->Array.filter(rsvp => rsvp.listType->Option.getOr(0) == 0)
          ->Array.filterMap(rsvp => rsvp.user)
          ->Array.map(u => (u.id, u.lineUsername->Option.getOr("?")))
        )
      let names =
        onEvent->Option.getOr(mine.players->Array.map(p => (p.id, p.lineUsername->Option.getOr("?"))))
      let holds = !queue.practice && queue.minPlayers > 4
      let slots = holds ? queue.minPlayers : 4
      let ready = queue.practice
        ? min(names->Array.length, slots)
        : min(queue.viewerChoice->Option.getOr(mine.players->Array.length), slots)
      let waitedMinutes = seconds / 60
      let slotClass = "flex h-7 w-7 items-center justify-center rounded border font-mono text-[9px] font-bold "
      let mineClass = accent.border ++ " " ++ accent.bg ++ " text-gray-950"
      <div className="grid md:grid-cols-[minmax(0,1fr)_auto]">
        <div className="flex items-start gap-4 px-4 py-5 md:px-5">
          <span
            className={"flex h-12 w-12 flex-shrink-0 items-center justify-center rounded-full border-2 " ++
            accent.border ++
            " " ++
            accent.tint ++
            " " ++
            accent.text}>
            {queue.practice
              ? <Lucide.Dumbbell className="h-6 w-6" \"aria-hidden"="true" />
              : <Lucide.Swords className="h-6 w-6" \"aria-hidden"="true" />}
          </span>
          <div className="min-w-0">
            <p className={"font-mono text-[10px] font-bold uppercase tracking-[0.16em] " ++ accent.text}>
              {queue.practice
                ? mine.event->Option.isSome ? t`Your practice game` : t`Looking for players`
                : t`Searching for a match`}
            </p>
            <h2 id="play-queue-title" className="mt-1 text-xl font-bold">
              {queue.practice ? t`Practice session` : t`Competitive match`}
            </h2>
            <div className="mt-2 flex flex-wrap items-center gap-1.5">
              {timesOf(mineOn)
              ->Array.map(((key, text)) => <span key className=chip> {text->React.string} </span>)
              ->React.array}
              {mine.dupr
                ? <span className={chip ++ " border-amber-500/50 text-amber-300"}>
                    {"DUPR"->React.string}
                  </span>
                : React.null}
            </div>
            {switch (queue.practice, mine.event) {
            | (true, Some(event)) =>
              let tbd = event.tags->Option.getOr([])->Array.includes("tbd")
              <>
                <p className="mt-2 text-xs leading-relaxed text-gray-400">
                  {soFarText(~on=ready, ~slots)->React.string}
                </p>
                <p className="mt-1 text-xs leading-relaxed text-gray-500">
                  {switch (tbd, event.startDate, event.endDate) {
                  | (false, Some(startDate), Some(endDate)) =>
                    whenText(
                      ~now,
                      startDate->Util.Datetime.toDate,
                      endDate->Util.Datetime.toDate,
                    )->React.string
                  | _ => React.null
                  }}
                  {" "->React.string}
                  <Link to={"/events/" ++ event.id} className=link> {t`Open the event`} </Link>
                </p>
              </>
            | (true, None) =>
              <p className="mt-2 text-xs leading-relaxed text-gray-400">
                {t`An event is created as soon as another member who can play at the same time joins. You'll be notified; you can leave this page.`}
              </p>
            | (false, _) =>
              <>
                <p className="mt-2 text-xs leading-relaxed text-gray-400">
                  {t`You'll be notified when your game is made. You can leave this page.`}
                </p>
                {holds
                  ? <p className="mt-1 text-xs leading-relaxed text-gray-500">
                      {(
                        waitedMinutes < queue.maxWaitMinutes
                          ? heldText(
                              ~players=slots,
                              ~minutesLeft=queue.maxWaitMinutes - waitedMinutes,
                            )
                          : ts`You've waited long enough: your game is made as soon as any four players can play together.`
                      )->React.string}
                    </p>
                  : React.null}
              </>
            }}
            {editable
              ? <div className="mt-3 border-t border-gray-800 pt-3">
                  <p className="text-xs font-semibold text-gray-300"> {t`Your times`} </p>
                  <p className="mt-0.5 text-[11px] text-gray-500">
                    {t`Tap a time to add or remove it. You keep your place.`}
                  </p>
                  {slotPicker(
                    ~queue,
                    ~accent,
                    ~on=mineOn,
                    ~toggle=change,
                    ~busy=settingTimes,
                    ~cols="sm:grid-cols-3 md:grid-cols-1 xl:grid-cols-3",
                  )}
                </div>
              : React.null}
          </div>
        </div>
        <div
          className="flex flex-col justify-center rounded-b-xl border-t border-gray-800 bg-[#0d1116] px-4 py-4 md:min-w-[310px] md:rounded-bl-none md:border-l md:border-t-0 md:px-5">
          <div className="flex items-center justify-between gap-4">
            <div className="flex items-center gap-1.5" ariaHidden={!queue.practice}>
              {Belt.Array.range(0, slots - 1)
              ->Array.map(index =>
                switch (queue.practice, names->Array.get(index)) {
                | (true, Some((id, name))) =>
                  <span
                    key={index->Int.toString}
                    title=name
                    className={slotClass ++ (
                      id == user.id ? mineClass : "border-gray-500 bg-gray-700 text-gray-100"
                    )}>
                    {initials(name)->React.string}
                  </span>
                | (false, _) if index == 0 =>
                  <span key={index->Int.toString} className={slotClass ++ mineClass}>
                    <Lucide.Users size=12 \"aria-hidden"="true" />
                  </span>
                | (false, _) if index < ready =>
                  <span
                    key={index->Int.toString}
                    className={slotClass ++ "border-gray-500 bg-gray-700 text-gray-100"}>
                    <Lucide.Check size=11 \"aria-hidden"="true" />
                  </span>
                | _ =>
                  <span
                    key={index->Int.toString}
                    className={slotClass ++ "border-dashed border-gray-700 text-gray-600"}>
                    {(index + 1)->Int.toString->React.string}
                  </span>
                }
              )
              ->React.array}
            </div>
            <span className="font-mono text-sm font-bold text-gray-200">
              {elapsed(seconds)->React.string}
            </span>
          </div>
          <div className="mt-3 flex items-center justify-between gap-3">
            <span className="inline-flex items-center gap-1.5 text-[11px] text-gray-400">
              <Lucide.Bell className={"h-3.5 w-3.5 " ++ accent.text} />
              {(
                queue.practice ? playersOfText(~on=ready, ~slots) : readyOfText(~ready, ~slots)
              )->React.string}
            </span>
            <button
              type_="button"
              disabled=leaving
              onClick={_ => leave(queue)}
              className="inline-flex items-center gap-1.5 text-xs font-semibold text-gray-400 transition-colors hover:text-red-300 focus:outline-none focus-visible:ring-2 focus-visible:ring-red-400 disabled:opacity-60">
              <Lucide.X size=13 \"aria-hidden"="true" />
              {queue.practice && mine.event->Option.isSome
                ? t`Stop looking for players`
                : t`Leave queue`}
            </button>
          </div>
        </div>
      </div>
    }

    let tab = (~practice: bool, ~label: string, ~busy: bool) => {
      let accent = accentOf(practice)
      let selected = chosen == Some(practice)
      <button
        type_="button"
        role="tab"
        ariaSelected=selected
        onClick={_ => choose(practice)}
        className={"inline-flex items-center gap-1.5 rounded px-2.5 py-1 font-mono text-[10px] font-bold uppercase tracking-[0.12em] transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-white " ++ (
          selected ? accent.bg ++ " text-gray-950" : "text-gray-400 hover:text-white"
        )}>
        {label->React.string}
        {busy
          ? <span
              className={"h-1.5 w-1.5 rounded-full " ++ (selected ? "bg-gray-950" : accent.bg)}
              ariaHidden=true
            />
          : React.null}
      </button>
    }
    let title = ts`Matchmaking`
    // Whoever is put on an event is told, and that is where its link is:
    // the event belongs to no club and is on no list.
    let seeEvents = <>
      {" "->React.string}
      <Link to="/notifications" className=link> {t`See your notifications`} </Link>
    </>
    let venue = anywhere
      ? Some(ts`Tokyo`)
      : competitive->Option.orElse(practice)->Option.flatMap(q => q.location)->Option.flatMap(l => l.name)

    <section
      id="play-queue"
      ariaLabelledby="play-queue-title"
      className="overflow-hidden rounded-xl border border-gray-800 bg-[#11151b] text-white shadow-lg shadow-gray-950/10">
      <div
        className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2 border-b border-gray-800 px-4 py-2.5 md:px-5">
        <div className="flex items-center gap-3">
          <div className="flex items-center gap-2">
            <span className="h-2 w-2 rounded-full bg-green-400" ariaHidden=true />
            <span className="font-mono text-[10px] font-bold uppercase tracking-[0.14em] text-gray-400">
              {title->React.string}
            </span>
          </div>
          // While the viewer waits somewhere, the way from one queue to the
          // other; before that, choosing one is step one below.
          {waiting && competitive->Option.isSome && practice->Option.isSome
            ? <div
                role="tablist"
                ariaLabel=title
                className="flex items-center gap-0.5 rounded-md border border-gray-700 bg-[#0d1116] p-0.5">
                {tab(~practice=false, ~label=ts`Competitive`, ~busy=waitingCompetitive)}
                {tab(~practice=true, ~label=ts`Practice`, ~busy=waitingPractice)}
              </div>
            : React.null}
        </div>
        {switch venue {
        | Some(name) =>
          <span className="truncate font-mono text-[10px] text-gray-500"> {name->React.string} </span>
        | None => React.null
        }}
      </div>

      {matched && !waitingCompetitive
        ? <div role="status" className="border-b border-gray-800 bg-lime-300/10 px-4 py-3 md:px-5">
            <p className="text-sm font-bold text-lime-300"> {t`You've been matched!`} </p>
            <p className="mt-1 text-xs text-gray-300">
              {t`You're on an event at a time you picked.`}
              {seeEvents}
            </p>
          </div>
        : React.null}
      {filled && !waitingPractice
        ? <div role="status" className="border-b border-gray-800 bg-cyan-300/10 px-4 py-3 md:px-5">
            <p className="text-sm font-bold text-cyan-300"> {t`Your practice game is set.`} </p>
            <p className="mt-1 text-xs text-gray-300">
              {t`It's no longer looking for players.`}
              {seeEvents}
            </p>
          </div>
        : React.null}

      {switch (queue, ticket) {
      | (Some(queue), Some(mine)) => searching(queue, mine)
      | _ =>
        <div className="bg-[#0d1116] px-3 py-4 md:px-5 md:py-5">
          <div className="mx-auto max-w-5xl">
            <Step n=1 label={ts`Choose your queue`} />
            <div className="grid gap-3 sm:grid-cols-2" role="radiogroup" ariaLabel={ts`Choose your queue`}>
              {switch competitive {
              | Some(_) =>
                <QueueChoice
                  accent=lime
                  selected={chosen == Some(false)}
                  icon={<Lucide.Swords className="h-6 w-6" \"aria-hidden"="true" />}
                  title={ts`Competitive`}
                  blurb={ts`Rated matches balanced around your rating.`}
                  footer={ts`Rating on` ++ " · " ++ waitingText(countOf(competitive))}
                  onSelect={() => choose(false)}
                />
              | None => React.null
              }}
              {switch practice {
              | Some(_) =>
                <QueueChoice
                  accent=cyan
                  selected={chosen == Some(true)}
                  icon={<Lucide.Dumbbell className="h-6 w-6" \"aria-hidden"="true" />}
                  title={ts`Practice`}
                  blurb={ts`Get repetitions and play time without rating pressure.`}
                  footer={ts`Rating off` ++ " · " ++ waitingText(countOf(practice))}
                  onSelect={() => choose(true)}
                />
              | None => React.null
              }}
            </div>
          </div>
          {switch (queue, gender) {
          | (None, _) =>
            <h2 id="play-queue-title" className="sr-only"> {title->React.string} </h2>
          // A rated game needs to know whose four it can be.
          | (Some({practice: false}), None) =>
            <div className="mx-auto mt-4 max-w-4xl rounded-lg border border-gray-700 bg-[#11151b] px-4 py-4">
              <h2 id="play-queue-title" className="text-lg font-extrabold">
                {t`Find your next ranked match`}
              </h2>
              <p className="mt-1.5 text-sm leading-relaxed text-gray-400">
                {t`Set your gender in your profile to use the play queue.`}
                {" "->React.string}
                <Link to="/settings/profile" className=link> {t`Set it in your profile`} </Link>
              </p>
            </div>
          | (Some(queue), _) => details(queue)
          }}
        </div>
      }}
      {switch error {
      | Some(message) =>
        <p role="alert" className="border-t border-gray-800 px-4 py-3 text-xs text-red-300 md:px-5">
          {message->React.string}
        </p>
      | None => React.null
      }}
    </section>
  | _ => React.null
  }
}
