%%raw("import { t, plural } from '@lingui/macro'")

module Fragment = %relay(`
  fragment PkEventsListFragment on Query
  @argumentDefinitions (
    after: { type: "String" }
    before: { type: "String" }
    first: { type: "Int", defaultValue: 20 }
    afterDate: { type: "Datetime" }
    filters: { type: "EventFilters" }
    location: { type: "LocationInput" }
    activitySlug: { type: "String", defaultValue: "pickleball" }
  )
  @refetchable(queryName: "PkEventsListRefetchQuery")
  {
    # The location the server scoped this list to (location arg → user.coords →
    # named default). The page-level location scope: it drives the location
    # filter's selection now and will scope the events connection later. region is
    # a symbolic named default (e.g. tokyo); coords is always present for display.
    resolvedLocation(location: $location) {
      coords {
        lat
        lng
      }
      region
    }
    ...UseProfileGate_query @arguments(activitySlug: $activitySlug)
    viewer {
      user {
        id
        ...PkEventRow_user
      }
      clubs(first: 100) {
        edges {
          node {
            id
          }
        }
      }
    }
    events(after: $after, first: $first, before: $before, filters: $filters, afterDate: $afterDate)
    @connection(key: "PkEventsListFragment_events") {
      edges {
        node {
          id
          startDate
          timezone
          location { id }
          shadow
          listed
          deleted
          club { id }
          maxRsvps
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
      pageInfo {
        hasNextPage
        hasPreviousPage
        endCursor
        startCursor
      }
    }
  }
`)

let defaultActivityId = "Activity_414afb54-03e9-11ef-bcea-2b738de6ea61"

let ts = Lingui.UtilString.t

// Count of main-list (non-waitlist) RSVPs — the number competing for spots.
let mainRsvpCount = (edge: PkEventsListFragment_graphql.Types.fragment_events_edges_node) =>
  edge.rsvps
  ->Option.flatMap(r => r.edges)
  ->Option.getOr([])
  ->Array.filterMap(e => e)
  ->Array.filterMap(e => e.node)
  ->Array.filter(n => n.listType == None || n.listType == Some(0))
  ->Array.length

// Uncapped events always have open spots.
let hasOpenSpots = (edge: PkEventsListFragment_graphql.Types.fragment_events_edges_node) =>
  switch edge.maxRsvps {
  | None => true
  | Some(max) => mainRsvpCount(edge) < max
  }

module Day = {
  open Lingui.Util
  @react.component
  let make = (
    ~label: string,
    ~dateDetails: string,
    ~date: Js.Date.t,
    ~events: array<PkEventsListFragment_graphql.Types.fragment_events_edges_node>,
    ~viewer: option<PkEventsListFragment_graphql.Types.fragment_viewer>,
    ~query: RescriptRelay.fragmentRefs<[> #UseProfileGate_query]>,
    ~onEventClick: option<string => unit>=?,
    ~onHoverLocation: option<option<string> => unit>=?,
    ~activityId: option<string>=?,
    ~availabilityData: PkEventsAvailabilityDay_query_graphql.Types.fragment,
    ~onAvailabilityRefetchNeeded: unit => unit,
    ~shouldHideEvent: option<
      (
        PkEventsListFragment_graphql.Types.fragment_events_edges_node,
        option<PkEventsListFragment_graphql.Types.fragment_viewer>,
      ) => bool,
    >=?,
    // Court-availability pseudo-events: the Discover and location lists opt in
    // (scoping — coordinate vs single location — is fixed by the page query's
    // PkEventsAvailabilityDay_query arguments).
    ~showInlineCourts: bool=false,
    ~requireProfile: (unit => unit) => unit=action => action(),
    // The availability row's collapsed trigger copy; None keeps its default
    // ("Play today"), so days other than today must name themselves.
    ~triggerLabel: option<string>=?,
    // A day that has passed ("Yesterday") shows its events under a plain
    // heading: no availability row to fill in.
    ~isPast: bool=false,
  ) => {
    let isoDate = {
      let y = date->Js.Date.getFullYear->Float.toInt->Int.toString
      let m = (date->Js.Date.getMonth->Float.toInt + 1)->Int.toString->String.padStart(2, "0")
      let d = date->Js.Date.getDate->Float.toInt->Int.toString->String.padStart(2, "0")
      y ++ "-" ++ m ++ "-" ++ d
    }
    let navigate = LangProvider.Router.useNavigate()
    let createHref = CreateEventLink.useHref()
    let (showShadow, setShowShadow) = React.useState(() => false)
    let {pathname} = Router.useLocation()
    let intl = ReactIntl.useIntl()

    let isLoggedIn = viewer->Option.flatMap(v => v.user)->Option.isSome

    let defaultHide = (
      edge: PkEventsListFragment_graphql.Types.fragment_events_edges_node,
      _viewer,
    ) => edge.shadow->Option.getOr(false)

    let hideCheck = shouldHideEvent->Option.getOr(defaultHide)

    let hiddenEvents = events->Array.filter(edge => hideCheck(edge, viewer))
    let totalHiddenCount = hiddenEvents->Array.length

    let visibleEvents = if showShadow {
      events
    } else {
      events->Array.filter(edge => !hideCheck(edge, viewer))
    }

    let getWaitlistCount = (edge: PkEventsListFragment_graphql.Types.fragment_events_edges_node) =>
      switch edge.maxRsvps {
      | None => 0
      | Some(max) => Js.Math.max_int(0, mainRsvpCount(edge) - max)
      }

    let hasHiddenPreview = totalHiddenCount > 0 && !showShadow
    let previewHiddenEvent = hiddenEvents->Belt.Array.get(0)

    // An event's local hour-of-day (in its own timezone), used to order it
    // among court openings in the experimental interleaved feed.
    let eventStartHour = (
      edge: PkEventsListFragment_graphql.Types.fragment_events_edges_node,
    ): float =>
      switch edge.startDate {
      | None => 0.0
      | Some(dt) =>
        let d = dt->Util.Datetime.toDate
        let tz = edge.timezone->Option.getOr("Asia/Tokyo")
        let opts = ReactIntl.dateTimeFormatOptions(
          ~hour=#"2-digit",
          ~minute=#"2-digit",
          ~hour12=false,
          ~timeZone=tz,
          (),
        )
        let parts = intl->ReactIntl.Intl.formatDateWithOptionsToParts(d, opts)
        let getVal = ty =>
          parts
          ->Array.find(p => p.ReactIntl.type_ === ty)
          ->Option.map(p => p.ReactIntl.value)
          ->Option.getOr("0")
        let h = getVal("hour")->Int.fromString->Option.getOr(0)->Float.fromInt
        let m = getVal("minute")->Int.fromString->Option.getOr(0)->Float.fromInt
        h +. m /. 60.0
      }

    // Pre-build each visible event as a feed item so the interleaved feed (and
    // the plain fallback) can render it with the correct last-in-group flag.
    let eventItems = visibleEvents->Array.map(edge => {
      let waitlistCount = getWaitlistCount(edge)
      let r: PkEventsDayFeed.feedEvent = {
        startHour: eventStartHour(edge),
        key: edge.id,
        render: isLast =>
          <PkEventRow
            key=edge.id
            event=edge.fragmentRefs
            user={viewer->Option.flatMap(v => v.user->Option.map(u => u.fragmentRefs))}
            isLastInGroup=isLast
            waitlistCount
            query
            ?onEventClick
            ?onHoverLocation
          />,
      }
      r
    })

    let renderEventsOnly = () =>
      eventItems
      ->Array.mapWithIndex((e, idx) =>
        e.render(idx == eventItems->Array.length - 1 && !hasHiddenPreview)
      )
      ->React.array

    <WaitForMessages>
      {() => {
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
          {isPast
            ? renderHeader(React.null)
            : <PkEventsAvailabilityDay
            data=availabilityData
            localDate=isoDate
            dateGroup=label
            activityId={activityId->Option.getOr(defaultActivityId)}
            onRefetchNeeded=onAvailabilityRefetchNeeded
            isLoggedIn
            onCreateEvent={intent =>
              navigate(
                createHref([
                  ("date", isoDate),
                  ("startHour", intent.start->Float.toString),
                  ("endHour", intent.end->Float.toString),
                ]),
                None,
              )}
            renderHeader
            requireProfile
            ?triggerLabel
          />}
          {if !showInlineCourts {
            // Inline court availabilities are experimental (testing only) and
            // hidden for now — see `showInlineCourts`.
            renderEventsOnly()
          } else {
            // Experimental: court openings interleaved among the event rows,
            // from the same root-query fragment data as the availability row.
            <PkEventsDayFeed
              data=availabilityData
              localDate=isoDate
              activityId={activityId->Option.getOr(defaultActivityId)}
              events=eventItems
              hasHiddenPreview
              onRefetchNeeded=onAvailabilityRefetchNeeded
              requireProfile
            />
          }}
          {hasHiddenPreview
            ? previewHiddenEvent
              ->Option.map(edge => {
                let waitlistCount = getWaitlistCount(edge)
                <div
                  className="relative h-[68px] overflow-hidden border-b border-gray-100 dark:border-[#2a2b30]">
                  <div className="pointer-events-none">
                    <PkEventRow
                      key={edge.id ++ "-hidden-preview"}
                      event=edge.fragmentRefs
                      user={viewer->Option.flatMap(v => v.user->Option.map(u => u.fragmentRefs))}
                      isLastInGroup=true
                      waitlistCount
                      query
                      ?onEventClick
                      ?onHoverLocation
                      dimmed=true
                    />
                  </div>
                  <div
                    className="absolute inset-0 bg-gradient-to-b from-transparent via-white/75 to-white dark:via-[#222326]/80 dark:to-[#222326]"
                  />
                  <div className="absolute inset-0 flex items-end justify-center pb-2">
                    <button
                      className="px-3 py-1 rounded-full text-xs font-mono border border-gray-300 dark:border-[#3a3b40] bg-white/90 dark:bg-[#222326]/90 text-gray-700 dark:text-gray-200 hover:text-black dark:hover:text-white transition-colors"
                      onClick={_ => setShowShadow(_ => true)}>
                      {t`Show ${totalHiddenCount->Int.toString} more`}
                    </button>
                  </div>
                </div>
              })
              ->Option.getOr(React.null)
            : React.null}
        </>
      }}
    </WaitForMessages>
  }
}

@react.component
let make = (
  ~events,
  ~onHoverLocation: option<option<string> => unit>=?,
  ~selectedLocationId: option<string>=?,
  ~activityId: option<string>=?,
  ~shouldHideEvent: option<
    (
      PkEventsListFragment_graphql.Types.fragment_events_edges_node,
      option<PkEventsListFragment_graphql.Types.fragment_viewer>,
    ) => bool,
  >=?,
  // Discover and location lists opt in to the court-availability pseudo-events;
  // their scoping (coordinate vs single location) is set by the page query's
  // PkEventsAvailabilityDay_query arguments. User/club lists leave it off.
  ~showInlineCourts: bool=false,
  // The coordinate-scoped Discover lists opt in to the location filter bar (pick
  // Tokyo / near-me → scopes availability via the `coords` URL param). Single-
  // location and user/club lists leave it off.
  ~showLocationFilter: bool=false,
) => {
  let {data, hasNext, isLoadingNext: _, isLoadingPrevious, refetch} = Fragment.usePagination(events)
  // Availability/court data rides in the same root page query (the server
  // scopes it by the viewer's stored coords — no geolocation wait). The single
  // fragment read is shared by every Day bucket below.
  let (availabilityData, availabilityRefetch) = PkEventsAvailabilityDay.Fragment.useRefetchable(
    events,
  )
  // Sharing availability asks for more of a profile than joining does, so this
  // gate is separate from the per-row join gates.
  let availabilityGate = UseProfileGate.use(
    ~query=data.fragmentRefs,
    ~context=ProfileModal.Availability,
  )
  let viewer = data.viewer

  let (searchParams, setSearchParams) = Router.useSearchParamsFunc()

  // Event-filter toolbar state (Discover only — rides with showLocationFilter).
  // Both filters live in URL params, like the location scope. `openSpots` is a
  // pure client-side filter over the loaded page of events (toggling it
  // re-runs the loader, but the variables don't change, so Relay serves the
  // store); `level` is applied server-side (see below).
  let showOpenOnly =
    searchParams
    ->Router.ImmSearchParams.fromSearchParams
    ->Router.ImmSearchParams.get("openSpots")
    ->Option.map(v => v == "true")
    ->Option.getOr(false)
  let allEvents = data.events->Fragment.getConnectionNodes
  let events = showOpenOnly ? allEvents->Array.filter(hasOpenSpots) : allEvents
  let pageInfo = data.events.pageInfo
  let hasPrevious = pageInfo.hasPreviousPage

  let ctx = DrawerContext.use()

  let selectedDate =
    searchParams->Router.ImmSearchParams.fromSearchParams->EventsListUtils.Filter.selectedDate

  // Server-side level filter. The toolbar select reads/writes the `level` URL
  // param (a DUPR-scale value); the route loaders pass it as
  // EventFilters.level, which the server matches against the event's level
  // tag ("3.5+" etc.), so changing it re-runs the loader — same flow as the
  // location param.
  let minimumLevel =
    searchParams
    ->Router.ImmSearchParams.fromSearchParams
    ->Router.ImmSearchParams.get("level")
    ->Option.flatMap(Float.fromString)

  let onMinimumLevelChange = (value: option<float>) =>
    setSearchParams(prevParams => {
      switch value {
      | Some(v) => prevParams->Router.SearchParams.set("level", v->Js.Float.toString)
      | None => prevParams->Router.SearchParams.delete("level")
      }
      prevParams
    })

  // The param is only ever present as "true" — toggling off removes it so the
  // default URL stays clean.
  let onShowOpenOnlyChange = (value: bool) =>
    setSearchParams(prevParams => {
      if value {
        prevParams->Router.SearchParams.set("openSpots", "true")
      } else {
        prevParams->Router.SearchParams.delete("openSpots")
      }
      prevParams
    })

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

  // Days are the region's (the zone the IntlProvider prints dates in), so a
  // bucket's weekday and its date agree whatever zone the browser is in.
  let {timezone} = React.useContext(LangProvider.LocaleContext.context)
  let bucketSetup = EventsListUtils.makeBucketSetup(~timeZone=timezone)
  let intl = ReactIntl.useIntl()

  // StoreAndNetwork: the refetch reuses the original variables, so the store
  // already renders (stale) data while the network response brings in nodes
  // Relay can't add to linked arrays itself (new/deleted availability days).
  let onAvailabilityRefetchNeeded = () =>
    availabilityRefetch(
      ~variables=PkEventsAvailabilityDay.Fragment.makeRefetchVariables(),
      ~fetchPolicy=RescriptRelay.StoreAndNetwork,
    )->RescriptRelay.Disposable.ignore

  let formatDate = (date: Js.Date.t): string =>
    intl->ReactIntl.Intl.formatDateWithOptions(
      date,
      ReactIntl.dateTimeFormatOptions(~month=#short, ~day=#numeric, ()),
    )

  // (heading, date details, date, availability trigger copy). The trigger
  // copy is None for today, which keeps the row's default ("Play today").
  let getBucketMeta = (key: string): (string, string, Js.Date.t, option<string>) =>
    switch key {
    | "today" => (
        ts`Today`,
        formatDate(bucketSetup.dateFromOffset(0.)),
        bucketSetup.dateFromOffset(0.),
        None,
      )
    | "tomorrow" => (
        ts`Tomorrow`,
        formatDate(bucketSetup.dateFromOffset(1.)),
        bucketSetup.dateFromOffset(1.),
        Some(ts`Play tomorrow`),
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
      let label = if n == -1 {
        ts`Yesterday`
      } else if isNextWeek {
        ts`Next ${dayName}`
      } else {
        dayName
      }
      let triggerLabel = isNextWeek ? ts`Play next ${dayName}` : ts`Play ${dayName}`
      (label, formatDate(date), date, Some(triggerLabel))
    }

  let bucketEventsDict = EventsListUtils.bucketEvents(
    ~setup=bucketSetup,
    ~getStartDate={
      (e: PkEventsListFragment_graphql.Types.fragment_events_edges_node) => e.startDate
    },
    ~filterByDate=None,
    events,
  )

  let buckets = EventsListUtils.sortBucketKeys(
    bucketEventsDict->Js.Dict.keys,
  )->Array.filterMap(key =>
    bucketEventsDict
    ->Js.Dict.get(key)
    ->Option.flatMap(bucketEvents => {
      let filteredEvents = switch selectedLocationId {
      | Some(selId) =>
        bucketEvents->Array.filter(
          e =>
            e.location
            ->Option.flatMap(l => Some(l.id))
            ->Option.map(lid => lid == selId)
            ->Option.getOr(false),
        )
      | None => bucketEvents
      }
      if filteredEvents->Array.length == 0 {
        None
      } else {
        let (label, dateDetails, date, triggerLabel) = getBucketMeta(key)
        Some((
          key,
          <Day
            label
            dateDetails
            date
            events=filteredEvents
            viewer
            query=data.fragmentRefs
            onEventClick={id => ctx.openDrawer(<PkEventDrawer eventId=id />, "/events/" ++ id)}
            ?onHoverLocation
            ?activityId
            availabilityData
            onAvailabilityRefetchNeeded
            ?shouldHideEvent
            showInlineCourts
            requireProfile={availabilityGate.require}
            ?triggerLabel
            isPast={key->Int.fromString->Option.mapOr(false, n => n < 0)}
          />,
        ))
      }
    })
  )

  let totalEvents = events->Array.length

  let eventDates =
    events->Array.filterMap(e => e.startDate->Option.map(d => d->Util.Datetime.toDate))

  let onPrevious = pageInfo.startCursor->Option.map(startCursor => () =>
    setSearchParams(prevParams => {
      EventsListUtils.Filter.ByBefore(startCursor)
      ->EventsListUtils.Filter.updateParams(prevParams->Router.ImmSearchParams.fromSearchParams)
      ->Router.ImmSearchParams.toSearchParams
    }))

  let onRefresh = () => {
    Js.Promise.make((~resolve, ~reject as _) => {
      let _ = refetch(
        ~variables=Fragment.makeRefetchVariables(),
        ~fetchPolicy=RescriptRelay.NetworkOnly,
        ~onComplete=_err => resolve(),
      )
    })
  }

  let onNext = pageInfo.endCursor->Option.map(endCursor => () =>
    setSearchParams(prevParams => {
      EventsListUtils.Filter.ByAfter(endCursor)
      ->EventsListUtils.Filter.updateParams(prevParams->Router.ImmSearchParams.fromSearchParams)
      ->Router.ImmSearchParams.toSearchParams
    }))

  // Coordinate-scoped Discover lists show the location filter bar. Picking a
  // location writes the `coords` URL param (re-runs the loader → re-scopes
  // availability) and, for logged-in viewers, persists it as their home coords.
  let isLoggedIn = viewer->Option.flatMap(v => v.user)->Option.isSome
  let resolved = data.resolvedLocation
  let resolvedCoords: UseUserLocation.coords = {
    lat: resolved.coords.lat,
    lng: resolved.coords.lng,
  }
  let locationFilter =
    showLocationFilter
      ? Some(
          <LocationFilterControl
            isLoggedIn
            resolvedCoords
            resolvedRegion=resolved.region
            eventFilters={
              EventFiltersToolbar.showOpenOnly,
              onShowOpenOnlyChange,
              minimumLevel,
              onMinimumLevelChange,
            }
          />,
        )
      : None

  <>
    <EventsListView
      totalEvents
      buckets
      weekendBucketKey=bucketSetup.weekendBucketKey
      ?selectedDate
      onSelectDate={onSelectDate}
      onClearDate={onClearDate}
      eventDates={eventDates}
      ?locationFilter
      hasPrevious
      isLoadingPrevious
      ?onPrevious
      hasNext
      ?onNext
      onRefresh={onRefresh}
    />
    {availabilityGate.modal}
  </>
}
