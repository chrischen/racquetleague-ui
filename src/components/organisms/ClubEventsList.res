%%raw("import { t, plural } from '@lingui/macro'")

module Fragment = %relay(`
  fragment ClubEventsListFragment on Club
  @argumentDefinitions (
    after: { type: "String" }
    before: { type: "String" }
    first: { type: "Int", defaultValue: 20 }
    afterDate: { type: "Datetime" }
    token: { type: "String" }
    level: { type: "Float" }
    allLevel: { type: "Boolean" }
  )
  @refetchable(queryName: "ClubEventsListRefetchQuery") {
    id
    slug
    defaultActivity {
      id
    }
    viewerMembership {
      isAdmin
      isOwner
      status
    }
    events(
      after: $after
      first: $first
      before: $before
      afterDate: $afterDate
      token: $token
      filters: {level: $level, allLevel: $allLevel}
    )
      @connection(key: "ClubEventsListFragment_events") {
      edges {
        node {
          id
          title
          startDate
          endDate
          timezone
          maxRsvps
          activity { id }
          listed
          shadow
          deleted
          club { id }
          location { id }
          rsvps(first: 100) {
            edges {
              node {
                id
                listType
              }
            }
          }
          ...PkEventRow_event
        }
      }
      pageInfo { hasNextPage hasPreviousPage endCursor startCursor }
    }
  }
`)

// "Host event" in a day's availability editor normally opens the create-event
// form with that window preset. A location club's events are always open play
// at its home court, so there the same button creates the event on the spot;
// the list refetches to show it.
module CreateEventMutation = %relay(`
  mutation ClubEventsListCreateEventMutation($input: CreateEventInput!) {
    createEvent(input: $input) {
      errors {
        message
      }
      event {
        id
      }
    }
  }
`)

let ts = Lingui.UtilString.t

let mainRsvpCount = (edge: ClubEventsListFragment_graphql.Types.fragment_events_edges_node) =>
  edge.rsvps
  ->Option.flatMap(r => r.edges)
  ->Option.getOr([])
  ->Array.filterMap(e => e)
  ->Array.filterMap(e => e.node)
  ->Array.filter(n => n.listType == None || n.listType == Some(0))
  ->Array.length

let hasOpenSpots = (edge: ClubEventsListFragment_graphql.Types.fragment_events_edges_node) =>
  switch edge.maxRsvps {
  | None => true
  | Some(max) => mainRsvpCount(edge) < max
  }

// Select mode (the club's owner and full members, to merge events): whether
// an event is ticked, and ticking it.
type selection = {
  isSelected: string => bool,
  toggle: string => unit,
}

module Day = {
  @react.component
  let make = (
    ~label: string,
    ~triggerLabel: string,
    ~dateDetails: string,
    ~date: Js.Date.t,
    ~events: array<ClubEventsListFragment_graphql.Types.fragment_events_edges_node>,
    ~viewerUser: option<RescriptRelay.fragmentRefs<[> #PkEventRow_user]>>,
    ~query: RescriptRelay.fragmentRefs<[> #UseProfileGate_query]>,
    ~availabilityData: PkEventsAvailabilityDay_query_graphql.Types.fragment,
    ~onAvailabilityRefetchNeeded: unit => unit,
    ~activityId: string,
    ~isLoggedIn: bool,
    ~requireProfile: (unit => unit) => unit,
    // The day, the drafted window and the level tags the host picked.
    ~onHostEvent: (string, TimeWindow.playIntent, ~tags: array<string>) => unit,
    // Club scope for the players list and heatmap.
    ~clubSlug: option<string>,
    // A location club hosts on the spot, so its editor also picks the level.
    ~showLevelPicker: bool,
    ~onEventClick: option<string => unit>=?,
    ~onHoverLocation: option<option<string> => unit>=?,
    ~selectedLocationId: option<string>=?,
    ~selection: option<selection>=?,
  ) => {
    let isoDate = {
      let y = date->Js.Date.getFullYear->Float.toInt->Int.toString
      let m = (date->Js.Date.getMonth->Float.toInt + 1)->Int.toString->String.padStart(2, "0")
      let d = date->Js.Date.getDate->Float.toInt->Int.toString->String.padStart(2, "0")
      y ++ "-" ++ m ++ "-" ++ d
    }
    let (levelTags, setLevelTags) = React.useState(() => [LevelTagPills.allLevel])
    let hostOptions = showLevelPicker
      ? Some(
          <LevelTagPills
            selected=levelTags
            onChange={tags => setLevelTags(_ => tags)}
            legend={Lingui.Util.t`Skill level`}
          />,
        )
      : None
    // The trigger is the day's "Add to <day>" button: it opens the availability
    // editor, whose "Host event" carries the drafted window to onHostEvent.
    let renderHeader = (trigger: React.element) =>
      <div className="px-4 md:px-6 py-3 flex items-center justify-between">
        <div className="flex items-baseline gap-3">
          <h3 className="font-semibold text-gray-900 dark:text-gray-100">
            {label->React.string}
          </h3>
          <span className="font-mono text-xs text-gray-400 dark:text-gray-500">
            {(dateDetails ++
            " · " ++
            Int.toString(events->Array.filter(e => e.deleted->Option.isNone)->Array.length) ++
            " " ++
            Lingui.UtilString.plural(
              events->Array.filter(e => e.deleted->Option.isNone)->Array.length,
              {one: ts`event`, other: ts`events`},
            ))->React.string}
          </span>
        </div>
        {trigger}
      </div>
    <>
      <PkEventsAvailabilityDay
        data=availabilityData
        localDate=isoDate
        dateGroup=label
        activityId
        onRefetchNeeded=onAvailabilityRefetchNeeded
        isLoggedIn
        onCreateEvent={intent => onHostEvent(isoDate, intent, ~tags=levelTags)}
        renderHeader
        requireProfile
        triggerLabel
        triggerIcon={<Lucide.Plus size=11 />}
        ?clubSlug
        ?hostOptions
      />
      {events
      ->Array.mapWithIndex((edge, idx) => {
        let waitlistCount = switch edge.maxRsvps {
        | None => 0
        | Some(max) => Js.Math.max_int(0, mainRsvpCount(edge) - max)
        }
        let row =
          <PkEventRow
          event=edge.fragmentRefs
          user=viewerUser
          isLastInGroup={idx == Array.length(events) - 1}
          waitlistCount
          query
          ?onEventClick
          ?onHoverLocation
          dimmed={selectedLocationId
          ->Option.map(selId =>
            edge.location
            ->Option.flatMap(l => Some(l.id))
            ->Option.map(lid => lid != selId)
            ->Option.getOr(false)
          )
          ->Option.getOr(false)}
        />
        // In select mode a layer over the row ticks it instead of opening it
        // (the row, under it, never sees the hover that slides in its Join
        // button). It sits above the row's own layers (z-20: the swipe
        // content, the Join panel), isolated so it stays inside the row.
        // Cancelled events and a venue's sessions can't be merged, so
        // they're veiled instead.
        <div key=edge.id className={selection->Option.isSome ? "relative isolate" : "relative"}>
          row
          {switch selection {
          | None => React.null
          | Some(_) if edge.deleted->Option.isSome || edge.shadow == Some(true) =>
            <div
              className="absolute inset-0 z-30 cursor-not-allowed bg-white/60 dark:bg-[#18191c]/60"
            />
          | Some(sel) =>
            let checked = sel.isSelected(edge.id)
            <button
              type_="button"
              onClick={_ => sel.toggle(edge.id)}
              ariaPressed={checked ? #"true" : #"false"}
              ariaLabel={ts`Select ${edge.title->Option.getOr("")}`}
              className={Util.cx([
                "absolute inset-0 z-30 flex items-center justify-end pr-4 transition-colors md:pr-6",
                checked
                  ? "bg-[#bdf25d]/15 ring-2 ring-inset ring-[#94c93a]"
                  : "hover:bg-[#bdf25d]/10",
              ])}>
              <span
                className={Util.cx([
                  "flex h-6 w-6 items-center justify-center rounded-md border shadow-sm",
                  checked
                    ? "border-[#94c93a] bg-[#bdf25d] text-black"
                    : "border-gray-300 bg-white dark:border-gray-600 dark:bg-[#18191c]",
                ])}>
                {checked ? <Lucide.Check size=16 /> : React.null}
              </span>
            </button>
          }}
        </div>
      })
      ->React.array}
    </>
  }
}

@react.component
let make = (
  ~events: RescriptRelay.fragmentRefs<[> #ClubEventsListFragment]>,
  ~query: RescriptRelay.fragmentRefs<[> #UseProfileGate_query | #PkEventsAvailabilityDay_query]>,
  ~viewerUser: option<RescriptRelay.fragmentRefs<[> #PkEventRow_user]>>=?,
  ~onHoverLocation: option<option<string> => unit>=?,
  ~selectedLocationId: option<string>=?,
) => {
  let {data, refetch, hasNext, isLoadingNext: _, isLoadingPrevious} = Fragment.usePagination(events)
  let allEvents = data.events->Fragment.getConnectionNodes
  let pageInfo = data.events.pageInfo
  let hasPrevious = pageInfo.hasPreviousPage

  let ctx = DrawerContext.use()

  // Availability rides in the page's root query; one fragment read is shared by
  // every Day bucket, as in PkEventsList. Sharing availability asks for more of
  // a profile than joining does, hence its own gate.
  let (availabilityData, availabilityRefetch) = PkEventsAvailabilityDay.Fragment.useRefetchable(
    query,
  )
  let availabilityGate = UseProfileGate.use(~query, ~context=ProfileModal.Availability)
  let isLoggedIn = viewerUser->Option.isSome
  let activityId =
    data.defaultActivity->Option.map(a => a.id)->Option.getOr(PlayIntentRow.defaultActivityId)
  let navigate = LangProvider.Router.useNavigate()
  let createHref = CreateEventLink.useHref()
  let (commitCreateEvent, _isCreating) = CreateEventMutation.use()
  let locationClub = LocationClub.ofSlug(data.slug)
  // Translated, so read here in render rather than as a module constant.
  let openPlayTitle = LocationClub.useOpenPlayTitle()
  let clubPrefill = CreateEventLink.useClubPrefillParams(~slug=data.slug)

  // StoreAndNetwork: the store renders (stale) data while the network response
  // brings in nodes Relay can't add to linked arrays itself.
  let onAvailabilityRefetchNeeded = () =>
    availabilityRefetch(
      ~variables=PkEventsAvailabilityDay.Fragment.makeRefetchVariables(),
      ~fetchPolicy=RescriptRelay.StoreAndNetwork,
    )->RescriptRelay.Disposable.ignore

  let onRefresh = () => {
    Js.Promise.make((~resolve, ~reject as _) => {
      let _ = refetch(
        ~variables=Fragment.makeRefetchVariables(~id=data.id),
        ~fetchPolicy=RescriptRelay.NetworkOnly,
        ~onComplete=_err => resolve(),
      )
    })
  }

  // Creates the open-play event straight from the drafted window, mirroring
  // the form's own defaults for a new event (private, 24h cancel deadline, the
  // picked level tags with their derived minimum rating) and its zone handling
  // (the browser's zone, applied to the wall-clock start; the end follows by
  // the window's length).
  let hostInstantly = (
    isoDate: string,
    intent: TimeWindow.playIntent,
    ~tags: array<string>,
    ~club: LocationClub.t,
  ) => {
    let tz = Util.Timezone.browser()
    let startDate = Util.Timezone.fromWallClock(
      isoDate ++ "T" ++ TimeWindow.hourToTime(intent.start),
      tz,
    )
    let endDate = Js.Date.fromFloat(
      startDate->Js.Date.getTime +. (intent.end -. intent.start) *. 3600000.,
    )
    commitCreateEvent(
      ~variables={
        input: {
          title: openPlayTitle,
          details: "",
          activity: activityId,
          locationId: club.homeLocationId,
          clubId: data.id,
          startDate: startDate->Util.Datetime.fromDate,
          endDate: endDate->Util.Datetime.fromDate,
          listed: false,
          timezone: tz,
          maxRsvps: club.maxPlayers,
          tags: tags->Array.filter(t => t != "rec"),
          minRating: ?EventTags.minRatingFromTags(tags),
          cancelDeadline: CreateLocationEventForm.defaultCancelDeadline,
        },
      },
      ~onCompleted=({createEvent}, _errors) =>
        switch createEvent.errors {
        | None | Some([]) => onRefresh()->ignore
        | Some(errors) =>
          errors->Array.forEach(e => Js.Console.error("Failed to host event: " ++ e.message))
        },
    )->RescriptRelay.Disposable.ignore
  }

  let onHostEvent = (isoDate: string, intent: TimeWindow.playIntent, ~tags: array<string>) =>
    switch locationClub {
    | Some(club) => hostInstantly(isoDate, intent, ~tags, ~club)
    | None =>
      navigate(
        createHref(
          [
            ("clubId", data.id),
            ("date", isoDate),
            ("startHour", intent.start->Float.toString),
            ("endHour", intent.end->Float.toString),
          ]->Array.concat(clubPrefill),
        ),
        None,
      )
    }

  let (searchParams, setSearchParams) = Router.useSearchParamsFunc()

  // The filter toolbar, as on Discover: `openSpots` is a client-side filter
  // over the loaded page, `level` re-runs the loader for a server-side match
  // against the events' level tags.
  let showOpenOnly =
    searchParams
    ->Router.ImmSearchParams.fromSearchParams
    ->Router.ImmSearchParams.get("openSpots")
    ->Option.map(v => v == "true")
    ->Option.getOr(false)
  let events = showOpenOnly ? allEvents->Array.filter(hasOpenSpots) : allEvents
  // The level filter (EventLevelFilter) lives in the `level` URL param; the
  // route loaders pass it to the server, so changing it re-runs the loader.
  let levelFilter =
    searchParams
    ->Router.ImmSearchParams.fromSearchParams
    ->Router.ImmSearchParams.get(EventLevelFilter.paramKey)
    ->EventLevelFilter.ofParam
  let onLevelChange = (value: EventLevelFilter.t) =>
    setSearchParams(prevParams => prevParams->EventLevelFilter.write(value))
  // Only ever present as "true"; toggling off removes it so the URL stays clean.
  let onShowOpenOnlyChange = (value: bool) =>
    setSearchParams(prevParams => {
      if value {
        prevParams->Router.SearchParams.set("openSpots", "true")
      } else {
        prevParams->Router.SearchParams.delete("openSpots")
      }
      prevParams
    })
  // Merging (ClubEventsMerge) is for the club's owner and full members; the
  // API checks again. Select mode ticks events instead of opening them.
  let canMerge = switch data.viewerMembership {
  | Some({isOwner: Some(true)}) => true
  | Some({isAdmin: Some(true), status: Some(Active) | None}) => true
  | _ => false
  }
  let (selecting, setSelecting) = React.useState(() => false)
  let (selectedIds, setSelectedIds) = React.useState((): array<string> => [])
  // The last merge, while its Undo is offered.
  let (lastMerge, setLastMerge) = React.useState((): option<(string, int)> => None)
  let stopSelecting = () => {
    setSelecting(_ => false)
    setSelectedIds(_ => [])
  }
  let selection = selecting
    ? Some({
        isSelected: id => selectedIds->Array.includes(id),
        toggle: id =>
          setSelectedIds(ids =>
            ids->Array.includes(id) ? ids->Array.filter(x => x != id) : ids->Array.concat([id])
          ),
      })
    : None
  let selectedEvents =
    allEvents
    ->Array.filter(e => selectedIds->Array.includes(e.id))
    ->Array.filterMap(e =>
      switch (e.startDate, e.endDate) {
      | (Some(start), Some(end_)) =>
        Some({
          ClubEventsMerge.id: e.id,
          title: e.title->Option.getOr(""),
          startDate: start->Util.Datetime.toDate,
          endDate: end_->Util.Datetime.toDate,
          timezone: e.timezone,
          maxRsvps: e.maxRsvps,
          locationId: e.location->Option.map(l => l.id),
          activityId: e.activity->Option.map(a => a.id),
        })
      | _ => None
      }
    )
  let selectToggle = canMerge
    ? Some(
        <button
          type_="button"
          onClick={_ => selecting ? stopSelecting() : setSelecting(_ => true)}
          ariaPressed={selecting ? #"true" : #"false"}
          className={Util.cx([
            "inline-flex h-8 items-center justify-center gap-1.5 rounded-md border px-2.5 text-xs font-semibold shadow-sm transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] focus-visible:ring-offset-1",
            selecting
              ? "border-[#94c93a] bg-[#bdf25d] text-black hover:bg-[#aee050]"
              : "border-gray-200 bg-white text-gray-700 hover:bg-gray-100 dark:border-[#3a3b40] dark:bg-[#222326] dark:text-gray-200 dark:hover:bg-[#2a2b30]",
          ])}>
          <Lucide.ListChecks size=13 />
          {(selecting ? ts`Done` : ts`Select to merge`)->React.string}
        </button>,
      )
    : None
  let locationFilter =
    <EventFiltersToolbar
      filters={
        EventFiltersToolbar.showOpenOnly,
        onShowOpenOnlyChange,
        level: levelFilter,
        onLevelChange,
      }
      trailing=?selectToggle
    />

  let selectedDate =
    searchParams->Router.ImmSearchParams.fromSearchParams->EventsListUtils.Filter.selectedDate

  let onSelectDate = (date: Js.Date.t) => {
    setSearchParams(prevParams => {
      EventsListUtils.Filter.ByAfterDate(date)
      ->EventsListUtils.Filter.updateParams(prevParams->Router.ImmSearchParams.fromSearchParams)
      ->Router.ImmSearchParams.toSearchParams
    })
  }

  let onClearDate = () => {
    setSearchParams(prevParams => {
      prevParams->Router.SearchParams.delete("afterDate")
      prevParams
    })
  }

  // The region's zone, as PkEventsList: weekday and date agree.
  let {timezone} = React.useContext(LangProvider.LocaleContext.context)
  let bucketSetup = EventsListUtils.makeBucketSetup(~timeZone=timezone)
  let intl = ReactIntl.useIntl()

  let formatDate = (date: Js.Date.t): string =>
    intl->ReactIntl.Intl.formatDateWithOptions(
      date,
      ReactIntl.dateTimeFormatOptions(~month=#short, ~day=#numeric, ()),
    )

  // (heading, date details, date, the day's "Add to <day>" trigger). The
  // trigger is its own message per kind of day, so weekday names keep their
  // capital in English ("Add to Friday") instead of lowercasing the heading.
  let getBucketMeta = (key: string): (string, string, Js.Date.t, string) =>
    switch key {
    | "today" => (
        ts`Today`,
        formatDate(bucketSetup.dateFromOffset(0.)),
        bucketSetup.dateFromOffset(0.),
        ts`Add to today`,
      )
    | "tomorrow" => (
        ts`Tomorrow`,
        formatDate(bucketSetup.dateFromOffset(1.)),
        bucketSetup.dateFromOffset(1.),
        ts`Add to tomorrow`,
      )
    | _ =>
      let (isNextWeek, dayIndex, date) = EventsListUtils.getBucketDateDetails(
        ~setup=bucketSetup,
        key,
      )
      let n = key->Int.fromString->Option.getOr(0)
      let dayName = switch dayIndex {
      | 0 => ts`Sunday`
      | 1 => ts`Monday`
      | 2 => ts`Tuesday`
      | 3 => ts`Wednesday`
      | 4 => ts`Thursday`
      | 5 => ts`Friday`
      | 6 => ts`Saturday`
      | _ => ""
      }
      let (label, triggerLabel) = if n == -1 {
        (ts`Yesterday`, ts`Add to yesterday`)
      } else if isNextWeek {
        (ts`Next ${dayName}`, ts`Add to next ${dayName}`)
      } else {
        (dayName, ts`Add to ${dayName}`)
      }
      (label, formatDate(date), date, triggerLabel)
    }

  let eventDates =
    events->Array.filterMap(e => e.startDate->Option.map(d => d->Util.Datetime.toDate))

  let bucketEventsDict = EventsListUtils.bucketEvents(
    ~setup=bucketSetup,
    ~getStartDate={
      (e: ClubEventsListFragment_graphql.Types.fragment_events_edges_node) => e.startDate
    },
    ~filterByDate=None,
    events,
  )

  let buckets = EventsListUtils.sortBucketKeys(
    bucketEventsDict->Js.Dict.keys,
  )->Array.filterMap(key =>
    bucketEventsDict
    ->Js.Dict.get(key)
    ->Option.map(bucketEvents => {
      let (label, dateDetails, date, triggerLabel) = getBucketMeta(key)
      (
        key,
        <Day
          label
          triggerLabel
          dateDetails
          date
          events=bucketEvents
          viewerUser
          query
          availabilityData
          onAvailabilityRefetchNeeded
          activityId
          isLoggedIn
          requireProfile={availabilityGate.require}
          onHostEvent
          clubSlug=data.slug
          showLevelPicker={locationClub->Option.isSome}
          onEventClick={id => ctx.openDrawer(<PkEventDrawer eventId=id />, "/events/" ++ id)}
          ?onHoverLocation
          ?selectedLocationId
          ?selection
        />,
      )
    })
  )

  let totalEvents = events->Array.length

  let onPrevious = pageInfo.startCursor->Option.map(startCursor => () =>
    setSearchParams(prevParams => {
      EventsListUtils.Filter.ByBefore(startCursor)
      ->EventsListUtils.Filter.updateParams(prevParams->Router.ImmSearchParams.fromSearchParams)
      ->Router.ImmSearchParams.toSearchParams
    }))

  let onNext = pageInfo.endCursor->Option.map(endCursor => () =>
    setSearchParams(prevParams => {
      EventsListUtils.Filter.ByAfter(endCursor)
      ->EventsListUtils.Filter.updateParams(prevParams->Router.ImmSearchParams.fromSearchParams)
      ->Router.ImmSearchParams.toSearchParams
    }))

  <WaitForMessages>
    {() => <>
      <EventsListView
        totalEvents
        buckets
        weekendBucketKey=bucketSetup.weekendBucketKey
        ?selectedDate
        onSelectDate={onSelectDate}
        onClearDate={onClearDate}
        eventDates={eventDates}
        locationFilter
        hasPrevious
        isLoadingPrevious
        ?onPrevious
        hasNext
        ?onNext
        onRefresh
      />
      {availabilityGate.modal}
      {selecting
        ? <ClubEventsMerge
            selected=selectedEvents
            onCancel=stopSelecting
            onMerged={(~eventId, ~count) => {
              stopSelecting()
              setLastMerge(_ => Some((eventId, count)))
              onRefresh()->ignore
            }}
          />
        : React.null}
      {switch (selecting, lastMerge) {
      | (false, Some((eventId, count))) =>
        <ClubEventsMerge.Undo
          key=eventId
          eventId
          count
          onClose={() => setLastMerge(_ => None)}
          onUndone={() => onRefresh()->ignore}
        />
      | _ => React.null
      }}
    </>}
  </WaitForMessages>
}
