%%raw("import { t } from '@lingui/macro'")
open LangProvider.Router

/* A club's play queues, on the club's page. Joining is three steps down the
   card: choose Competitive or Practice, say when you can play and with whom,
   join.

   Competitive is one pool its members join for a rated doubles game, alone or
   with up to two others. A member is put in any four near their level; what
   kind of four is the party's make-up to decide, and "Prefer DUPR" leans the
   choice towards other DUPR players. When a game is made its event is one of
   the club's, so there is no page of its own to go to.

   Practice is unrated. Its event is made as soon as two can play at the same
   time (a party counts once it has anyone else), and whoever is on it goes on
   waiting, the card showing the event and who is on it, while the queue adds
   players until there are four.

   When is the one thing a member must say: today and/or tomorrow, each with
   a stretch of hours, or any time. Only members whose times share some of a
   stretch are put together, and that shared time is when the event is.

   While the viewer waits the card asks the server again every few seconds: a
   match is made by whoever joins next, or by the queue's time limit, not by
   anything the viewer does. */

module ClubFragment = %relay(`
  fragment ClubPlayQueue_club on Club {
    id
    slug
    name
    viewerMembership { status }
    playQueue { ...ClubPlayQueue_queue }
    practiceQueue { ...ClubPlayQueue_queue }
  }
`)

module QueueFragment = %relay(`
  fragment ClubPlayQueue_queue on PlayQueue {
    id
    practice
    minPlayers
    maxWaitMinutes
    location { id name }
    viewerChoice
    viewerTicket {
      id
      queuedAt
      categories
      dupr
      windows { startDate endDate }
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
    }
  }
`)

module ViewerFragment = %relay(`
  fragment ClubPlayQueue_viewer on Viewer {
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
  query ClubPlayQueueRefreshQuery($slug: String!) {
    club(slug: $slug) {
      ...ClubPlayQueue_club
    }
  }
`)

module JoinMutation = %relay(`
  mutation ClubPlayQueueJoinMutation($input: JoinPlayQueueInput!) {
    joinPlayQueue(input: $input) {
      errors { message }
      event { id }
      playQueue { ...ClubPlayQueue_queue }
    }
  }
`)

module LeaveMutation = %relay(`
  mutation ClubPlayQueueLeaveMutation($queueId: ID!) {
    leavePlayQueue(queueId: $queueId) {
      errors { message }
      playQueue { ...ClubPlayQueue_queue }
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
  | "NOT_A_MEMBER" => ts`The play queue is for members of this club.`
  | "QUEUE_UNAVAILABLE" | "INVALID_QUEUE" => ts`This club's play queue isn't available.`
  | "GENDER_REQUIRED" => ts`Set your gender in your profile to use the play queue.`
  | "PARTNER_GENDER_REQUIRED" =>
    ts`Someone in your party hasn't set their gender in their profile yet.`
  | "CATEGORY_MISMATCH" => ts`Your party can't play one of the kinds of game you chose.`
  | "PARTY_TOO_LARGE" => ts`A party can be three players at most.`
  | "PARTNER_NOT_A_MEMBER" | "INVALID_PARTNER" | "PARTNER_IS_SELF" | "PARTNER_DUPLICATE" =>
    ts`Everyone in your party must be a member of this club.`
  | "ALREADY_QUEUED" => ts`You're already in this queue.`
  | "PARTNER_ALREADY_QUEUED" => ts`Someone in your party is already in this queue.`
  | "DUPR_LINK_REQUIRED" => ts`Link your DUPR account to queue for DUPR matches.`
  | "DUPR_UNVERIFIED" => ts`DUPR hasn't confirmed your account yet. Try again later.`
  | "DUPR_RESTRICTED" => ts`DUPR doesn't allow your account to play rated matches.`
  | "PARTNER_DUPR_REQUIRED" =>
    ts`Everyone in your party needs a linked DUPR account for DUPR matches.`
  | "NOT_QUEUED" => ts`You're not in this queue.`
  | "WINDOW_PASSED" => ts`That time has already passed. Choose a later one.`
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

/* Who can be added to a party: the queue's own list of who may use it, which
   every member can read (the club's roster is for its full members only) and
   which says each one's gender, so the card knows what the party can play.
   Asked for when the picker is opened, not with the page. */
module MembersQuery = %relay(`
  query ClubPlayQueueMembersQuery($slug: String!) {
    club(slug: $slug) {
      playQueue {
        id
        members {
          id
          lineUsername
          fullName
          picture
          gender
        }
      }
    }
  }
`)

module MemberPicker = {
  @react.component
  let make = (
    ~slug: string,
    ~excludeIds: array<string>,
    ~onSelected: partner => unit,
    ~onClose: unit => unit,
  ) => {
    open Lingui.Util
    let ts = Lingui.UtilString.t
    let (search, setSearch) = React.useState(() => "")
    let data = MembersQuery.use(~variables={slug: slug})
    let members =
      data.club
      ->Option.flatMap(c => c.playQueue)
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
    let wanted = search->String.trim->String.toLowerCase
    let shown =
      members->Array.filter(m =>
        !(excludeIds->Array.includes(m.id)) &&
        (wanted == "" || m.name->String.toLowerCase->String.includes(wanted))
      )
    <div>
      <div
        className="flex items-center gap-2 rounded-lg border border-gray-700 bg-[#0d1116] px-3 py-2 focus-within:border-lime-300">
        <Lucide.Search size=14 className="flex-shrink-0 text-gray-500" \"aria-hidden"="true" />
        <input
          autoFocus=true
          type_="text"
          value=search
          ariaLabel={ts`Search club members...`}
          placeholder={ts`Search club members...`}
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
        {shown->Array.length == 0
          ? <li className="px-3 py-3 text-center text-xs text-gray-500"> {t`No members found`} </li>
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
            ->React.array}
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
let competitiveBlurb = (clubName: string): string => {
  let ts = Lingui.UtilString.t
  ts`Rated doubles with ${clubName} members near your level. An event is created for the four of you at a time you can all play.`
}
let practiceBlurb = (clubName: string): string => {
  let ts = Lingui.UtilString.t
  ts`Unrated play and drilling with ${clubName} members. An event is created as soon as two of you can play at the same time, and members who join after are added until it has four.`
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

type day = RelaySchemaAssets_graphql.enum_PlayQueueDay_input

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
  ~club: RescriptRelay.fragmentRefs<[> #ClubPlayQueue_club]>,
  ~viewer: option<RescriptRelay.fragmentRefs<[> #ClubPlayQueue_viewer]>>,
) => {
  open Lingui.Util
  let ts = Lingui.UtilString.t
  let club = ClubFragment.use(club)
  let viewer = ViewerFragment.useOpt(viewer)
  let environment = RescriptRelay.useEnvironmentFromContext()
  let navigate = LangProvider.Router.useNavigate()
  let (commitJoin, joining) = JoinMutation.use()
  let (commitLeave, leaving) = LeaveMutation.use()

  let (dupr, setDupr) = React.useState(() => false)
  // When: nothing is chosen for the member. Today and tomorrow each keep the
  // stretch last set for them, whether or not the day is ticked.
  let (days, setDays) = React.useState((): array<day> => [])
  let (anytime, setAnytime) = React.useState(() => false)
  let (todayWindow, setTodayWindow) = React.useState(() => [TimeWindowPicker.defaultIntent()])
  let (tomorrowWindow, setTomorrowWindow) = React.useState(() => [
    TimeWindowPicker.defaultIntent(),
  ])
  let (partners, setPartners) = React.useState((): array<partner> => [])
  let (adding, setAdding) = React.useState(() => false)
  let (error, setError) = React.useState((): option<string> => None)
  // The viewer's ticket went without their leaving: they were matched, or
  // their practice game has its four.
  let (matched, setMatched) = React.useState(() => false)
  let (filled, setFilled) = React.useState(() => false)
  let leftByChoice = React.useRef(false)
  let (now, setNow) = React.useState(() => Date.now())

  let slug = club.slug->Option.getOr("")
  let clubName = club.name->Option.getOr("")
  let competitive = QueueFragment.useOpt(club.playQueue->Option.map(q => q.fragmentRefs))
  let practice = QueueFragment.useOpt(club.practiceQueue->Option.map(q => q.fragmentRefs))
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
    if waiting && slug != "" {
      let clock = setInterval(() => setNow(_ => Date.now()), 1000)
      let poll = setInterval(() =>
        RefreshQuery.fetch(
          ~environment,
          ~variables={slug: slug},
          ~fetchPolicy=RescriptRelay.NetworkOnly,
          ~onResult=_ => (),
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
  , (waiting, slug))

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

  let isMember = club.viewerMembership->Option.flatMap(m => m.status) == Some(Active)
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

  let windowOf = (day: day): option<TimeWindow.playIntent> =>
    (day == Today ? todayWindow : tomorrowWindow)->Array.get(0)
  let setWindow = (day: day, next: array<TimeWindow.playIntent>) =>
    day == Today ? setTodayWindow(_ => next) : setTomorrowWindow(_ => next)
  let toggleDay = (day: day) => {
    setAnytime(_ => false)
    setError(_ => None)
    let adding = !(days->Array.includes(day))
    // Today's stretch starts no earlier than the next hour.
    if adding && day == Today && !(windowOf(Today)->Option.map(liveToday)->Option.getOr(false)) {
      let start = Math.min(23., Math.max(6., Math.ceil(hourNow())))
      setTodayWindow(_ => [
        {TimeWindow.id: TimeWindowPicker.wid(), start, end: Math.min(24., start +. 3.)},
      ])
    }
    setDays(current => adding ? Array.concat(current, [day]) : current->Array.filter(d => d != day))
  }
  let chosenDays = ([Today, Tomorrow]: array<day>)->Array.filter(d => days->Array.includes(d))
  let todayPassed =
    !anytime &&
    days->Array.includes(Today) &&
    !(windowOf(Today)->Option.map(liveToday)->Option.getOr(false))
  let timeReady = anytime || (chosenDays->Array.length > 0 && !todayPassed)

  switch (competitive->Option.orElse(practice), viewer->Option.flatMap(v => v.user), isMember) {
  | (Some(_), Some(user), true) =>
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
            windows: anytime
              ? []
              : chosenDays->Array.filterMap(day =>
                  windowOf(day)->Option.map(
                    (w): RelaySchemaAssets_graphql.input_PlayQueueWindowInput => {
                      day,
                      startHour: w.start->Float.toInt,
                      endHour: w.end->Float.toInt,
                    },
                  )
                ),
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

    let chips = (labels: array<string>) =>
      <div className="flex flex-wrap items-center gap-1.5">
        {labels
        ->Array.map(label => <span key=label className=chip> {label->React.string} </span>)
        ->React.array}
      </div>

    let presets: array<TimeWindowPicker.preset> = [
      {id: "anytime", label: ts`All day`, start: 9.0, end: 22.0},
      {id: "morning", label: ts`Morning`, start: 9.0, end: 12.0},
      {id: "afternoon", label: ts`Afternoon`, start: 13.0, end: 16.0},
      {id: "evening", label: ts`Evening`, start: 19.0, end: 22.0},
    ]

    let dayRow = (day: day, accent: accent) => {
      let selected = days->Array.includes(day)
      let intents = day == Today ? todayWindow : tomorrowWindow
      let date = Date.fromTime(Date.now() +. (day == Today ? 0. : 86400000.))
      <div
        key={day == Today ? "today" : "tomorrow"}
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
                      setWindow(day, [{id: TimeWindowPicker.wid(), start: p.start, end: p.end}])}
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
                onChange={next => setWindow(day, next->Array.slice(~start=0, ~end=1))}
                maxIntents=1
                allowDelete=false
                emptyLabel={ts`Choose a time`}
              />
              {switch intents->Array.get(0) {
              | Some(w) =>
                <p className="mt-2 font-mono text-[10px] font-semibold text-gray-300">
                  {(TimeWindow.hourLabel(w.start) ++
                  "–" ++
                  TimeWindow.hourLabel(w.end) ++
                  " · " ++
                  (w.end -. w.start)->Float.toInt->Int.toString ++
                  " " ++
                  ts`h`)->React.string}
                </p>
              | None => React.null
              }}
              {day == Today && todayPassed
                ? <p className="mt-1.5 text-xs font-medium text-amber-300">
                    {t`That time has already passed. Choose a later one.`}
                  </p>
                : React.null}
            </div>
          : React.null}
      </div>
    }

    let partyBlock = (accent: accent) =>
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
            {t`Add up to two club members. You'll be put in the same game; they're told, and can leave.`}
          </span>
        </div>
        {adding && partners->Array.length < maxPartners
          ? <div className="mt-3 max-w-sm">
              <React.Suspense
                fallback={<div className="text-xs text-gray-400"> {t`Loading members...`} </div>}>
                <MemberPicker
                  slug
                  excludeIds={Array.concat([user.id], partners->Array.map(p => p.id))}
                  onSelected={member => {
                    setPartners(ps => Array.concat(ps, [member]))
                    setAdding(_ => false)
                  }}
                  onClose={() => setAdding(_ => false)}
                />
              </React.Suspense>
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
                <h2 id="club-play-queue-title" className="mt-1 text-xl font-extrabold">
                  {queue.practice ? t`Find players to practice with` : t`Find your next ranked match`}
                </h2>
                <p className="mt-1.5 max-w-2xl text-sm leading-relaxed text-gray-400">
                  {(queue.practice ? practiceBlurb(clubName) : competitiveBlurb(clubName))->React.string}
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
              <p className="mt-1 text-xs leading-relaxed text-gray-500">
                {t`You're only matched with members who can play at the same time, and that's when your event is.`}
              </p>
              <div className="mt-3 flex items-center justify-between gap-3">
                <p className="text-xs font-semibold text-gray-300"> {t`Specific days`} </p>
                <p className="font-mono text-[9px] uppercase text-gray-500"> {t`Select one or both`} </p>
              </div>
              <div className="mt-2 space-y-2">
                {dayRow(Today, accent)}
                {dayRow(Tomorrow, accent)}
              </div>
              <div className="my-3 flex items-center gap-3" ariaHidden=true>
                <span className="h-px flex-1 bg-gray-800" />
                <span className="font-mono text-[9px] font-bold uppercase text-gray-600"> {t`or`} </span>
                <span className="h-px flex-1 bg-gray-800" />
              </div>
              <button
                type_="button"
                ariaPressed={anytime ? #"true" : #"false"}
                onClick={_ => {
                  setError(_ => None)
                  if !anytime {
                    setDays(_ => [])
                  }
                  setAnytime(on => !on)
                }}
                className={"flex w-full items-center justify-between gap-4 rounded-lg border px-3 py-3 text-left transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-white " ++ (
                  anytime
                    ? accent.border ++ " " ++ accent.tint ++ " text-white"
                    : "border-gray-700 bg-[#0d1116] text-gray-400 hover:border-gray-500 hover:text-white"
                )}>
                <span>
                  <span className="block text-sm font-bold"> {t`Anytime`} </span>
                  <span className="mt-0.5 block text-xs text-gray-500">
                    {t`Match me with the next suitable group; we'll agree on a time after.`}
                  </span>
                </span>
                <span
                  className={"flex h-5 w-5 flex-shrink-0 items-center justify-center rounded-full border " ++ (
                    anytime ? accent.border ++ " " ++ accent.bg ++ " text-gray-950" : "border-gray-600 bg-gray-900"
                  )}
                  ariaHidden=true>
                  {anytime ? <Lucide.Check size=12 /> : React.null}
                </span>
              </button>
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
                  ? t`Club rating · prefers DUPR`
                  : t`Club rating`}
              </span>
            </div>

            {partyBlock(accent)}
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
              ->Array.filterMap(day =>
                windowOf(day)->Option.map(w =>
                  <p key={day == Today ? "today" : "tomorrow"}>
                    {((day == Today ? ts`Today` : ts`Tomorrow`) ++
                    " · " ++
                    TimeWindow.hourLabel(w.start) ++
                    "–" ++
                    TimeWindow.hourLabel(w.end))->React.string}
                  </p>
                )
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
      let whens =
        mine.windows->Array.length == 0
          ? [ts`Anytime`]
          : mine.windows->Array.map(w =>
              whenText(~now, w.startDate->Util.Datetime.toDate, w.endDate->Util.Datetime.toDate)
            )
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
            <h2 id="club-play-queue-title" className="mt-1 text-xl font-bold">
              {queue.practice ? t`Practice session` : t`Competitive match`}
            </h2>
            <div className="mt-2 flex flex-wrap items-center gap-1.5">
              {chips(whens)}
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
                  | _ => t`Its event is dated tomorrow until you agree on a time.`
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
    let location =
      competitive->Option.orElse(practice)->Option.flatMap(q => q.location)->Option.flatMap(l => l.name)

    <section
      ariaLabelledby="club-play-queue-title"
      className="overflow-hidden rounded-xl border border-gray-800 bg-[#11151b] text-white shadow-lg shadow-gray-950/10">
      <div
        className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2 border-b border-gray-800 px-4 py-2.5 md:px-5">
        <div className="flex items-center gap-3">
          <div className="flex items-center gap-2">
            <span className="h-2 w-2 rounded-full bg-green-400" ariaHidden=true />
            <span className="font-mono text-[10px] font-bold uppercase tracking-[0.14em] text-gray-400">
              {t`Club matchmaking`}
            </span>
          </div>
          // While the viewer waits somewhere, the way from one queue to the
          // other; before that, choosing one is step one below.
          {waiting && competitive->Option.isSome && practice->Option.isSome
            ? <div
                role="tablist"
                ariaLabel={ts`Club matchmaking`}
                className="flex items-center gap-0.5 rounded-md border border-gray-700 bg-[#0d1116] p-0.5">
                {tab(~practice=false, ~label=ts`Competitive`, ~busy=waitingCompetitive)}
                {tab(~practice=true, ~label=ts`Practice`, ~busy=waitingPractice)}
              </div>
            : React.null}
        </div>
        {switch location {
        | Some(name) =>
          <span className="truncate font-mono text-[10px] text-gray-500"> {name->React.string} </span>
        | None => React.null
        }}
      </div>

      {matched && !waitingCompetitive
        ? <div role="status" className="border-b border-gray-800 bg-lime-300/10 px-4 py-3 md:px-5">
            <p className="text-sm font-bold text-lime-300"> {t`You've been matched!`} </p>
            <p className="mt-1 text-xs text-gray-300">
              {t`An event was created for your game. If it has no time yet, agree on one with the other players there.`}
              {" "->React.string}
              <Link to={"/clubs/" ++ slug ++ "/events"} className=link>
                {t`See the club's events`}
              </Link>
            </p>
          </div>
        : React.null}
      {filled && !waitingPractice
        ? <div role="status" className="border-b border-gray-800 bg-cyan-300/10 px-4 py-3 md:px-5">
            <p className="text-sm font-bold text-cyan-300"> {t`Your practice game is set.`} </p>
            <p className="mt-1 text-xs text-gray-300">
              {t`It's no longer looking for players.`}
              {" "->React.string}
              <Link to={"/clubs/" ++ slug ++ "/events"} className=link>
                {t`See the club's events`}
              </Link>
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
                  blurb={ts`Rated matches balanced around your club rating.`}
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
            <h2 id="club-play-queue-title" className="sr-only"> {t`Club matchmaking`} </h2>
          // A rated game needs to know whose four it can be.
          | (Some({practice: false}), None) =>
            <div className="mx-auto mt-4 max-w-4xl rounded-lg border border-gray-700 bg-[#11151b] px-4 py-4">
              <h2 id="club-play-queue-title" className="text-lg font-extrabold">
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
