%%raw("import { t } from '@lingui/macro'")

@module("date-fns")
external differenceInHoursRaw: (Js.Date.t, Js.Date.t) => int = "differenceInHours"

let relativeTimeStr = (dateStr: string): string => {
  let date = dateStr->Js.Date.fromString
  let now = Js.Date.make()
  let hours = differenceInHoursRaw(now, date)
  if hours < 1 {
    let mins = DateFns.differenceInMinutes(now, date)->Float.toInt
    if mins < 1 {
      "just now"
    } else {
      Int.toString(mins) ++ "m ago"
    }
  } else if hours < 24 {
    Int.toString(hours) ++ "h ago"
  } else if hours < 48 {
    "Yesterday"
  } else {
    Int.toString(hours / 24) ++ "d ago"
  }
}

// Matches EventUpdated.re backend DTO
type eventUpdatedNotification = {
  eventId: option<string>,
  eventName: string,
  activityType: string,
  actorUserName: string,
  details: option<string>,
}

// Matches UserJoinedClub.re backend DTO
type userJoinedClubNotification = {
  clubSlug: string,
  clubName: string,
  actorUserName: string,
  membershipStatus: string,
}

// Matches ClubEventNotification.re backend DTO: an event its club was told
// about ("Notify club"). Ids are plain node id strings.
type clubEventNotification = {
  clubName: string,
  eventId: string,
  eventTitle: string,
  senderName: string,
  note: option<string>,
}

type decodedNotification =
  | EventUpdated(eventUpdatedNotification)
  | UserJoinedClub(userJoinedClubNotification)
  | ClubEvent(clubEventNotification)

let decodeId = (json: Js.Json.t): option<string> =>
  switch json->Js.Json.decodeArray {
  | Some(arr) =>
    switch (
      arr->Array.get(0)->Option.flatMap(v => Js.Json.decodeString(v)),
      arr->Array.get(1)->Option.flatMap(v => Js.Json.decodeString(v)),
    ) {
    | (Some(prefix), Some(rawId)) => Some(prefix ++ "_" ++ rawId)
    | _ => None
    }
  | None => None
  }

let decodeEventUpdated = (d: Js.Dict.t<Js.Json.t>): option<eventUpdatedNotification> =>
  switch (
    d->Js.Dict.get("activityType")->Option.flatMap(Js.Json.decodeString(_)),
    d->Js.Dict.get("actorUserName")->Option.flatMap(Js.Json.decodeString(_)),
    d->Js.Dict.get("eventName")->Option.flatMap(Js.Json.decodeString(_)),
  ) {
  | (Some(activityType), Some(actorUserName), Some(eventName)) =>
    Some({
      activityType,
      actorUserName,
      eventName,
      eventId: d->Js.Dict.get("eventId")->Option.flatMap(decodeId),
      details: d->Js.Dict.get("details")->Option.flatMap(Js.Json.decodeString(_)),
    })
  | _ => None
  }

let decodeUserJoinedClub = (d: Js.Dict.t<Js.Json.t>): option<userJoinedClubNotification> =>
  switch (
    d->Js.Dict.get("clubSlug")->Option.flatMap(Js.Json.decodeString(_)),
    d->Js.Dict.get("clubName")->Option.flatMap(Js.Json.decodeString(_)),
    d->Js.Dict.get("actorUserName")->Option.flatMap(Js.Json.decodeString(_)),
    d->Js.Dict.get("membershipStatus")->Option.flatMap(Js.Json.decodeString(_)),
  ) {
  | (Some(clubSlug), Some(clubName), Some(actorUserName), Some(membershipStatus)) =>
    Some({clubSlug, clubName, actorUserName, membershipStatus})
  | _ => None
  }

let decodeClubEvent = (d: Js.Dict.t<Js.Json.t>): option<clubEventNotification> =>
  switch (
    d->Js.Dict.get("clubName")->Option.flatMap(Js.Json.decodeString(_)),
    d->Js.Dict.get("eventId")->Option.flatMap(Js.Json.decodeString(_)),
    d->Js.Dict.get("eventTitle")->Option.flatMap(Js.Json.decodeString(_)),
    d->Js.Dict.get("senderName")->Option.flatMap(Js.Json.decodeString(_)),
  ) {
  | (Some(clubName), Some(eventId), Some(eventTitle), Some(senderName)) =>
    Some({
      clubName,
      eventId,
      eventTitle,
      senderName,
      note: d->Js.Dict.get("note")->Option.flatMap(Js.Json.decodeString(_)),
    })
  | _ => None
  }

let decodeNotification = (topic: string, payloadStr: string): option<decodedNotification> =>
  try {
    switch payloadStr->Js.Json.parseExn->Js.Json.decodeObject {
    | Some(d) =>
      let parts = topic->Js.String2.split(".")
      switch parts->Array.get(2) {
      | Some("user_joined_club") => decodeUserJoinedClub(d)->Option.map(n => UserJoinedClub(n))
      | Some("club_event") => decodeClubEvent(d)->Option.map(n => ClubEvent(n))
      | _ => decodeEventUpdated(d)->Option.map(n => EventUpdated(n))
      }
    | None => None
    }
  } catch {
  | _ => None
  }

let activityTypeFromTopic = (topic: string): string => {
  let parts = topic->Js.String2.split(".")
  parts->Array.get(2)->Option.getOr(topic)
}

let synthesizeTitle = (activityType: string, ~details: option<string>): string => {
  let ts = Lingui.UtilString.t
  switch activityType {
  | "host_message" => ts`Host Message`
  | "comment_added" => ts`New Comment`
  | "rsvp_created" => ts`Joined`
  | "rsvp_added" => ts`Added to Event`
  // Delivered only to the invitee, who still has to join to confirm the spot.
  | "rsvp_invited" => ts`Invited to Event`
  | "rsvp_promoted" => ts`Off Waitlist`
  | "rsvp_deleted" => ts`Left Event`
  | "rsvp_removed" => ts`Removed from Event`
  // The event's times, capacity or details changed: sent when events are
  // merged into it, or court bookings added to or cancelled from it.
  | "details_updated" => ts`Event Updated`
  | "user_joined_club" => ts`Joined Club`
  | "club_event" => ts`Club Event`
  | "direct" => ts`New message`
  | "direct_invite" => ts`Invitation`
  | "event_status" =>
    switch details {
    | Some("canceled") => ts`Event Canceled`
    | _ => ts`Event Uncanceled`
    }
  | _ => ts`Notification`
  }
}

module Icon = {
  @react.component
  let make = (~activityType: string, ~details: option<string>, ~compact: bool=false) => {
    let iconSize = compact ? "w-3 h-3" : "w-3.5 h-3.5"
    let wrapperSize = compact ? "w-7 h-7" : "w-8 h-8"
    let (bg, fg, icon) = switch activityType {
    | "rsvp_created" => (
        "bg-emerald-100 dark:bg-emerald-900/30",
        "text-emerald-600 dark:text-emerald-400",
        <Lucide.CheckCircle2 className=iconSize />,
      )
    | "rsvp_added" => (
        "bg-emerald-100 dark:bg-emerald-900/30",
        "text-emerald-600 dark:text-emerald-400",
        <Lucide.UserPlus className=iconSize />,
      )
    // Violet matches the Invites section on the event page.
    | "rsvp_invited" => (
        "bg-violet-100 dark:bg-violet-900/30",
        "text-violet-600 dark:text-violet-400",
        <Lucide.Mail className=iconSize />,
      )
    | "rsvp_promoted" => (
        "bg-blue-100 dark:bg-blue-900/30",
        "text-blue-600 dark:text-blue-400",
        <Lucide.ArrowUpCircle className=iconSize />,
      )
    | "rsvp_deleted" => (
        "bg-red-100 dark:bg-red-900/30",
        "text-red-600 dark:text-red-400",
        <Lucide.X className=iconSize />,
      )
    | "rsvp_removed" => (
        "bg-orange-100 dark:bg-orange-900/30",
        "text-orange-600 dark:text-orange-400",
        <Lucide.X className=iconSize />,
      )
    | "host_message" => (
        "bg-indigo-100 dark:bg-indigo-900/30",
        "text-indigo-600 dark:text-indigo-400",
        <Lucide.MessageCircle className=iconSize />,
      )
    | "comment_added" => (
        "bg-sky-100 dark:bg-sky-900/30",
        "text-sky-600 dark:text-sky-400",
        <Lucide.MessageCircle className=iconSize />,
      )
    | "user_joined_club" => (
        "bg-violet-100 dark:bg-violet-900/30",
        "text-violet-600 dark:text-violet-400",
        <Lucide.Users className=iconSize />,
      )
    | "club_event" => (
        "bg-emerald-100 dark:bg-emerald-900/30",
        "text-emerald-600 dark:text-emerald-400",
        <Lucide.CalendarPlus className=iconSize />,
      )
    // A private message; an invite's note keeps the invite's envelope.
    | "direct" => (
        "bg-violet-100 dark:bg-violet-900/30",
        "text-violet-600 dark:text-violet-400",
        <Lucide.MessageCircle className=iconSize />,
      )
    | "direct_invite" => (
        "bg-violet-100 dark:bg-violet-900/30",
        "text-violet-600 dark:text-violet-400",
        <Lucide.Mail className=iconSize />,
      )
    | "details_updated" => (
        "bg-sky-100 dark:bg-sky-900/30",
        "text-sky-600 dark:text-sky-400",
        <Lucide.Calendar className=iconSize />,
      )
    | "event_status" =>
      switch details {
      | Some("canceled") => (
          "bg-red-100 dark:bg-red-900/30",
          "text-red-600 dark:text-red-400",
          <Lucide.Calendar className=iconSize />,
        )
      | _ => (
          "bg-emerald-100 dark:bg-emerald-900/30",
          "text-emerald-600 dark:text-emerald-400",
          <Lucide.Calendar className=iconSize />,
        )
      }
    | _ => (
        "bg-gray-100 dark:bg-[#2a2b30]",
        "text-gray-500 dark:text-gray-400",
        <Lucide.Bell className=iconSize />,
      )
    }
    <div
      className={`${wrapperSize} rounded-full ${bg} ${fg} flex items-center justify-center flex-shrink-0`}>
      {icon}
    </div>
  }
}

// compact=false  → full inbox row (Link navigation, dismiss button)
// compact=true   → popover row (onClick navigation, no dismiss)
// onDismiss      → shows dismiss button when provided (non-compact)
// onNavigate     → called with the resolved URL when the row is clicked (compact)
@react.component
let make = (
  ~topic: string,
  ~payload: option<string>,
  ~createdAt: string,
  ~compact: bool=false,
  ~onDismiss: unit => unit=?,
  ~onNavigate: string => unit=?,
) => {
  let notification = payload->Option.flatMap(s => decodeNotification(topic, s))
  // A private message the viewer received; it opens the conversation with
  // its sender. (The inbox never lists the viewer's own sent copies.)
  let direct = DirectMessage.decode(~id="", ~topic, ~payload, ~createdAt)
  let (activityType, actor, detailsOpt, contextName, url) = switch (direct, notification) {
  | (Some(m), _) =>
    let (withUserId, withUserName) = DirectMessage.counterpart(m)
    (
      DirectMessage.isInvite(m) ? "direct_invite" : "direct",
      Some(withUserName),
      Some(m.body),
      m.eventName,
      Some(DirectMessage.threadPath(withUserId)),
    )
  | (None, notification) =>
  switch notification {
  | Some(EventUpdated(n)) => (
      n.activityType,
      Some(n.actorUserName),
      n.details,
      Some(n.eventName),
      n.eventId->Option.map(id => "/events/" ++ id),
    )
  | Some(UserJoinedClub(n)) => (
      "user_joined_club",
      Some(n.actorUserName),
      None,
      Some(n.clubName),
      Some("/clubs/" ++ n.clubSlug ++ "/members"),
    )
  // Who shared it with which club, the event, and what they wrote.
  | Some(ClubEvent(n)) => (
      "club_event",
      Some(n.senderName ++ " · " ++ n.clubName),
      n.note,
      Some(n.eventTitle),
      Some("/events/" ++ n.eventId),
    )
  | None => (activityTypeFromTopic(topic), None, None, None, None)
  }
  }
  let title = synthesizeTitle(activityType, ~details=detailsOpt)
  let timeStr = relativeTimeStr(createdAt)
  let detailsStr = detailsOpt->Option.getOr("")

  let subInfo =
    <>
      {actor
      ->Option.map(a =>
        <p
          className={compact
            ? "text-[11px] font-medium text-gray-700 dark:text-gray-300 mt-0.5 leading-snug"
            : "text-xs font-medium text-gray-700 dark:text-gray-300 mt-0.5"}>
          {a->React.string}
        </p>
      )
      ->Option.getOr(React.null)}
      {contextName
      ->Option.map(name =>
        <p
          className="font-mono text-[10px] text-gray-400 dark:text-gray-500 mt-0.5 inline-flex items-center gap-1">
          <Lucide.Calendar size={compact ? 9 : 10} />
          {name->React.string}
        </p>
      )
      ->Option.getOr(React.null)}
      {detailsStr != ""
        ? <p
            className={compact
              ? "text-[11px] text-gray-600 dark:text-gray-400 mt-0.5 line-clamp-2 leading-snug"
              : "text-xs text-gray-600 dark:text-gray-400 mt-0.5 leading-snug"}>
            {detailsStr->React.string}
          </p>
        : React.null}
    </>

  let info = if compact {
    <div className="flex-1 min-w-0">
      <div className="flex items-start justify-between gap-2">
        <h4 className="text-xs font-medium text-gray-900 dark:text-gray-100 leading-snug truncate">
          {title->React.string}
        </h4>
        <span
          className="font-mono text-[10px] text-gray-400 dark:text-gray-500 flex-shrink-0 whitespace-nowrap">
          {timeStr->React.string}
        </span>
      </div>
      {subInfo}
    </div>
  } else {
    <div className="flex-1 min-w-0">
      <div className="flex items-start justify-between gap-3">
        <div className="min-w-0 flex-1">
          <h3 className="text-sm font-medium text-gray-900 dark:text-gray-100 leading-snug">
            {title->React.string}
          </h3>
          {subInfo}
        </div>
        <span
          className="font-mono text-[10px] text-gray-400 dark:text-gray-500 flex-shrink-0 pt-0.5 whitespace-nowrap">
          {timeStr->React.string}
        </span>
      </div>
    </div>
  }

  let content =
    <>
      <Icon activityType details=detailsOpt compact />
      {info}
    </>

  if compact {
    let baseClass = "relative flex items-start gap-2.5 px-4 py-3 transition-colors hover:bg-gray-50 dark:hover:bg-[#2a2b30]"
    switch (url, onNavigate) {
    | (Some(u), Some(nav)) =>
      <div className={baseClass ++ " cursor-pointer"} onClick={_ => nav(u)}> {content} </div>
    | _ => <div className=baseClass> {content} </div>
    }
  } else {
    <div
      className="group relative flex items-start gap-3 px-4 py-3.5 transition-colors hover:bg-gray-50 dark:hover:bg-[#2a2b30]">
      {switch url {
      | Some(u) =>
        <LangProvider.Router.Link to=u className="flex items-start gap-3 flex-1 min-w-0">
          {content}
        </LangProvider.Router.Link>
      | None => <div className="flex items-start gap-3 flex-1 min-w-0"> {content} </div>
      }}
      {switch onDismiss {
      | Some(dismiss) =>
        <button
          onClick={e => {
            e->ReactEvent.Mouse.stopPropagation
            dismiss()
          }}
          className="opacity-0 group-hover:opacity-100 transition-opacity text-gray-400 hover:text-gray-700 dark:hover:text-gray-200 flex-shrink-0 mt-0.5"
          title="Dismiss">
          <Lucide.X size=13 />
        </button>
      | None => React.null
      }}
    </div>
  }
}
