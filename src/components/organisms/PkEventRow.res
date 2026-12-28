%%raw("import { t, plural } from '@lingui/macro'")

open Lingui.Util

module MediaQuery = {
  type t = {matches: bool}
  @val external matchMedia: string => t = "window.matchMedia"
}

module ItemFragment = %relay(`
  fragment PkEventRow_event on Event {
    __id
    id
    title
    location { id name }
    club { name }
    maxRsvps
    rsvps(first: 100) @connection(key: "PkEventRow_event_rsvps")
    { edges { node { id user { id } listType joinTime rating { mu } } } }
    startDate
    endDate
    timezone
    shadow
    listed
    deleted
    tags
    price
    cancelDeadline
    viewerRsvpStatus
    # The measured level: the top court's average DUPR, what the level
    # filter goes by.
    topCourtDupr
  }
`)

module UserFragment = %relay(`
  fragment PkEventRow_user on User
  {
    id
    lineUsername
    email
  }
`)

module JoinEventMutation = %relay(`
  mutation PkEventRowJoinEventMutation($connections: [ID!]!, $id: ID!) {
    joinEvent(eventId: $id) {
      edge @appendEdge(connections: $connections) {
        node {
          id
          user {
            id
            lineUsername
          }
          listType
          # The leave grace runs from it (CancelDeadline).
          joinTime
        }
      }
      event { id viewerRsvpStatus }
    }
  }
`)

module LeaveEventMutation = %relay(`
  mutation PkEventRowLeaveEventMutation($connections: [ID!]!, $id: ID!) {
    leaveEvent(eventId: $id) {
      eventIds @deleteEdge(connections: $connections)
      event { id viewerRsvpStatus }
      errors { message }
    }
  }
`)

let ts = Lingui.UtilString.t

type viewerRsvpStatus = Confirmed | Waitlist | Pending | Invited

// Marks a shadow event's count: the players booked on the venue's own
// system, shown for information rather than as spots to take on pkuru.
module ExternalIcon = {
  @react.component
  let make = () =>
    <Lucide.ExternalLink
      size=12 className="flex-shrink-0 text-gray-400" \"aria-label"={ts`External event`}
    />
}

module ProgressBar = {
  @react.component
  let make = (
    ~filled: int,
    ~total: option<int>,
    ~status: string,
    ~overflow: option<int>=?,
    ~shadow: bool=false,
  ) => {
    let icon = shadow ? <ExternalIcon /> : React.null
    switch total {
    | None =>
      <span
        className="inline-flex items-center gap-1 font-mono text-xs text-gray-500 dark:text-gray-400 whitespace-nowrap">
        icon
        {(Int.toString(filled) ++
        " " ++
        Lingui.UtilString.plural(filled, {one: ts`player`, other: ts`players`}))->React.string}
      </span>
    | Some(total) =>
      let pct = Js.Math.min_int(
        100,
        Js.Math.round(Float.fromInt(filled) /. Float.fromInt(total) *. 100.)->Float.toInt,
      )
      let colorClass = if shadow {
        "bg-gray-400 dark:bg-gray-500"
      } else {
        switch status {
        | "red" => "bg-[#ef4444]"
        | "orange" => "bg-[#ffb042]"
        | _ => "bg-[#4ade80]"
        }
      }
      <div className="flex items-center gap-3 w-32">
        <div className="h-0.5 w-full bg-gray-200 dark:bg-gray-700 rounded-full overflow-hidden">
          <div
            className={"h-full " ++ colorClass}
            style={ReactDOM.Style.make(~width=Int.toString(pct) ++ "%", ())}
          />
        </div>
        <span
          className="inline-flex items-center gap-1 font-mono text-xs text-gray-500 dark:text-gray-400 whitespace-nowrap">
          icon
          {(Int.toString(filled) ++ "/" ++ Int.toString(total))->React.string}
        </span>
      </div>
    }
  }
}

module CapacityCount = {
  @react.component
  let make = (
    ~filled: int,
    ~total: option<int>,
    ~status: string,
    ~overflow: option<int>=?,
    ~shadow: bool=false,
  ) => {
    let textColor = if shadow {
      "text-gray-500 dark:text-gray-400"
    } else {
      switch status {
      | "red" => "text-red-500"
      | "orange" => "text-[#e09030]"
      | _ => "text-emerald-500 dark:text-emerald-400"
      }
    }
    let label = switch total {
    | None =>
      Int.toString(filled) ++
      " " ++
      Lingui.UtilString.plural(filled, {one: ts`player`, other: ts`players`})
    | Some(total) => Int.toString(filled) ++ "/" ++ Int.toString(total)
    }
    <span
      className={"inline-flex items-center gap-1 font-mono text-sm font-medium whitespace-nowrap " ++
      textColor}>
      {shadow ? <ExternalIcon /> : React.null}
      {label->React.string}
    </span>
  }
}

module StatusBadge = {
  @react.component
  let make = (~status: viewerRsvpStatus, ~position: option<int>=?) => {
    switch status {
    | Confirmed =>
      <div
        className="flex items-center gap-1 px-2 py-0.5 rounded border border-[#bdf25d] bg-[#bdf25d]/10 text-xs font-medium text-gray-900 dark:text-gray-100 whitespace-nowrap">
        <svg
          width="10"
          height="10"
          viewBox="0 0 14 14"
          fill="none"
          className="text-[#65a30d] dark:text-[#bdf25d]">
          <path
            d="M3 7.5L5.5 10L11 4"
            stroke="currentColor"
            strokeWidth="2"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        </svg>
        <span> {(ts`Joined`)->React.string} </span>
      </div>
    | Waitlist =>
      <div
        className="flex items-center gap-1 px-2 py-0.5 rounded border border-[#ffb042] bg-[#ffb042]/10 text-xs font-medium text-gray-900 dark:text-[#ffb042] whitespace-nowrap">
        <svg width="10" height="10" viewBox="0 0 14 14" fill="none" className="text-[#ffb042]">
          <circle cx="7" cy="7" r="5" stroke="currentColor" strokeWidth="1.5" />
          <path
            d="M7 4.5V7.5L9 9"
            stroke="currentColor"
            strokeWidth="1.5"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        </svg>
        <span> {(ts`Waitlisted`)->React.string} </span>
      </div>
    | Pending =>
      <div
        className="flex items-center gap-1 px-2 py-0.5 rounded border border-[#ffb042] bg-[#ffb042]/10 text-xs font-medium text-gray-900 dark:text-[#ffb042] whitespace-nowrap">
        {(ts`Pending`)->React.string}
      </div>
    | Invited =>
      <div
        className="flex items-center gap-1 px-2 py-0.5 rounded border border-violet-400 bg-violet-400/10 text-xs font-medium text-violet-900 dark:text-violet-200 whitespace-nowrap">
        {(ts`Invited`)->React.string}
      </div>
    }
  }
}

module DuprBadge = {
  @react.component
  let make = (~value: float, ~size: [#sm | #md]=#sm) => {
    let textClass = switch size {
    | #sm => "text-[11px]"
    | #md => "text-xs font-medium"
    }
    let iconSize = switch size {
    | #sm => 13
    | #md => 14
    }
    let valueStr = value->Js.Float.toFixedWithPrecision(~digits=1)
    // The number alone, as in the design; what it measures is its tooltip.
    let label = ts`Top court DUPR` ++ " " ++ valueStr
    if value >= 4.5 {
      <span
        title=label
        className={"font-mono " ++
        textClass ++ " text-orange-500 dark:text-orange-400 whitespace-nowrap inline-flex items-center gap-0.5"}>
        <Lucide.ChevronsUp size=iconSize strokeWidth={2.5} />
        {valueStr->React.string}
      </span>
    } else if value >= 4.0 {
      <span
        title=label
        className={"font-mono " ++
        textClass ++ " text-amber-500 dark:text-amber-400 whitespace-nowrap inline-flex items-center gap-0.5"}>
        <Lucide.ChevronUp size=iconSize strokeWidth={2.5} />
        {valueStr->React.string}
      </span>
    } else {
      <span
        title=label
        className={"font-mono " ++
        textClass ++ " text-gray-400 dark:text-gray-500 whitespace-nowrap"}>
        {valueStr->React.string}
      </span>
    }
  }
}

@react.component
let make = (
  ~event,
  ~user,
  ~isLastInGroup: bool=false,
  ~onEventClick: option<string => unit>=?,
  ~onHoverLocation: option<option<string> => unit>=?,
  ~dimmed: bool=false,
  ~waitlistCount: int=0,
  ~query: RescriptRelay.fragmentRefs<[> #UseProfileGate_query]>,
) => {
  let {
    __id,
    id,
    title,
    location,
    club,
    startDate,
    rsvps,
    maxRsvps,
    endDate,
    timezone,
    shadow,
    listed,
    deleted,
    tags,
    price,
    cancelDeadline,
    viewerRsvpStatus,
    topCourtDupr,
  } = ItemFragment.use(event)

  let isUnlisted = switch listed {
  | Some(false) => true
  | _ => false
  }

  let playersCount =
    rsvps
    ->Option.flatMap(rsvps =>
      rsvps.edges->Option.map(edges =>
        edges
        ->Array.filter(
          edge => {
            edge
            ->Option.flatMap(
              edge =>
                edge.node->Option.map(node => node.listType == Some(0) || node.listType == None),
            )
            ->Option.getOr(true)
          },
        )
        ->Array.length
      )
    )
    ->Option.getOr(0)

  let viewer = user->Option.map(user => UserFragment.use(user))

  // The viewer's standing, as the server judges it (Event.viewerRsvpStatus):
  // the calendar feed labels the event by the same rule, so the two agree.
  // Signed out, there is no standing to show.
  let viewerRsvpStatus: option<viewerRsvpStatus> = switch viewer->Option.flatMap(_ =>
    viewerRsvpStatus
  ) {
  | Some(RelaySchemaAssets_graphql.Joined) => Some(Confirmed)
  | Some(RelaySchemaAssets_graphql.Waitlist) => Some(Waitlist)
  | Some(RelaySchemaAssets_graphql.Pending) => Some(Pending)
  | Some(RelaySchemaAssets_graphql.Invited) => Some(Invited)
  | Some(RelaySchemaAssets_graphql.FutureAddedValue(_)) | None => None
  }

  let duration = startDate->Option.flatMap(startDate =>
    endDate->Option.map(endDate =>
      endDate
      ->Util.Datetime.toDate
      ->DateFns.differenceInMinutes(startDate->Util.Datetime.toDate)
    )
  )

  let durationStr = duration->Option.map(duration => {
    let hours = Js.Math.floor_float(duration /. 60.)
    let minutes = mod(duration->Float.toInt, 60)
    if hours > 0. && minutes > 0 {
      Float.toString(hours) ++ "h " ++ Int.toString(minutes) ++ "m"
    } else if hours > 0. {
      Float.toString(hours) ++ "h"
    } else {
      Int.toString(minutes) ++ "m"
    }
  })

  // The start time, as FormattedTime renders it, split into parts: a 12-hour
  // clock's day period ("AM", "오전") is set small on the digits' line, since
  // at full size "10:00 AM" wraps in the narrow time column.
  let intl = ReactIntl.useIntl()
  // The venue line's price: "Free", or the yen amount in the viewer's locale.
  let priceLabel =
    price->Option.map(p =>
      p == 0
        ? ts`Free`
        : intl->ReactIntl.Intl.formatNumberWithOptions(
            p->Int.toFloat,
            ReactIntl.numberFormatOptions(~style=#currency, ~currency="JPY", ()),
          )
    )
  let priceSegment =
    priceLabel
    ->Option.map(p => <>
      <span className="font-mono"> {p->React.string} </span>
      <span> {"·"->React.string} </span>
    </>)
    ->Option.getOr(React.null)
  let startTimeParts =
    startDate->Option.map(startDate =>
      intl->ReactIntl.Intl.formatTimeWithOptionsToParts(
        startDate->Util.Datetime.toDate,
        ReactIntl.dateTimeFormatOptions(~timeZone=?timezone, ()),
      )
    )
  let hasDayPeriod =
    startTimeParts->Option.mapOr(false, parts => parts->Array.some(p => p.type_ == "dayPeriod"))
  let startTime = (~dayPeriodClass) =>
    startTimeParts
    ->Option.map(parts =>
      parts
      ->Array.filter(p => p.type_ != "literal" || p.value->String.trim != "")
      ->Array.mapWithIndex((p, i) =>
        <span
          key={Int.toString(i)}
          className=?{p.type_ == "dayPeriod"
            ? Some((i == 0 ? "mr-0.5 " : "ml-0.5 ") ++ dayPeriodClass)
            : None}>
          {p.value->React.string}
        </span>
      )
      ->React.array
    )
    ->Option.getOr(React.null)

  let navigate = LangProvider.Router.useNavigate()
  let locale = React.useContext(LangProvider.LocaleContext.context)
  let (hovered, setHovered) = React.useState(() => false)
  let (isTouchDevice, setIsTouchDevice) = React.useState(() => false)
  React.useEffect(() => {
    setIsTouchDevice(_ => MediaQuery.matchMedia("(pointer: coarse)").matches)
    None
  }, [])
  let eventPath = "/events/" ++ id
  let loginHref = "/oauth-login?return=" ++ I18n.getLangPath(locale.lang) ++ eventPath

  let (commitJoin, _) = JoinEventMutation.use()
  let (commitLeave, _) = LeaveEventMutation.use()
  let (showLeaveConfirm, setShowLeaveConfirm) = React.useState(() => false)
  let (showDecline, setShowDecline) = React.useState(() => false)
  let profileGate = UseProfileGate.use(~query, ~context=ProfileModal.Join)
  let (showCanceledDetails, setShowCanceledDetails) = React.useState(() => false)

  let getConnectionId = () =>
    RescriptRelay.ConnectionHandler.getConnectionID(__id, "PkEventRow_event_rsvps", ())

  let proceed = () => {
    commitJoin(
      ~variables={
        id: __id->RescriptRelay.dataIdToString,
        connections: [getConnectionId()],
      },
    )->RescriptRelay.Disposable.ignore
  }

  let onJoin = _ => proceed()

  let onLeave = _ => {
    commitLeave(
      ~variables={
        id: __id->RescriptRelay.dataIdToString,
        connections: [getConnectionId()],
      },
    )->RescriptRelay.Disposable.ignore
  }

  let doJoinWithProfileCheck = () => profileGate.require(proceed)

  // The event's measured level, as the server computes it (TopCourt): the
  // top six going players at their combined rating. The same number the
  // event's page shows and the level filter goes by.
  let avgDupr: option<float> = topCourtDupr

  let deadlinePassed =
    startDate
    ->Option.flatMap(sd =>
      cancelDeadline->Option.map(ms =>
        DateFns.differenceInMinutes(
          Js.Date.fromFloat(sd->Util.Datetime.toDate->DateFns.getTime -. Int.toFloat(ms)),
          Js.Date.make(),
        ) <= 0.
      )
    )
    ->Option.getOr(false)

  let isFull = maxRsvps->Option.map(max => playersCount >= max)->Option.getOr(false)
  let isAlmostFull =
    maxRsvps->Option.map(max => max - playersCount <= 2 && !isFull)->Option.getOr(false)
  let isCanceled = deleted->Option.isSome
  // A shadow event (a venue's session, tracked from booking emails) is not
  // joined or left on pkuru, so the row offers no action, as the event page.
  let isShadow = shadow->Option.getOr(false)
  // It still shows the viewer's status: a forwarded booking confirmation is
  // what puts them on its roster.
  let badgeStatus = viewerRsvpStatus

  let status = if isFull {
    "red"
  } else if isAlmostFull {
    "orange"
  } else {
    "green"
  }

  let _overflow = if isFull {
    let over = playersCount - maxRsvps->Option.getOr(playersCount)
    if over > 0 {
      Some(over)
    } else {
      None
    }
  } else {
    None
  }

  // When the viewer joined, from their RSVP on the event: a going player who
  // joined past the deadline may still leave for a while (CancelDeadline).
  let viewerJoinTime = viewer->Option.flatMap(viewer =>
    rsvps
    ->Option.flatMap(r => r.edges)
    ->Option.getOr([])
    ->Array.findMap(edge =>
      edge
      ->Option.flatMap(edge => edge.node)
      ->Option.filter(node => node.user->Option.mapOr(false, u => u.id == viewer.id))
    )
    ->Option.flatMap(node => node.joinTime)
  )
  // The server refuses only a going player past the deadline and their grace;
  // a waitlisted or pending one may always leave.
  let leaveLocked = CancelDeadline.leaveLocked(
    ~deadlinePassed,
    ~holdsSpot=viewerRsvpStatus == Some(Confirmed),
    ~joinTime=viewerJoinTime,
  )

  let handleActionClick = _ => {
    switch viewerRsvpStatus {
    // An invitation is answered, not left: Decline tells the inviter.
    | Some(Invited) => setShowDecline(_ => true)
    | Some(Confirmed) | Some(Waitlist) | Some(Pending) =>
      if !leaveLocked {
        if waitlistCount > 0 {
          setShowLeaveConfirm(_ => true)
        } else {
          onLeave()
        }
      }
    | None =>
      switch viewer {
      | None => navigate(loginHref, None)
      | Some(_) => doJoinWithProfileCheck()
      }
    }
  }

  let isInEvent = switch viewerRsvpStatus {
  | Some(Confirmed) | Some(Waitlist) | Some(Pending) | Some(Invited) => true
  | None => false
  }

  let actionBg = if isInEvent && leaveLocked {
    "bg-gray-200 dark:bg-[#3a3b40]"
  } else if isInEvent {
    "bg-[#e8907e]"
  } else if isFull {
    "bg-gray-200 dark:bg-[#3a3b40]"
  } else {
    "bg-[#bdf25d]"
  }

  let actionTextColor = if isInEvent && leaveLocked {
    "text-gray-400 dark:text-gray-500"
  } else if isInEvent {
    "text-white"
  } else if isFull {
    "text-gray-600 dark:text-gray-300"
  } else {
    "text-black"
  }

  let actionLabel = if viewerRsvpStatus == Some(Invited) {
    ts`Decline`
  } else if isInEvent {
    ts`Leave`
  } else if isFull {
    ts`Waitlist`
  } else {
    ts`Join`
  }

  let actionButton = isCanceled || isShadow
    ? React.null
    : <button
        onClick=handleActionClick
        className={"flex items-center gap-1.5 font-semibold text-sm px-4 py-2 h-full " ++
        actionTextColor ++
        " " ++
        actionBg}>
        {actionLabel->React.string}
      </button>

  let openEvent = () =>
    switch onEventClick {
    | Some(cb) => cb(id)
    | None => navigate(eventPath, None)
    }

  // isolate keeps the row's layers (the swipe content and the hover Join
  // panel are z-20) inside the row, so menus and popovers open over it. The
  // row is also a size container: its right column follows the row's own
  // width, not the screen's, since a list can be narrow on a wide screen (the
  // map page gives it half).
  <div
    className={Util.cx([
      "[container-type:inline-size]",
      isLastInGroup
        ? "relative isolate overflow-hidden"
        : "relative isolate overflow-hidden border-b border-gray-200 dark:border-[#34353a]",
      dimmed ? "opacity-30" : "",
    ])}
    onMouseEnter={_ => {
      if !isTouchDevice {
        setHovered(_ => true)
        onHoverLocation->Option.forEach(cb => cb(location->Option.map(l => l.id)))
      }
    }}
    onMouseLeave={_ => {
      if !isTouchDevice {
        setHovered(_ => false)
        onHoverLocation->Option.forEach(cb => cb(None))
      }
    }}>
    {isCanceled
      ? <div className="bg-white dark:bg-[#222326]">
          <div
            className="px-4 md:px-6 flex items-center gap-3 md:gap-4 cursor-pointer hover:bg-gray-50 dark:hover:bg-[#26272b] transition-colors"
            onClick={_ => setShowCanceledDetails(prev => !prev)}>
            <span
              className="-ml-4 md:-ml-6 flex w-20 md:w-24 flex-shrink-0 self-stretch items-center whitespace-nowrap border-r border-gray-200 bg-gray-50/80 px-3 md:px-6 py-3 font-mono text-xs text-gray-400 dark:border-[#34353a] dark:bg-[#1e1f23] dark:text-gray-500">
              {startTime(~dayPeriodClass="text-[9px]")}
            </span>
            <h4
              className="flex-1 min-w-0 text-sm line-through text-gray-400 dark:text-gray-500 truncate">
              {title->Option.getOr(ts`[missing title]`)->React.string}
            </h4>
            <span
              className="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-red-50 dark:bg-red-900/20 text-red-500 dark:text-red-400 text-[11px] font-medium whitespace-nowrap flex-shrink-0">
              {(ts`Canceled`)->React.string}
            </span>
            <Lucide.ChevronDown
              size=14
              className={"text-gray-300 dark:text-gray-600 flex-shrink-0 transition-transform " ++ (
                showCanceledDetails ? "rotate-180" : ""
              )}
            />
          </div>
          <FramerMotion.AnimatePresence>
            {showCanceledDetails
              ? <FramerMotion.Div
                  key="canceled-details"
                  initial={FramerMotion.opacity: 0., y: -4.}
                  animate={FramerMotion.opacity: 1., y: 0.}
                  exit={FramerMotion.opacity: 0., y: -4.}
                  className="overflow-hidden">
                  <div
                    className="px-4 md:px-6 py-3 flex items-start gap-3 md:gap-4 cursor-pointer opacity-70 border-t border-gray-100 dark:border-[#2a2b30]"
                    onClick={_ => openEvent()}>
                    // Sized so the details start under the title: the time
                    // cell's width plus the row's gap, less this row's padding.
                    <div className="w-16 md:w-[4.5rem] flex-shrink-0 flex flex-col items-start pt-0.5">
                      <span className="font-mono text-xs text-gray-400 dark:text-gray-500">
                        {durationStr->Option.getOr("")->React.string}
                      </span>
                    </div>
                    <div className="flex-1 min-w-0">
                      <div
                        className="flex items-center flex-wrap gap-x-1.5 gap-y-1 text-xs text-gray-500 dark:text-gray-500">
                        {club
                        ->Option.flatMap(c => c.name)
                        ->Option.map(name => <>
                          <span> {name->React.string} </span>
                          <span> {"·"->React.string} </span>
                        </>)
                        ->Option.getOr(React.null)}
                        priceSegment
                        <span className="truncate">
                          {location
                          ->Option.flatMap(l => l.name->Option.map(name => name->React.string))
                          ->Option.getOr(React.null)}
                        </span>
                      </div>
                      {
                        let tagsArr = tags->Option.getOr([])
                        let hasComp = tagsArr->Array.some(t => t->String.toLowerCase == "comp")
                        let otherTags = tagsArr->Array.filter(t => t->String.toLowerCase != "comp")
                        <ResponsiveTooltip.Provider>
                          <div className="flex flex-wrap gap-1.5 mt-1">
                            {isUnlisted ? <EventTag tag="unlisted" responsive=true /> : React.null}
                            {hasComp ? <EventTag tag="comp" responsive=true /> : React.null}
                            {otherTags
                            ->Array.mapWithIndex((tag, i) =>
                              <EventTag key={Int.toString(i)} tag responsive=true />
                            )
                            ->React.array}
                          </div>
                        </ResponsiveTooltip.Provider>
                      }
                    </div>
                  </div>
                </FramerMotion.Div>
              : React.null}
          </FramerMotion.AnimatePresence>
        </div>
      : <>
          <SwipeAction
            rightActions={isTouchDevice ? actionButton : React.null}
            disableDrag={!isTouchDevice || isShadow}
            onFullSwipeLeft={isTouchDevice && !isShadow
              ? () => {
                  switch viewerRsvpStatus {
                  | Some(Invited) => setShowDecline(_ => true)
                  | Some(Confirmed) | Some(Waitlist) | Some(Pending) =>
                    if leaveLocked {
                      ()
                    } else if waitlistCount > 0 {
                      setShowLeaveConfirm(_ => true)
                    } else {
                      onLeave()
                    }
                  | None =>
                    switch viewer {
                    | None => navigate(loginHref, None)
                    | Some(_) => doJoinWithProfileCheck()
                    }
                  }
                }
              : () => ()}
            onTapped={() => openEvent()}
            className="bg-white dark:bg-[#222326]">
            <div
              className="px-4 md:px-6 py-4 flex items-start gap-3 md:gap-6 cursor-pointer transition-colors duration-150 ease-out hover:bg-gray-50/70 dark:hover:bg-[#26272b]">
              <div
                className="-my-4 -ml-4 md:-ml-6 flex w-20 md:w-24 flex-shrink-0 self-stretch flex-col items-start border-r border-gray-200 bg-gray-50/80 px-3 md:px-6 py-4 pt-[18px] dark:border-[#34353a] dark:bg-[#1e1f23]">
                <span
                  className={"font-mono font-bold whitespace-nowrap dark:text-gray-100 " ++ (
                    hasDayPeriod ? "text-[13px] md:text-base" : "text-base"
                  )}>
                  {startTime(~dayPeriodClass="text-[9px] md:text-[10px]")}
                </span>
                <span
                  className="mt-1 whitespace-nowrap font-mono text-[10px] text-gray-500 dark:text-gray-400">
                  {durationStr->Option.getOr("")->React.string}
                </span>
              </div>
              <div className="flex min-w-0 flex-1 flex-col gap-1.5">
                <h4 className="font-medium truncate text-gray-900 dark:text-gray-100">
                  {title->Option.getOr(ts`[missing title]`)->React.string}
                </h4>
                <div
                  className="flex items-center flex-wrap gap-x-1.5 gap-y-1 text-xs text-gray-600 dark:text-gray-400">
                  {club
                  ->Option.flatMap(c => c.name)
                  ->Option.map(name => <>
                    <span className="font-medium text-gray-800 dark:text-gray-300">
                      {name->React.string}
                    </span>
                    <span> {"·"->React.string} </span>
                  </>)
                  ->Option.getOr(React.null)}
                  priceSegment
                  <span className="truncate">
                    {location
                    ->Option.flatMap(l => l.name->Option.map(name => name->React.string))
                    ->Option.getOr(React.null)}
                  </span>
                </div>
                {
                  let tagsArr = tags->Option.getOr([])
                  let hasComp = tagsArr->Array.some(t => t->String.toLowerCase == "comp")
                  let otherTags = tagsArr->Array.filter(t => t->String.toLowerCase != "comp")
                  <ResponsiveTooltip.Provider>
                    <div className="flex flex-wrap gap-1.5 mt-0.5">
                      {isUnlisted ? <EventTag tag="unlisted" responsive=true /> : React.null}
                      {hasComp ? <EventTag tag="comp" responsive=true /> : React.null}
                      {otherTags
                      ->Array.mapWithIndex((tag, i) =>
                        <EventTag key={Int.toString(i)} tag responsive=true />
                      )
                      ->React.array}
                    </div>
                  </ResponsiveTooltip.Provider>
                }
              </div>
              // The capacity bar and the status badge need a row of 36rem or
              // more; a narrower row (a phone, or the map page's half-width
              // list) shows the color-coded count and the rating instead.
              <div
                className="w-20 [@container(min-width:36rem)]:w-44 flex-shrink-0 flex flex-col items-end gap-1.5 pt-1">
                {badgeStatus
                ->Option.map(s =>
                  <div className="hidden [@container(min-width:36rem)]:block">
                    <StatusBadge status=s />
                  </div>
                )
                ->Option.getOr(React.null)}
                <div className="[@container(min-width:36rem)]:hidden flex flex-col items-end gap-1">
                  {badgeStatus
                  ->Option.map(s => {
                    let isJoined = s == Confirmed
                    let dotBg = isJoined
                      ? "bg-[#bdf25d]/20 border border-[#bdf25d]"
                      : "bg-[#ffb042]/20 border border-[#ffb042]"
                    <div
                      className={"w-5 h-5 rounded-full flex items-center justify-center " ++ dotBg}>
                      {isJoined
                        ? <svg width="10" height="10" viewBox="0 0 14 14" fill="none">
                            <path
                              d="M3 7.5L5.5 10L11 4"
                              stroke="#65a30d"
                              strokeWidth="2"
                              strokeLinecap="round"
                              strokeLinejoin="round"
                            />
                          </svg>
                        : <svg width="10" height="10" viewBox="0 0 14 14" fill="none">
                            <circle cx="7" cy="7" r="5" stroke="#ffb042" strokeWidth="1.5" />
                            <path
                              d="M7 4.5V7.5L9 9"
                              stroke="#ffb042"
                              strokeWidth="1.5"
                              strokeLinecap="round"
                              strokeLinejoin="round"
                            />
                          </svg>}
                    </div>
                  })
                  ->Option.getOr(React.null)}
                  <CapacityCount filled=playersCount total=maxRsvps status shadow=isShadow />
                  {avgDupr
                  ->Option.map(v => <DuprBadge value=v size=#sm />)
                  ->Option.getOr(React.null)}
                </div>
                <div className="hidden [@container(min-width:36rem)]:flex items-center gap-3">
                  {avgDupr
                  ->Option.map(v => <DuprBadge value=v size=#md />)
                  ->Option.getOr(React.null)}
                  <ProgressBar filled=playersCount total=maxRsvps status shadow=isShadow />
                </div>
              </div>
            </div>
          </SwipeAction>
          {isTouchDevice || isShadow
            ? React.null
            : <FramerMotion.Div
                className={"absolute right-0 top-0 bottom-0 w-[120px] flex items-center justify-center z-20 " ++
                actionBg}
                initial={x: 120.}
                animate={{FramerMotion.x: hovered ? 0. : 120.}}
                transition={{type_: "spring", stiffness: 900, damping: 35, mass: 0.4}}>
                <button
                  onClick={e => {
                    ReactEvent.Mouse.stopPropagation(e)
                    handleActionClick(e)
                    setHovered(_ => false)
                  }}
                  className={"flex items-center gap-1.5 font-semibold text-sm " ++ actionTextColor}>
                  {actionLabel->React.string}
                  <Lucide.ChevronLeft size=16 />
                </button>
              </FramerMotion.Div>}
        </>}
    <ConfirmDialog
      title={t`Leave event`}
      description={t`There are players on the waitlist. If you leave, your spot will be given to the next person. Are you sure?`}
      setIsOpen={setShowLeaveConfirm}
      isOpen={showLeaveConfirm}
      onConfirmed={_ => onLeave()}
    />
    {viewerRsvpStatus == Some(Invited)
      ? <DeclineInviteDialog
          eventId=id connections=[getConnectionId()] isOpen=showDecline setIsOpen=setShowDecline
        />
      : React.null}
    {profileGate.modal}
  </div>
}
