%%raw("import { t } from '@lingui/macro'")
open LangProvider.Router

/* A club's play queue: members queue for a game, alone or with up to two
   others, and as soon as four who can play together are waiting an event is
   made for them. The page shows who is waiting and lets the viewer join or
   leave; while they wait it asks the server every few seconds, since a match
   is made by whoever joins next, not by anything the viewer does. */

module Query = %relay(`
  query ClubQueuePageQuery($slug: String!) {
    club(slug: $slug) {
      id
      slug
      name
      viewerMembership { status }
      playQueue {
        id
        location { id name }
        minPlayers
        maxWaitMinutes
        viewerTicket { id }
        tickets {
          id
          dupr
          categories
          queuedAt
          players { id lineUsername picture gender }
        }
      }
    }
    viewer {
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
  }
`)

module JoinMutation = %relay(`
  mutation ClubQueuePageJoinMutation($input: JoinPlayQueueInput!) {
    joinPlayQueue(input: $input) {
      errors { message }
      event { id }
      playQueue {
        id
        viewerTicket { id }
        tickets {
          id
          dupr
          categories
          queuedAt
          players { id lineUsername picture gender }
        }
      }
    }
  }
`)

module LeaveMutation = %relay(`
  mutation ClubQueuePageLeaveMutation($queueId: ID!) {
    leavePlayQueue(queueId: $queueId) {
      errors { message }
      playQueue {
        id
        viewerTicket { id }
        tickets {
          id
          dupr
          categories
          queuedAt
          players { id lineUsername picture gender }
        }
      }
    }
  }
`)

type loaderData = ClubQueuePageQuery_graphql.queryRef
@module("react-router-dom")
external useLoaderData: unit => WaitForMessages.data<loaderData> = "useLoaderData"

/* How often the queue is read again while the viewer waits. */
let pollMs = 15000
/* A ticket's players: the viewer and up to two they add. */
let maxPartners = 2

let card = "rounded-xl border border-gray-200 bg-white p-5 dark:border-[#2a2b30] dark:bg-[#222326]"
let chip = "inline-flex items-center rounded px-2 py-0.5 text-[10px] font-medium whitespace-nowrap bg-gray-100 text-gray-600 dark:bg-[#2a2b30] dark:text-gray-400"
let duprChip = "inline-flex items-center rounded px-2 py-0.5 text-[10px] font-medium whitespace-nowrap bg-amber-50 text-amber-700 border border-amber-200 dark:bg-amber-900/20 dark:text-amber-400 dark:border-amber-800/40"
let secondaryAction = "inline-flex items-center gap-1.5 rounded-lg border border-gray-200 bg-white px-3 py-2 text-xs font-semibold text-gray-700 transition-colors hover:bg-gray-50 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] disabled:opacity-60 dark:border-[#3a3b40] dark:bg-[#1e1f23] dark:text-gray-200 dark:hover:bg-[#2a2b30]"
let notice = "rounded-lg border border-gray-200 bg-gray-50 px-4 py-3 text-xs text-gray-600 dark:border-[#2a2b30] dark:bg-[#1e1f23] dark:text-gray-300"
let link = "font-semibold text-[#4d6f12] hover:underline focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:text-[#bdf25d]"

/* The server answers a refused join with a code; the wording is ours. */
let errorCopy = (code: string): string => {
  let ts = Lingui.UtilString.t
  switch code {
  | "NOT_LOGGED_IN" => ts`Sign in to use the play queue.`
  | "NOT_A_MEMBER" => ts`The play queue is for members of this club.`
  | "QUEUE_UNAVAILABLE" | "INVALID_QUEUE" => ts`This club's play queue isn't available.`
  | "NO_CATEGORIES" => ts`Choose at least one kind of game.`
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

/* How long a ticket has waited, roughly: "12 min", "3 h", "2 d". */
let waited = (~now: float, queuedAt: Util.Datetime.t): string => {
  let ts = Lingui.UtilString.t
  let minutes = ((now -. queuedAt->Util.Datetime.toDate->Date.getTime) /. 60000.)->Float.toInt
  if minutes < 1 {
    ts`Just joined`
  } else if minutes < 60 {
    minutes->Int.toString ++ " " ++ ts`min`
  } else if minutes < 60 * 24 {
    (minutes / 60)->Int.toString ++ " " ++ ts`h`
  } else {
    (minutes / (60 * 24))->Int.toString ++ " " ++ ts`d`
  }
}

type partner = AutocompleteUser.user

module Check = {
  @react.component
  let make = (
    ~checked: bool,
    ~disabled: bool=false,
    ~onChange: bool => unit,
    ~label: React.element,
    ~hint: option<React.element>=?,
  ) =>
    <label
      className={"flex items-start gap-3 rounded-lg border px-3 py-2.5 transition-colors " ++ (
        disabled
          ? "cursor-not-allowed border-gray-200 opacity-60 dark:border-[#2a2b30]"
          : checked
          ? "cursor-pointer border-[#94c93a] bg-[#f6fde9] dark:border-[#547817] dark:bg-[#232b16]"
          : "cursor-pointer border-gray-200 hover:bg-gray-50 dark:border-[#2a2b30] dark:hover:bg-[#2a2b30]"
      )}>
      <input
        type_="checkbox"
        className="mt-0.5 h-4 w-4 rounded border-gray-300 text-[#547817] focus:ring-[#94c93a]"
        checked
        disabled
        onChange={evt => onChange(JsxEvent.Form.target(evt)["checked"])}
      />
      <span className="min-w-0">
        <span className="block text-sm font-medium text-gray-900 dark:text-gray-100"> {label} </span>
        {switch hint {
        | Some(hint) =>
          <span className="mt-0.5 block text-xs text-gray-500 dark:text-gray-400"> {hint} </span>
        | None => React.null
        }}
      </span>
    </label>
}

@react.component
let make = () => {
  open Lingui.Util
  let ts = Lingui.UtilString.t
  let data = useLoaderData()
  let query = Query.usePreloaded(~queryRef=data.data)
  let environment = RescriptRelay.useEnvironmentFromContext()
  let navigate = LangProvider.Router.useNavigate()
  let (commitJoin, joining) = JoinMutation.use()
  let (commitLeave, leaving) = LeaveMutation.use()

  let (mixed, setMixed) = React.useState(() => false)
  let (sameGender, setSameGender) = React.useState(() => true)
  let (dupr, setDupr) = React.useState(() => false)
  let (partners, setPartners) = React.useState((): array<partner> => [])
  let (adding, setAdding) = React.useState(() => false)
  let (error, setError) = React.useState((): option<string> => None)
  // The viewer's ticket went without their leaving: they were matched.
  let (matched, setMatched) = React.useState(() => false)
  let leftByChoice = React.useRef(false)
  let (now, setNow) = React.useState(() => Date.now())

  let club = query.club
  let slug = club->Option.flatMap(c => c.slug)->Option.getOr("")
  let queue = club->Option.flatMap(c => c.playQueue)
  let viewerTicketId = queue->Option.flatMap(q => q.viewerTicket)->Option.map(t => t.id)
  let waiting = viewerTicketId->Option.isSome

  // While the viewer waits, read the queue again every few seconds: a match
  // is made when someone else joins, or when a ticket has waited its time.
  React.useEffect2(() =>
    if waiting && slug != "" {
      let intervalId = setInterval(() => {
        setNow(_ => Date.now())
        Query.fetch(
          ~environment,
          ~variables={slug: slug},
          ~fetchPolicy=RescriptRelay.NetworkOnly,
          ~onResult=_ => (),
        )
      }, pollMs)
      Some(() => clearInterval(intervalId))
    } else {
      None
    }
  , (waiting, slug))

  let wasWaiting = React.useRef(waiting)
  React.useEffect1(() => {
    if wasWaiting.current && !waiting && !leftByChoice.current {
      setMatched(_ => true)
    }
    wasWaiting.current = waiting
    leftByChoice.current = false
    None
  }, [waiting])

  <WaitForMessages>
    {_ =>
      switch (club, queue) {
      | (None, _) =>
        <div className="p-8 text-center text-sm text-gray-500"> {t`Club not found`} </div>
      | (Some(club), None) =>
        <div className="mx-auto max-w-2xl px-4 py-8">
          <div className=notice> {t`This club doesn't have a play queue.`} </div>
          <Link to={"/clubs/" ++ slug} className={"mt-4 " ++ secondaryAction}>
            <Lucide.ArrowLeft size=14 \"aria-hidden"="true" />
            {club.name->Option.getOr("")->React.string}
          </Link>
        </div>
      | (Some(club), Some(queue)) =>
        let viewer = query.viewer->Option.flatMap(v => v.user)
        let viewerId = viewer->Option.map(u => u.id)
        let gender = query.viewer->Option.flatMap(v => v.profile)->Option.flatMap(u => u.gender)
        let isMember = club.viewerMembership->Option.flatMap(m => m.status) == Some(Active)
        // `unverified` only means DUPR hasn't been asked about this player in
        // the last day, which is the usual state: joining asks again, and
        // answers with DUPR_UNVERIFIED or DUPR_RESTRICTED if it comes to that.
        let duprAccess = viewer->Option.flatMap(u => u.dupr)->Option.map(d => d.access)
        let duprReady = switch duprAccess {
        | Some(Restricted) | None => false
        | Some(_) => true
        }
        let sameGenderLabel = switch gender {
        | Some(Female) => t`Women's doubles`
        | _ => t`Men's doubles`
        }
        let categories =
          Array.concat(mixed ? [(Mixed: RelaySchemaAssets_graphql.enum_PlayQueueCategory_input)] : [], sameGender ? [Same] : [])
        let canJoin = categories->Array.length > 0 && !joining

        let join = () => {
          setError(_ => None)
          setMatched(_ => false)
          commitJoin(
            ~variables={
              input: {
                queueId: queue.id,
                categories,
                dupr,
                partnerIds: partners->Array.map(p => p.id),
              },
            },
            ~onCompleted=({joinPlayQueue}, _) =>
              switch (joinPlayQueue.errors->Option.flatMap(e => e->Array.get(0)), joinPlayQueue.event) {
              | (Some(e), _) => setError(_ => Some(errorCopy(e.message)))
              | (None, Some(event)) => navigate("/events/" ++ event.id, None)
              | (None, None) => setPartners(_ => [])
              },
            ~onError=_ => setError(_ => Some(errorCopy(""))),
          )->RescriptRelay.Disposable.ignore
        }

        let leave = () => {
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

        let categoryLabel = (
          category: RelaySchemaAssets_graphql.enum_PlayQueueCategory,
          players: array<ClubQueuePageQuery_graphql.Types.response_club_playQueue_tickets_players>,
        ) =>
          switch category {
          | Mixed => ts`Mixed`
          | Same =>
            switch players->Array.get(0)->Option.flatMap(p => p.gender) {
            | Some(Female) => ts`Women's`
            | _ => ts`Men's`
            }
          | FutureAddedValue(other) => other
          }

        <div className="min-h-full bg-gray-50 dark:bg-[#18191c]">
          <header
            className="border-b border-gray-200 bg-white dark:border-[#2a2b30] dark:bg-[#222326]">
            <div className="mx-auto max-w-3xl px-4 py-5 md:px-6">
              <Link
                to={"/clubs/" ++ slug}
                className="inline-flex items-center gap-1.5 text-xs font-semibold text-gray-500 transition-colors hover:text-gray-900 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:text-gray-400 dark:hover:text-gray-100">
                <Lucide.ArrowLeft size=14 \"aria-hidden"="true" />
                {club.name->Option.getOr("")->React.string}
              </Link>
              <h1 className="mt-3 text-xl font-semibold text-gray-900 dark:text-gray-100">
                {t`Play queue`}
              </h1>
              <p className="mt-1 text-sm text-gray-600 dark:text-gray-400">
                {
                  // A queue that holds its matches says for what; one that
                  // doesn't matches the first four who can play.
                  let count = queue.minPlayers->Int.toString
                  let wait = span(queue.maxWaitMinutes)
                  queue.minPlayers > 4
                    ? t`Queue for a rated doubles game. Your game is picked from players near your level once ${count} who can play together are waiting, or after ${wait} with whoever is there. An event is created for the four of you, dated tomorrow until you agree on a time.`
                    : t`Queue for a rated doubles game. As soon as four players who can play together are waiting, an event is created for you, dated tomorrow until you agree on a time.`
                }
              </p>
              {switch queue.location->Option.flatMap(l => l.name) {
              | Some(name) =>
                <p
                  className="mt-2 inline-flex items-center gap-1.5 text-xs text-gray-500 dark:text-gray-400">
                  <Lucide.MapPin size=13 \"aria-hidden"="true" />
                  {name->React.string}
                </p>
              | None => React.null
              }}
            </div>
          </header>

          <div className="mx-auto max-w-3xl space-y-5 px-4 py-6 md:px-6">
            {matched
              ? <div
                  role="status"
                  className="rounded-lg border border-[#94c93a] bg-[#f6fde9] px-4 py-3 text-sm text-gray-900 dark:border-[#547817] dark:bg-[#232b16] dark:text-gray-100">
                  <p className="font-semibold"> {t`You've been matched!`} </p>
                  <p className="mt-1 text-xs text-gray-600 dark:text-gray-300">
                    {t`An event was created for your game. Agree on a time with the other players there.`}
                  </p>
                  <Link to={"/clubs/" ++ slug ++ "/events"} className={"mt-2 inline-block text-xs " ++ link}>
                    {t`See the club's events`}
                  </Link>
                </div>
              : React.null}

            <section className=card>
              {switch (viewer, isMember, gender, waiting) {
              | (None, _, _, _) =>
                <div className=notice> {t`Sign in to use the play queue.`} </div>
              | (Some(_), false, _, _) =>
                <div className=notice>
                  {t`The play queue is for members of this club.`}
                  {" "->React.string}
                  <Link to={"/clubs/" ++ slug} className=link> {t`Go to the club`} </Link>
                </div>
              | (Some(_), true, None, false) =>
                <div className=notice>
                  {t`Games are Mixed or Men's / Women's, so the queue needs to know your gender.`}
                  {" "->React.string}
                  <Link to="/settings/profile" className=link> {t`Set it in your profile`} </Link>
                </div>
              | (Some(_), true, _, true) =>
                <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
                  <div>
                    <p
                      className="flex items-center gap-2 text-sm font-semibold text-gray-900 dark:text-gray-100">
                      <span className="relative flex h-2.5 w-2.5">
                        <span
                          className="absolute inline-flex h-full w-full animate-ping rounded-full bg-[#94c93a] opacity-75"
                        />
                        <span className="relative inline-flex h-2.5 w-2.5 rounded-full bg-[#7fb82a]" />
                      </span>
                      {t`You're in the queue`}
                    </p>
                    <p className="mt-1 text-xs text-gray-500 dark:text-gray-400">
                      {t`You'll be notified when your game is made. You can leave this page.`}
                    </p>
                    {switch queue.tickets->Array.find(ticket => Some(ticket.id) == viewerTicketId) {
                    | Some(mine) if queue.minPlayers > 4 =>
                      let needed = queue.minPlayers->Int.toString
                      let waitedMinutes =
                        ((now -. mine.queuedAt->Util.Datetime.toDate->Date.getTime) /. 60000.)->Float.toInt
                      let left = span(queue.maxWaitMinutes - waitedMinutes)
                      <p className="mt-1 text-xs text-gray-500 dark:text-gray-400">
                        {waitedMinutes < queue.maxWaitMinutes
                          ? t`Your game is made once ${needed} players who can play together are waiting. In ${left}, it's made as soon as any four can.`
                          : t`You've waited long enough: your game is made as soon as any four players can play together.`}
                      </p>
                    | _ => React.null
                    }}
                  </div>
                  <button
                    type_="button" className=secondaryAction disabled=leaving onClick={_ => leave()}>
                    {t`Leave queue`}
                  </button>
                </div>
              | (Some(_), true, Some(_), false) =>
                <div className="space-y-4">
                  <div>
                    <h2 className="text-sm font-semibold text-gray-900 dark:text-gray-100">
                      {t`What will you play?`}
                    </h2>
                    <p className="mt-0.5 text-xs text-gray-500 dark:text-gray-400">
                      {t`Tick everything you're happy to play. You'll get whichever comes up first.`}
                    </p>
                    <div className="mt-3 grid gap-2 sm:grid-cols-2">
                      <Check
                        checked=sameGender
                        onChange={v => setSameGender(_ => v)}
                        label=sameGenderLabel
                        hint={t`Four players of the same gender`}
                      />
                      <Check
                        checked=mixed
                        onChange={v => setMixed(_ => v)}
                        label={t`Mixed doubles`}
                        hint={t`Two men and two women`}
                      />
                    </div>
                  </div>
                  <Check
                    checked={dupr && duprReady}
                    disabled={!duprReady}
                    onChange={v => setDupr(_ => v)}
                    label={t`Prefer a DUPR match`}
                    hint={duprReady
                      ? t`You'll be matched with other DUPR players when enough are waiting, and results go to DUPR. Otherwise you get a regular rated game.`
                      : duprAccess == Some(Restricted)
                      ? t`DUPR doesn't allow your account to play rated matches.`
                      : <>
                        {t`Needs a linked DUPR account in good standing.`}
                        {" "->React.string}
                        <Link to="/settings/profile" className=link> {t`Link DUPR`} </Link>
                      </>}
                  />
                  <div>
                    <h2 className="text-sm font-semibold text-gray-900 dark:text-gray-100">
                      {t`Queue with friends`}
                    </h2>
                    <p className="mt-0.5 text-xs text-gray-500 dark:text-gray-400">
                      {t`Add up to two club members. You'll be put in the same game; they're told, and can leave.`}
                    </p>
                    <div className="mt-3 flex flex-wrap items-center gap-2">
                      {partners
                      ->Array.map(p =>
                        <span
                          key=p.id
                          className="inline-flex items-center gap-1.5 rounded-full border border-gray-200 bg-white py-1 pl-3 pr-1.5 text-xs font-medium text-gray-800 dark:border-[#3a3b40] dark:bg-[#1e1f23] dark:text-gray-100">
                          {p.lineUsername->Option.getOr(p.fullName->Option.getOr("?"))->React.string}
                          <button
                            type_="button"
                            ariaLabel={ts`Remove`}
                            className="rounded-full p-0.5 text-gray-400 hover:bg-gray-100 hover:text-gray-700 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:hover:bg-[#2a2b30] dark:hover:text-gray-200"
                            onClick={_ => setPartners(ps => ps->Array.filter(x => x.id != p.id))}>
                            <Lucide.X size=12 \"aria-hidden"="true" />
                          </button>
                        </span>
                      )
                      ->React.array}
                      {partners->Array.length < maxPartners && !adding
                        ? <button
                            type_="button" className=secondaryAction onClick={_ => setAdding(_ => true)}>
                            <Lucide.Plus size=13 \"aria-hidden"="true" />
                            {t`Add a player`}
                          </button>
                        : React.null}
                    </div>
                    {adding
                      ? <div className="mt-3 max-w-sm">
                          <React.Suspense
                            fallback={<div className="text-xs text-gray-400"> {t`Loading members...`} </div>}>
                            <AutocompleteUser
                              clubId=club.id
                              first=500
                              excludeIds={Array.concat(
                                viewerId->Option.mapOr([], id => [id]),
                                partners->Array.map(p => p.id),
                              )}
                              placeholder={ts`Search club members...`}
                              onSelected={user => setPartners(ps => Array.concat(ps, [user]))}
                              onClose={() => setAdding(_ => false)}
                            />
                          </React.Suspense>
                        </div>
                      : React.null}
                  </div>
                  <div className="flex items-center gap-3 border-t border-gray-100 pt-4 dark:border-[#2a2b30]">
                    <button
                      type_="button"
                      className=ClubPage.primaryAction
                      disabled={!canJoin}
                      onClick={_ => join()}>
                      {joining ? t`Joining...` : t`Join the queue`}
                    </button>
                    {categories->Array.length == 0
                      ? <span className="text-xs text-gray-500 dark:text-gray-400">
                          {t`Choose at least one kind of game.`}
                        </span>
                      : React.null}
                  </div>
                </div>
              }}
              {switch error {
              | Some(message) =>
                <p role="alert" className="mt-3 text-xs text-red-600 dark:text-red-400">
                  {message->React.string}
                </p>
              | None => React.null
              }}
            </section>

            {isMember
              ? <section className=card>
                  <div className="flex items-baseline justify-between">
                    <h2 className="text-sm font-semibold text-gray-900 dark:text-gray-100">
                      {t`Waiting now`}
                    </h2>
                    <span className="font-mono text-[10px] text-gray-400">
                      {queue.tickets
                      ->Array.reduce(0, (n, ticket) => n + ticket.players->Array.length)
                      ->Int.toString
                      ->React.string}
                    </span>
                  </div>
                  {queue.tickets->Array.length == 0
                    ? <p className="mt-3 text-xs text-gray-500 dark:text-gray-400">
                        {t`Nobody is waiting yet. Be the first to join.`}
                      </p>
                    : <ul className="mt-3 divide-y divide-gray-100 dark:divide-[#2a2b30]">
                        {queue.tickets
                        ->Array.map(ticket =>
                          <li
                            key=ticket.id
                            className={"flex flex-col gap-2 py-3 sm:flex-row sm:items-center sm:justify-between " ++ (
                              Some(ticket.id) == viewerTicketId ? "-mx-2 rounded-lg bg-[#f6fde9] px-2 dark:bg-[#232b16]" : ""
                            )}>
                            <div className="flex min-w-0 flex-wrap items-center gap-x-4 gap-y-2">
                              {ticket.players
                              ->Array.map(player => {
                                let name = player.lineUsername->Option.getOr("?")
                                <Link
                                  key=player.id
                                  to={"/league/pickleball/" ++ slug ++ "/p/" ++ player.id}
                                  className="flex min-w-0 items-center gap-2 text-xs font-medium text-gray-900 hover:underline dark:text-gray-100">
                                  <AvatarWithProgressBar
                                    pictureUrl=?player.picture name skillLevel=0.0 size=#small
                                  />
                                  <span className="truncate"> {name->React.string} </span>
                                </Link>
                              })
                              ->React.array}
                            </div>
                            <div className="flex flex-shrink-0 flex-wrap items-center gap-1.5">
                              {ticket.categories
                              ->Array.map(category => {
                                let label = categoryLabel(category, ticket.players)
                                <span key=label className=chip> {label->React.string} </span>
                              })
                              ->React.array}
                              {ticket.dupr ? <span className=duprChip> {"DUPR"->React.string} </span> : React.null}
                              <span className="font-mono text-[10px] text-gray-400">
                                {waited(~now, ticket.queuedAt)->React.string}
                              </span>
                            </div>
                          </li>
                        )
                        ->React.array}
                      </ul>}
                </section>
              : React.null}
          </div>
        </div>
      }}
  </WaitForMessages>
}
