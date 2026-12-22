%%raw("import { t } from '@lingui/macro'")
open LangProvider.Router

/* The play queues, as a card. Joining is three steps down the card: choose
   Competitive or Practice, say when you can play and with whom, join.

   A queue belongs to a venue, not to a club: anyone signed in can queue
   where they play, whichever clubs they are in. The card takes the venue it
   was opened from and shows that venue's queues; a venue with none shows
   nothing. Only the top of `make` knows where the queues come from.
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

   When: by default no time in particular ("Anytime"). The queue then
   matches players first: with others who have a time, the event is at
   theirs; among players with none, it is made with a date still to settle
   between them. A player can instead hold their game to times, today or
   tomorrow, which is their availability (the same hours the availability
   pages keep): by taking up a time someone already in the queue has (one
   tap), or by setting their own with the picker (a court they booked, say).
   Players with times are only put together where their hours share some.
   While they wait they can change between the two, keeping their place.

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
      anytime
      windows { startDate endDate }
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
      dupr { access }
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
  | "DUPR_UNVERIFIED" => ts`DUPR hasn't confirmed your account yet. Try again later.`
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
  ts`Rated doubles with players near your level. An event is created for the four of you at a time you can all play.`
}
let practiceBlurb = (): string => {
  let ts = Lingui.UtilString.t
  ts`Unrated play and drilling. An event is created as soon as two of you can play at the same time, and players who join after are added until it has four.`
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

/* The queue's two days, on the venue's calendar (`PlayQueue.dates`). */
type day = Today | Tomorrow
let dayKey = (day: day) => day == Today ? "today" : "tomorrow"

/* A time someone in the queue can play: a date, whole hours, and how many
   players have said exactly it. */
type slot = {
  date: string,
  startHour: int,
  endHour: int,
  players: int,
}
let slotKey = (s: slot) => s.date ++ "-" ++ s.startHour->Int.toString ++ "-" ++ s.endHour->Int.toString
let slotHours = (s: slot): string =>
  TimeWindow.hourLabel(s.startHour->Float.fromInt) ++ "–" ++ TimeWindow.hourLabel(s.endHour->Float.fromInt)
let sameHours = (w: TimeWindow.playIntent, s: slot) =>
  w.start == s.startHour->Float.fromInt && w.end == s.endHour->Float.fromInt
let slotPlayersText = (n: int): string => {
  let ts = Lingui.UtilString.t
  let count = n->Int.toString
  n == 1 ? ts`1 player` : ts`${count} players`
}
/* The most stretches a day takes. */
let maxWindows = 3

/* The hour it is now, on the viewer's clock. */
let hourNow = (): float => {
  let d = Date.make()
  Float.fromInt(d->Date.getHours) +. Float.fromInt(d->Date.getMinutes) /. 60.
}
/* Whether enough of a stretch of today is still ahead to play in: the
   server's rule (half an hour), so the card can say so before it is asked. */
let liveToday = (w: TimeWindow.playIntent): bool => w.end -. Math.max(w.start, hourNow()) >= 0.5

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
  ~location: option<RescriptRelay.fragmentRefs<[> #PlayQueueCard_location]>>,
  ~viewer: option<RescriptRelay.fragmentRefs<[> #PlayQueueCard_viewer]>>,
) => {
  open Lingui.Util
  let ts = Lingui.UtilString.t
  let location = LocationFragment.useOpt(location)
  let viewer = ViewerFragment.useOpt(viewer)
  let environment = RescriptRelay.useEnvironmentFromContext()
  let navigate = LangProvider.Router.useNavigate()
  let (commitJoin, joining) = JoinMutation.use()
  let (commitLeave, leaving) = LeaveMutation.use()

  let (commitTimes, settingTimes) = SetTimesMutation.use()

  // Where the queues come from: the venue's. This is the only place that
  // knows; a queue reached another way would be read here.
  let competitive = QueueFragment.useOpt(
    location->Option.flatMap(l => l.playQueue)->Option.map(q => q.fragmentRefs),
  )
  let practice = QueueFragment.useOpt(
    location->Option.flatMap(l => l.practiceQueue)->Option.map(q => q.fragmentRefs),
  )
  // Both of an owner's queues play at one venue, so they share their days and
  // the viewer's availability on them.
  let anyQueue = competitive->Option.orElse(practice)
  let dates = anyQueue->Option.map(q => q.dates)->Option.getOr([])
  let dateOf = (day: day): option<string> => dates->Array.get(day == Today ? 0 : 1)
  let dayOf = (date: string): option<day> =>
    dateOf(Today) == Some(date) ? Some(Today) : dateOf(Tomorrow) == Some(date) ? Some(Tomorrow) : None

  let (dupr, setDupr) = React.useState(() => false)
  // When: no time in particular unless they pick one.
  let (anytime, setAnytime) = React.useState(() => true)
  // The times, for when they do: the player's availability on the queue's
  // two days. It starts as what they already have; a day that is not ticked
  // is sent as empty.
  let stored = (day: day): array<TimeWindow.playIntent> =>
    anyQueue
    ->Option.map(q => q.viewerAvailability)
    ->Option.getOr([])
    ->Array.filter(d => Some(d.localDate) == dateOf(day))
    ->Array.flatMap(d => d.intervals)
    ->Array.map((i): TimeWindow.playIntent => {
      id: TimeWindowPicker.wid(),
      start: i.startHour->Float.fromInt,
      end: i.endHour->Float.fromInt,
    })
  let (days, setDays) = React.useState((): array<day> =>
    [Today, Tomorrow]->Array.filter(day => stored(day)->Array.length > 0)
  )
  let (todayWindow, setTodayWindow) = React.useState(() => stored(Today))
  let (tomorrowWindow, setTomorrowWindow) = React.useState(() => stored(Tomorrow))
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

  let windowsOf = (day: day): array<TimeWindow.playIntent> =>
    day == Today ? todayWindow : tomorrowWindow
  let setWindows = (day: day, next: array<TimeWindow.playIntent>) =>
    day == Today ? setTodayWindow(_ => next) : setTomorrowWindow(_ => next)
  let ticked = (day: day) => days->Array.includes(day)
  // Picking any time is choosing times over "Anytime".
  let tick = (day: day) => {
    setAnytime(_ => false)
    setDays(current => current->Array.includes(day) ? current : Array.concat(current, [day]))
  }
  // A stretch of today that starts no earlier than the next hour.
  let fromNow = (): TimeWindow.playIntent => {
    let start = Math.min(23., Math.max(7., Math.ceil(hourNow())))
    {id: TimeWindowPicker.wid(), start, end: Math.min(24., start +. 3.)}
  }
  let toggleDay = (day: day) => {
    setError(_ => None)
    if ticked(day) {
      setDays(current => current->Array.filter(d => d != day))
    } else {
      // A day is ticked with a stretch to adjust: today's from now on.
      let live = windowsOf(day)->Array.filter(w => day == Tomorrow || liveToday(w))
      if live->Array.length == 0 {
        setWindows(day, [day == Today ? fromNow() : TimeWindowPicker.defaultIntent()])
      }
      tick(day)
    }
  }
  // Whether the member has taken up a time someone in the queue has.
  let taken = (slot: slot): bool =>
    switch dayOf(slot.date) {
    | Some(day) => !anytime && ticked(day) && windowsOf(day)->Array.some(w => sameHours(w, slot))
    | None => false
    }
  let toggleSlot = (slot: slot) =>
    switch dayOf(slot.date) {
    | None => ()
    | Some(day) =>
      setError(_ => None)
      if taken(slot) {
        let rest = windowsOf(day)->Array.filter(w => !sameHours(w, slot))
        setWindows(day, rest)
        if rest->Array.length == 0 {
          setDays(current => current->Array.filter(d => d != day))
        }
      } else {
        let mine: TimeWindow.playIntent = {
          id: TimeWindowPicker.wid(),
          start: slot.startHour->Float.fromInt,
          end: slot.endHour->Float.fromInt,
        }
        // Theirs replaces what was only a day never ticked; it joins the rest.
        setWindows(day, ticked(day) ? Array.concat(windowsOf(day), [mine]) : [mine])
        tick(day)
      }
    }
  let chosenDays = [Today, Tomorrow]->Array.filter(d => ticked(d) && windowsOf(d)->Array.length > 0)
  let todayPassed = ticked(Today) && !(windowsOf(Today)->Array.some(liveToday))
  let timeReady =
    anytime || chosenDays->Array.some(day => day == Tomorrow || windowsOf(day)->Array.some(liveToday))
  // The form as the days of availability a join sends: both of the queue's
  // days, one that is not ticked as empty, so that what is stored is what is
  // shown.
  let daysInput = (): array<RelaySchemaAssets_graphql.input_AvailabilityDayInput> =>
    [Today, Tomorrow]->Array.filterMap(day =>
      dateOf(day)->Option.map((localDate): RelaySchemaAssets_graphql.input_AvailabilityDayInput => {
        localDate,
        intervals: ticked(day)
          ? windowsOf(day)->Array.map((w): RelaySchemaAssets_graphql.input_IntervalInput => {
              startHour: w.start->Float.toInt,
              endHour: w.end->Float.toInt,
            })
          : [],
      })
    )
  // The times those waiting in a queue have, soonest first; the same hours
  // said by several are one. Not the viewer's own.
  let slotsOf = (queue: QueueFragment.Types.fragment, ~me: string): array<slot> => {
    let found: array<slot> = []
    queue.tickets
    ->Array.filter(ticket => !(ticket.players->Array.some(p => p.id == me)))
    ->Array.forEach(ticket =>
      ticket.availability->Array.forEach(d =>
        d.intervals->Array.forEach(i => {
          let players = ticket.players->Array.length
          switch found->Array.findIndex(
            s => s.date == d.localDate && s.startHour == i.startHour && s.endHour == i.endHour,
          ) {
          | -1 =>
            found->Array.push({date: d.localDate, startHour: i.startHour, endHour: i.endHour, players})
          | at =>
            let seen = found->Array.getUnsafe(at)
            found[at] = {...seen, players: seen.players + players}
          }
        })
      )
    )
    found->Array.toSorted((a, b) =>
      a.date != b.date
        ? String.compare(a.date, b.date)
        : a.startHour != b.startHour
        ? Int.compare(a.startHour, b.startHour)
        : Int.compare(a.endHour, b.endHour)
    )
  }
  let dayLabel = (date: string): string =>
    switch dayOf(date) {
    | Some(Today) => ts`Today`
    | Some(Tomorrow) => ts`Tomorrow`
    | None => date
    }

  // Anyone signed in may use a venue's queues; the server decides.
  switch (competitive->Option.orElse(practice), viewer->Option.flatMap(v => v.user)) {
  | (Some(_), Some(user)) =>
    // `unverified` only means DUPR hasn't been asked about this player in the
    // last day, which is the usual state: joining asks again, and answers
    // with DUPR_UNVERIFIED or DUPR_RESTRICTED if it comes to that.
    let duprAccess = user.dupr->Option.map(d => d.access)
    let duprReady = switch duprAccess {
    | Some(Restricted) | None => false
    | Some(_) => true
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
            anytime,
            days: ?(anytime ? None : Some(daysInput())),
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

    // While waiting: the viewer's hours on one day, set to what `change`
    // makes of those they have. Their place in the queue is kept.
    let setDay = (
      queue: QueueFragment.Types.fragment,
      mine: QueueFragment.Types.fragment_viewerTicket,
      ~date: string,
      change: array<RelaySchemaAssets_graphql.input_IntervalInput> => array<
        RelaySchemaAssets_graphql.input_IntervalInput,
      >,
    ) => {
      setError(_ => None)
      let own =
        mine.availability
        ->Array.filter(d => d.localDate == date)
        ->Array.flatMap(d => d.intervals)
        ->Array.map((i): RelaySchemaAssets_graphql.input_IntervalInput => {
          startHour: i.startHour,
          endHour: i.endHour,
        })
      commitTimes(
        ~variables={input: {queueId: queue.id, days: [{localDate: date, intervals: change(own)}]}},
        ~onCompleted=({setPlayQueueAvailability: r}, _) =>
          switch (r.errors->Option.flatMap(e => e->Array.get(0)), r.event) {
          | (Some(e), _) => setError(_ => Some(errorCopy(e.message)))
          | (None, Some(event)) if !queue.practice => navigate("/events/" ++ event.id, None)
          | (None, _) => setNow(_ => Date.now())
          },
        ~onError=_ => setError(_ => Some(errorCopy(""))),
      )->RescriptRelay.Disposable.ignore
    }
    // No time in particular after all: the ticket stops going by their hours.
    let playAnytime = (queue: QueueFragment.Types.fragment) => {
      setError(_ => None)
      commitTimes(
        ~variables={input: {queueId: queue.id, anytime: true}},
        ~onCompleted=({setPlayQueueAvailability: r}, _) =>
          switch (r.errors->Option.flatMap(e => e->Array.get(0)), r.event) {
          | (Some(e), _) => setError(_ => Some(errorCopy(e.message)))
          | (None, Some(event)) if !queue.practice => navigate("/events/" ++ event.id, None)
          | (None, _) => setNow(_ => Date.now())
          },
        ~onError=_ => setError(_ => Some(errorCopy(""))),
      )->RescriptRelay.Disposable.ignore
    }
    // Also play at a time someone else has: added to the viewer's own.
    let alsoPlay = (queue, mine, slot: slot) =>
      setDay(queue, mine, ~date=slot.date, own =>
        Array.concat(own, [{startHour: slot.startHour, endHour: slot.endHour}])
      )
    // No longer play at one of their own times.
    let dropTime = (queue, mine, slot: slot) =>
      setDay(queue, mine, ~date=slot.date, own =>
        own->Array.filter(i => !(i.startHour == slot.startHour && i.endHour == slot.endHour))
      )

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

    let presets: array<TimeWindowPicker.preset> = [
      {id: "anytime", label: ts`All day`, start: 7.0, end: 23.0},
      {id: "morning", label: ts`Morning`, start: 7.0, end: 12.0},
      {id: "afternoon", label: ts`Afternoon`, start: 13.0, end: 16.0},
      {id: "evening", label: ts`Evening`, start: 19.0, end: 22.0},
    ]

    let dayRow = (day: day, accent: accent) => {
      let selected = ticked(day)
      let intents = windowsOf(day)
      // The venue's date, read as a day on the viewer's own calendar.
      let date = switch dateOf(day) {
      | Some(localDate) => Date.fromString(localDate ++ "T00:00:00")
      | None => Date.fromTime(Date.now() +. (day == Today ? 0. : 86400000.))
      }
      <div
        key={dayKey(day)}
        className={"overflow-hidden rounded-lg border transition-colors " ++ (
          selected ? accent.border ++ " " ++ accent.tint : "border-gray-700 bg-[#0d1116]"
        )}>
        <button
          type_="button"
          ariaPressed={selected ? #"true" : #"false"}
          onClick={_ => toggleDay(day)}
          className="flex w-full min-w-0 items-center gap-3 px-3 py-3 text-left text-gray-300 transition-colors hover:text-white focus:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-white">
          <span
            className={"flex h-5 w-5 flex-shrink-0 items-center justify-center rounded border " ++ (
              selected ? accent.border ++ " " ++ accent.bg ++ " text-gray-950" : "border-gray-600 bg-gray-900"
            )}
            ariaHidden=true>
            {selected ? <Lucide.Check size=12 /> : React.null}
          </span>
          <span className="min-w-0 flex-1">
            <span className="block truncate text-sm font-bold">
              {day == Today ? t`Today` : t`Tomorrow`}
            </span>
            <span className="mt-0.5 block font-mono text-[10px] text-gray-500">
              {date
              ->Date.toLocaleDateStringWithLocaleAndOptions("default", {month: #short, day: #numeric})
              ->React.string}
            </span>
          </span>
          <span className="font-mono text-[9px] uppercase text-gray-500">
            {selected ? t`Time set below` : t`Add time`}
          </span>
        </button>
        {selected
          ? <div className="dark border-t border-gray-800 bg-[#0d1116] px-3 pb-3 pt-2.5">
              <div className="mb-2.5 flex flex-wrap gap-1.5">
                {presets
                ->Array.map(p => {
                  let active = TimeWindowPicker.matchPreset(intents) == Some(p.id)
                  <button
                    key=p.id
                    type_="button"
                    onClick={_ =>
                      setWindows(day, [{id: TimeWindowPicker.wid(), start: p.start, end: p.end}])}
                    className={"inline-flex items-baseline gap-1.5 rounded-md border px-2.5 py-1 text-xs font-medium transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-white " ++ (
                      active
                        ? accent.bg ++ " " ++ accent.border ++ " text-gray-950"
                        : "border-gray-700 bg-[#11151b] text-gray-300 hover:border-gray-500 hover:text-white"
                    )}>
                    <span> {p.label->React.string} </span>
                    <span className="font-mono text-[10px] opacity-70">
                      {(TimeWindow.hourLabel(p.start) ++ "–" ++ TimeWindow.hourLabel(p.end))
                        ->React.string}
                    </span>
                  </button>
                })
                ->React.array}
              </div>
              <TimeWindowPicker
                intents
                onChange={next => setWindows(day, next->Array.slice(~start=0, ~end=maxWindows))}
                maxIntents=maxWindows
                emptyLabel={ts`Choose a time`}
              />
              {intents->Array.length > 0
                ? <p className="mt-2 font-mono text-[10px] font-semibold text-gray-300">
                    {intents
                    ->Array.toSorted((a, b) => Float.compare(a.start, b.start))
                    ->Array.map(w => TimeWindow.hourLabel(w.start) ++ "–" ++ TimeWindow.hourLabel(w.end))
                    ->Array.join(" · ")
                    ->React.string}
                  </p>
                : React.null}
              {day == Today && todayPassed
                ? <p className="mt-1.5 text-xs font-medium text-amber-300">
                    {t`That time has already passed. Choose a later one.`}
                  </p>
                : React.null}
            </div>
          : React.null}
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
              <button
                type_="button"
                ariaPressed={anytime ? #"true" : #"false"}
                onClick={_ => {
                  setError(_ => None)
                  setAnytime(_ => true)
                }}
                className={"mt-3 flex w-full items-start gap-3 rounded-lg border px-3 py-3 text-left transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-white " ++ (
                  anytime
                    ? accent.border ++ " " ++ accent.tint ++ " text-white"
                    : "border-gray-700 bg-[#0d1116] text-gray-300 hover:border-gray-500 hover:text-white"
                )}>
                <span
                  className={"mt-0.5 flex h-5 w-5 flex-shrink-0 items-center justify-center rounded border " ++ (
                    anytime ? accent.border ++ " " ++ accent.bg ++ " text-gray-950" : "border-gray-600 bg-gray-900"
                  )}
                  ariaHidden=true>
                  {anytime ? <Lucide.Check size=12 /> : React.null}
                </span>
                <span>
                  <span className="block text-sm font-bold"> {t`Anytime`} </span>
                  <span className="mt-0.5 block text-xs leading-relaxed text-gray-500">
                    {t`Get matched first. If the others have a time, your game is then; if not, the four of you settle one afterwards.`}
                  </span>
                </span>
              </button>
              <div className="my-3 flex items-center gap-3" ariaHidden=true>
                <span className="h-px flex-1 bg-gray-800" />
                <span className="font-mono text-[9px] font-bold uppercase text-gray-600"> {t`or pick a time`} </span>
                <span className="h-px flex-1 bg-gray-800" />
              </div>
              <p className="text-xs leading-relaxed text-gray-500">
                {t`With a time, you're only matched with players who can play then. It's saved as your availability for the day.`}
              </p>
              {switch slotsOf(queue, ~me=user.id) {
              | [] => React.null
              | slots =>
                <div className="mt-3">
                  <p className="text-xs font-semibold text-gray-300"> {t`Play when others can`} </p>
                  <div className="mt-2 flex flex-wrap gap-2">
                    {slots
                    ->Array.map(slot => {
                      let on = taken(slot)
                      <button
                        key={slotKey(slot)}
                        type_="button"
                        ariaPressed={on ? #"true" : #"false"}
                        onClick={_ => toggleSlot(slot)}
                        className={"inline-flex items-center gap-2.5 rounded-lg border px-3 py-2 text-left transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-white " ++ (
                          on
                            ? accent.border ++ " " ++ accent.tint ++ " text-white"
                            : "border-gray-700 bg-[#0d1116] text-gray-300 hover:border-gray-500 hover:text-white"
                        )}>
                        <span
                          className={"flex h-5 w-5 flex-shrink-0 items-center justify-center rounded border " ++ (
                            on ? accent.border ++ " " ++ accent.bg ++ " text-gray-950" : "border-gray-600 bg-gray-900"
                          )}
                          ariaHidden=true>
                          {on ? <Lucide.Check size=12 /> : React.null}
                        </span>
                        <span>
                          <span className="block text-sm font-bold">
                            {(dayLabel(slot.date) ++ " · " ++ slotHours(slot))->React.string}
                          </span>
                          <span className="mt-0.5 block font-mono text-[10px] text-gray-500">
                            {slotPlayersText(slot.players)->React.string}
                          </span>
                        </span>
                      </button>
                    })
                    ->React.array}
                  </div>
                  <div className="my-3 flex items-center gap-3" ariaHidden=true>
                    <span className="h-px flex-1 bg-gray-800" />
                    <span className="font-mono text-[9px] font-bold uppercase text-gray-600"> {t`or`} </span>
                    <span className="h-px flex-1 bg-gray-800" />
                  </div>
                </div>
              }}
              <p className="mt-3 text-xs font-semibold text-gray-300"> {t`Set your own time`} </p>
              <p className="mt-0.5 text-xs text-gray-500">
                {t`For a court you've booked, or whenever you're free.`}
              </p>
              <div className="mt-2 space-y-2">
                {dayRow(Today, accent)}
                {dayRow(Tomorrow, accent)}
              </div>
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
          {if anytime {
            <p className="mt-2 font-mono text-xs font-bold text-gray-200"> {t`Anytime`} </p>
          } else if chosenDays->Array.length > 0 {
            <div className="mt-2 space-y-1 font-mono text-xs font-bold text-gray-200">
              {chosenDays
              ->Array.map(day =>
                <p key={dayKey(day)}>
                  {((day == Today ? ts`Today` : ts`Tomorrow`) ++
                  " · " ++
                  windowsOf(day)
                  ->Array.toSorted((a, b) => Float.compare(a.start, b.start))
                  ->Array.map(w => TimeWindow.hourLabel(w.start) ++ "–" ++ TimeWindow.hourLabel(w.end))
                  ->Array.join(", "))->React.string}
                </p>
              )
              ->React.array}
            </div>
          } else {
            <p className="mt-2 text-xs font-medium text-amber-300"> {t`Choose when you can play`} </p>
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
      let own: array<slot> =
        mine.availability->Array.flatMap(d =>
          d.intervals->Array.map((i): slot => {
            date: d.localDate,
            startHour: i.startHour,
            endHour: i.endHour,
            players: 0,
          })
        )
      // Only whoever queued a ticket says when it plays, and one that has its
      // event is no longer looking for a time.
      let editable =
        mine.players->Array.get(0)->Option.map(p => p.id) == Some(user.id) && mine.event->Option.isNone
      // Times others in the queue have that the viewer does not: theirs to
      // take up.
      let covered = (slot: slot) =>
        mine.availability->Array.some(d =>
          d.localDate == slot.date &&
            d.intervals->Array.some(i => i.startHour <= slot.startHour && i.endHour >= slot.endHour)
        )
      // Someone with no time in particular is already matched with theirs.
      let others =
        editable && !mine.anytime
          ? slotsOf(queue, ~me=user.id)->Array.filter(slot => !covered(slot))
          : []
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
              {mine.anytime ? <span className=chip> {t`Anytime`} </span> : React.null}
              {own
              ->Array.map(slot => {
                let label = dayLabel(slot.date) ++ " · " ++ slotHours(slot)
                // The last one stays: a ticket with no time is not in the
                // queue, and leaving is how to say that.
                editable && own->Array.length > 1
                  ? <span key={slotKey(slot)} className={chip ++ " gap-1 pr-0.5"}>
                      {label->React.string}
                      <button
                        type_="button"
                        disabled=settingTimes
                        ariaLabel={ts`Remove` ++ ": " ++ label}
                        title={ts`Remove`}
                        onClick={_ => dropTime(queue, mine, slot)}
                        className="flex h-4 w-4 items-center justify-center rounded text-gray-500 transition-colors hover:bg-gray-700 hover:text-red-300 focus:outline-none focus-visible:ring-2 focus-visible:ring-white disabled:opacity-60">
                        <Lucide.X size=11 \"aria-hidden"="true" />
                      </button>
                    </span>
                  : <span key={slotKey(slot)} className=chip> {label->React.string} </span>
              })
              ->React.array}
              {mine.dupr
                ? <span className={chip ++ " border-amber-500/50 text-amber-300"}>
                    {"DUPR"->React.string}
                  </span>
                : React.null}
              {editable && !mine.anytime
                ? <button
                    type_="button"
                    disabled=settingTimes
                    onClick={_ => playAnytime(queue)}
                    className={"text-[11px] font-semibold underline-offset-2 hover:underline focus:outline-none focus-visible:ring-2 focus-visible:ring-white disabled:opacity-60 " ++
                    accent.text}>
                    {t`Play anytime instead`}
                  </button>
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
            {others->Array.length > 0
              ? <div className="mt-3 border-t border-gray-800 pt-3">
                  <p className="text-xs font-semibold text-gray-300"> {t`Others can play at`} </p>
                  <p className="mt-0.5 text-[11px] text-gray-500">
                    {t`Add a time to your availability to be matched with them. You keep your place.`}
                  </p>
                  <div className="mt-2 flex flex-wrap gap-2">
                    {others
                    ->Array.map(slot =>
                      <button
                        key={slotKey(slot)}
                        type_="button"
                        disabled=settingTimes
                        onClick={_ => alsoPlay(queue, mine, slot)}
                        className={"inline-flex items-center gap-2 rounded-lg border border-gray-700 bg-[#0d1116] px-2.5 py-1.5 text-left text-gray-300 transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-white disabled:opacity-60 " ++
                        accent.hover}>
                        <Lucide.Plus size=13 \"aria-hidden"="true" />
                        <span>
                          <span className="block text-xs font-bold">
                            {(dayLabel(slot.date) ++ " · " ++ slotHours(slot))->React.string}
                          </span>
                          <span className="block font-mono text-[10px] text-gray-500">
                            {slotPlayersText(slot.players)->React.string}
                          </span>
                        </span>
                      </button>
                    )
                    ->React.array}
                  </div>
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
    let venue =
      competitive->Option.orElse(practice)->Option.flatMap(q => q.location)->Option.flatMap(l => l.name)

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
              {t`An event was created for your game, at a time all four of you can play.`}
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
