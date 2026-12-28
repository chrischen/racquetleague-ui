%%raw("import { t, plural } from '@lingui/macro'")

let ts = Lingui.UtilString.t

type userDayInterval = AvailabilityUserRow.userDayInterval
type userDayUser = AvailabilityUserRow.userDayUser
type userDay = AvailabilityUserRow.userDay

module Fragment = %relay(`
  fragment PlayIntentRow_availabilityDay on AvailabilityDay {
    id
    localDate
    intervals {
      startHour
      endHour
    }
  }
`)

// TODO: replace with real activity ID lookup
let defaultActivityId = "Activity_414afb54-03e9-11ef-bcea-2b738de6ea61"

@react.component
let make = (
  ~localDate: string,
  ~dateGroup: string,
  ~availabilityDay: option<RescriptRelay.fragmentRefs<[> #PlayIntentRow_availabilityDay]>>=?,
  ~interestedCount: int=0,
  ~activityId: option<string>=?,
  ~clubId: option<string>=?,
  ~userDays: array<userDay>,
  ~courtAvailability: array<TimeWindow.courtAvailability>=[],
  ~events: array<TimeWindowPicker.existingEvent>=[],
  ~onAvailabilityCommitted: option<userDay> => unit,
  ~onChange: array<TimeWindow.playIntent> => unit,
  // "Host event": receives the single drafted window so the caller can preset
  // (or directly create) the event at that time.
  ~onCreateEvent: option<TimeWindow.playIntent => unit>=?,
  ~onRegisterOpenEditor: option<(unit => unit) => unit>=?,
  ~renderHeader: option<React.element => React.element>=?,
  // The collapsed header trigger's copy and icon; hosts such as a club's
  // schedule name the day ("Add to wednesday") instead of "Pick time".
  ~triggerLabel: option<string>=?,
  ~triggerIcon: option<React.element>=?,
  // Scopes the picker's demand heatmap to a club's members.
  ~clubSlug: option<string>=?,
  // Extra controls a host renders above the editor's actions, e.g. a location
  // club's level picker for the event "Host event" creates.
  ~hostOptions: option<React.element>=?,
  ~isLoggedIn: bool=false,
  // Runs the editor-opening action once the viewer's profile is complete
  // enough to share availability. Defaults to pass-through for hosts that
  // don't gate.
  ~requireProfile: (unit => unit) => unit=action => action(),
) => {
  let (commitSetAvailability, _isMutating) = UseSetAvailabilityDay.use()
  let resolvedActivityId = activityId->Option.orElse(Some(defaultActivityId))

  let fragmentData = Fragment.useOpt(availabilityDay)
  let intents: array<TimeWindow.playIntent> =
    fragmentData
    ->Option.map(d =>
      d.intervals->Array.mapWithIndex((interval, i): TimeWindow.playIntent => {
        id: i,
        start: interval.startHour->Float.fromInt,
        end: interval.endHour->Float.fromInt,
      })
    )
    ->Option.getOr([])

  // Show only players whose availability overlaps the viewer's own time windows
  // (mirrors court-availability overlap filtering). With no windows set, show
  // everyone.
  let userDays = if intents->Array.length == 0 {
    userDays
  } else {
    userDays->Array.filter(ud =>
      ud.intervals->Array.some(iv =>
        intents->Array.some(w =>
          iv.startHour->Float.fromInt < w.end && iv.endHour->Float.fromInt > w.start
        )
      )
    )
  }

  // Compute per-hour counts from all user intervals
  let hourCounts: array<TimeWindowPicker.hourCount> = Belt.Array.makeBy(
    TimeWindowPicker.hourMax - TimeWindowPicker.hourMin,
    i => {
      let hour = TimeWindowPicker.hourMin + i
      let count = userDays->Array.reduce(0, (acc, ud) => {
        let hasHour = ud.intervals->Array.some(iv => iv.startHour <= hour && hour < iv.endHour)
        if hasHour {
          acc + 1
        } else {
          acc
        }
      })
      {TimeWindowPicker.hour, count}
    },
  )

  let maxCount = hourCounts->Array.reduce(0, (acc, hc) => Js.Math.max_int(acc, hc.count))
  let hasAnyDemand = maxCount > 0
  let demandCount = if interestedCount > 0 {
    interestedCount
  } else {
    userDays->Array.length
  }

  // Find the longest contiguous run of hours at max count
  let peak = {
    if maxCount == 0 {
      None
    } else {
      let baseHour = TimeWindowPicker.hourMin
      let totalHours = TimeWindowPicker.hourMax - baseHour
      let getCount = (hour: int) =>
        hourCounts
        ->Array.find(hc => hc.hour == hour)
        ->Option.map(hc => hc.count)
        ->Option.getOr(0)
      let bestStart = ref(-1)
      let bestLen = ref(0)
      let curStart = ref(-1)
      let curLen = ref(0)
      for i in 0 to totalHours - 1 {
        let hour = baseHour + i
        if getCount(hour) == maxCount {
          if curStart.contents == -1 {
            curStart := hour
          }
          curLen := curLen.contents + 1
          if curLen.contents > bestLen.contents {
            bestLen := curLen.contents
            bestStart := curStart.contents
          }
        } else {
          curStart := -1
          curLen := 0
        }
      }
      if bestStart.contents == -1 {
        None
      } else {
        Some((bestStart.contents, bestStart.contents + bestLen.contents))
      }
    }
  }

  let (editing, setEditing) = React.useState(() => false)
  let (draft, setDraft) = React.useState(() => intents)
  let (demandListOpen, setDemandListOpen) = React.useState(() => false)

  let isActive = intents->Array.length > 0
  let dayWord = dateGroup->String.toLowerCase

  let intl = ReactIntl.useIntl()
  let {pathname} = Router.useLocation()
  let navigate = LangProvider.Router.useNavigate()
  let formatHour = (h: int): string =>
    intl->ReactIntl.Intl.formatTimeWithOptions(
      Js.Date.utcWithYMDHM(~year=2000., ~month=0., ~date=1., ~hours=h->Float.fromInt, ~minutes=0., ())->Js.Date.fromFloat,
      ReactIntl.dateTimeFormatOptions(~hour=#numeric, ~timeZone="UTC", ()),
    )

  let openEditor = () => {
    setDraft(_ =>
      if intents->Array.length > 0 {
        intents
      } else {
        [TimeWindowPicker.defaultIntent()]
      }
    )
    setEditing(_ => true)
  }

  let openEditorRef = React.useRef(openEditor)
  openEditorRef.current = openEditor

  React.useEffect0(() => {
    switch onRegisterOpenEditor {
    | None => ()
    | Some(fn) => fn(() => openEditorRef.current())
    }
    None
  })

  let commitAvailability = (newIntents: array<TimeWindow.playIntent>) => {
    let _ = commitSetAvailability(
      ~localDate,
      ~activityId=resolvedActivityId->Option.getOr(defaultActivityId),
      ~intervals=UseSetAvailabilityDay.intervalsOfIntents(newIntents),
      ~onCompleted=(res, _err) => {
        let updatedDay = res.setAvailabilityDay.day->Option.map((d): userDay => {
          id: d.id,
          localDate: d.localDate,
          user: d.user->Option.map(
            (u): userDayUser => {
              id: u.id,
              lineUsername: u.lineUsername,
              picture: u.picture,
            },
          ),
          intervals: d.intervals->Array.map(
            (iv): userDayInterval => {
              startHour: iv.startHour,
              endHour: iv.endHour,
            },
          ),
        })
        onAvailabilityCommitted(updatedDay)
      },
    )
    onChange(newIntents)
  }

  let commit = () => {
    commitAvailability(draft)
    setEditing(_ => false)
  }

  let sortedIntents =
    intents->Array.toSorted((a: TimeWindow.playIntent, b: TimeWindow.playIntent) =>
      a.start -. b.start
    )

  let presets: array<TimeWindowPicker.preset> = [
    {id: "anytime", label: ts`Anytime`, start: 7.0, end: 23.0},
    {id: "morning", label: ts`Morning`, start: 7.0, end: 12.0},
    {id: "afternoon", label: ts`Afternoon`, start: 13.0, end: 16.0},
    {id: "evening", label: ts`Evening`, start: 19.0, end: 22.0},
  ]

  // The day header's control: a "Pick time" link, violet when other players
  // want to play that day; once the viewer has saved times, change and remove.
  let compactTrigger = if isActive {
    <div className="flex flex-shrink-0 items-center gap-1">
      <button
        type_="button"
        onClick={_ => requireProfile(openEditor)}
        className="p-1 text-gray-500 hover:text-gray-900 dark:text-gray-400 dark:hover:text-white"
        title={ts`Change times`}
        ariaLabel={ts`Change times`}>
        <Lucide.Pencil size=12 />
      </button>
      <button
        type_="button"
        onClick={_ => commitAvailability([])}
        className="p-1 text-gray-400 hover:text-red-600 dark:text-gray-500 dark:hover:text-red-400"
        title={ts`Remove all`}
        ariaLabel={ts`Remove all`}>
        <Lucide.X size=14 />
      </button>
    </div>
  } else {
    <button
      type_="button"
      onClick={_ =>
        if isLoggedIn {
          requireProfile(openEditor)
        } else {
          navigate("/oauth-login?return=" ++ pathname, None)
        }}
      className={`flex flex-shrink-0 items-center gap-1 text-xs font-semibold transition-colors ${demandCount > 0
          ? "text-violet-600 hover:text-violet-800 dark:text-violet-400 dark:hover:text-violet-300"
          : "text-gray-500 hover:text-[#65a30d] dark:text-gray-400 dark:hover:text-[#bdf25d]"}`}>
      {triggerIcon->Option.getOr(<Lucide.Plus size=12 />)}
      <span> {triggerLabel->Option.getOr(ts`Pick time`)->React.string} </span>
    </button>
  }

  // Keep players, the user's availability, and court inventory in one compact
  // discovery row so court-only days still surface useful planning context.
  // Courts qualify only when a contiguous opening covers a full user window;
  // count distinct courts, not openings.
  let courtsForSavedWindows = TimeWindow.filterCourtAvailabilityByFullWindow(
    courtAvailability,
    intents,
  )
  let courtsForDraftWindows = TimeWindow.filterCourtAvailabilityByFullWindow(
    courtAvailability,
    draft,
  )
  let availableCourtCount =
    (isActive ? courtsForSavedWindows : courtAvailability)
    ->Array.map(c => c.id)
    ->Belt.Set.String.fromArray
    ->Belt.Set.String.size
  let showDemandRow =
    hasAnyDemand || events->Array.length > 0 || isActive || availableCourtCount > 0

  // Compact one-line summary of what's on this day's timeline: the user's saved
  // windows (or a prompt), then color-keyed dot counts for events (amber),
  // players (violet) and courts (cyan) — the same palette as the picker's
  // russian-doll layers. The whole row opens the editor (gated on login).
  let demandRow =
    if showDemandRow {
      <button
        type_="button"
        onClick={_ =>
          if isLoggedIn {
            requireProfile(openEditor)
          } else {
            navigate("/oauth-login?return=" ++ pathname, None)
          }}
        ariaLabel={ts`Open the ${dayWord} timeline to edit your availability`}
        // Under a day header the row is a full-width tinted strip, like the
        // day's rows below it.
        className={renderHeader->Option.isSome
          ? "group/timeline flex w-full flex-wrap items-center gap-x-2 gap-y-1 border-b border-gray-200 bg-gray-50/50 px-4 py-2.5 text-left text-[11px] text-gray-500 transition-colors hover:bg-gray-100/70 focus:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-[#94c93a] md:px-6 dark:border-[#34353a] dark:bg-[#202125] dark:text-gray-400 dark:hover:bg-[#26272b]"
          : "group/timeline flex w-full flex-wrap items-center gap-x-2 gap-y-1 px-4 pb-3 text-left text-[10px] text-gray-500 md:px-6 dark:text-gray-400"}>
        {isActive
          ? <span
              className="inline-flex items-center gap-1 font-mono font-semibold text-[#4d6f12] dark:text-[#bdf25d]">
              <Lucide.Check size=10 strokeWidth=2.5 />
              {sortedIntents
              ->Array.map(w =>
                formatHour(w.start->Float.toInt) ++ "–" ++ formatHour(w.end->Float.toInt)
              )
              ->Array.join(", ")
              ->React.string}
            </span>
          : <span
              className="font-semibold text-gray-600 transition-colors group-hover/timeline:text-[#4d6f12] dark:text-gray-300 dark:group-hover/timeline:text-[#bdf25d]">
              {(ts`Set your time`)->React.string}
            </span>}
        {events->Array.length > 0
          ? <span className="inline-flex items-center gap-1">
              <span className="h-1.5 w-1.5 rounded-full bg-amber-400" />
              {Lingui.UtilString.plural(
                events->Array.length,
                {
                  one: ts`${events->Array.length->Int.toString} event`,
                  other: ts`${events->Array.length->Int.toString} events`,
                },
              )->React.string}
            </span>
          : React.null}
        {demandCount > 0
          ? <span className="inline-flex items-center gap-1">
              <span className="h-1.5 w-1.5 rounded-full bg-violet-500" />
              {Lingui.UtilString.plural(
                demandCount,
                {
                  one: ts`${demandCount->Int.toString} player`,
                  other: ts`${demandCount->Int.toString} players`,
                },
              )->React.string}
            </span>
          : React.null}
        {availableCourtCount > 0
          ? <span className="inline-flex items-center gap-1">
              <span className="h-1.5 w-1.5 rounded-full bg-cyan-500" />
              {Lingui.UtilString.plural(
                availableCourtCount,
                {
                  one: ts`${availableCourtCount->Int.toString} court`,
                  other: ts`${availableCourtCount->Int.toString} courts`,
                },
              )->React.string}
            </span>
          : React.null}
      </button>
    } else {
      React.null
    }

  // Players who want to play this day by waiting in a venue's play queue:
  // joining that queue is how to play with them, and it makes the event. One
  // line per venue, most players first.
  let queuePrompt = {
    let venues =
      userDays
      ->Array.filterMap(ud => ud.queueVenue)
      ->Array.reduce([], (seen: array<(AvailabilityUserRow.userDayVenue, int)>, venue) =>
        seen->Array.some(((v, _)) => v.id == venue.id)
          ? seen->Array.map(((v, n)) => v.id == venue.id ? (v, n + 1) : (v, n))
          : Array.concat(seen, [(venue, 1)])
      )
      ->Array.toSorted(((_, a), (_, b)) => Int.compare(b, a))
      ->Array.slice(~start=0, ~end=3)
    let className =
      (renderHeader->Option.isSome
        ? "border-b border-gray-200 bg-violet-50/60 px-4 py-2 md:px-6 dark:border-[#34353a] dark:bg-violet-900/10"
        : "px-4 pb-2 md:px-6") ++ " flex flex-wrap items-center gap-x-2 gap-y-1 text-[11px] text-gray-600 dark:text-gray-300"
    venues
    ->Array.map(((venue, count)) => {
      let name = venue.name->Option.getOr(ts`Court`)
      let join =
        <span
          className="inline-flex items-center gap-0.5 font-semibold text-violet-700 group-hover/queue:underline dark:text-violet-300">
          {(ts`Join the queue`)->React.string}
          <Lucide.ChevronRight size=11 />
        </span>
      let body = <>
        <span className="h-1.5 w-1.5 rounded-full bg-violet-500" />
        <span>
          {Lingui.UtilString.plural(
            count,
            {
              one: ts`${count->Int.toString} player is in the play queue at ${name}`,
              other: ts`${count->Int.toString} players are in the play queue at ${name}`,
            },
          )->React.string}
        </span>
        {join}
      </>
      // On the venue's own page the queue is the card above.
      pathname->String.endsWith("/locations/" ++ venue.id)
        ? <a key=venue.id href="#play-queue" className={"group/queue " ++ className}> {body} </a>
        : <LangProvider.Router.Link
            key=venue.id to={"/locations/" ++ venue.id ++ "#play-queue"} className={"group/queue " ++ className}>
            {body}
          </LangProvider.Router.Link>
    })
    ->React.array
  }

  let editorBlock =
    <FramerMotion.DivCss
      initial={{opacity: 0.0, height: "0"}}
      animate={{opacity: 1.0, height: "auto"}}
      exit={{opacity: 0.0, height: "0"}}
      // Under a day header the editor opens full width in the strip's place;
      // on its own it is an inset card.
      className={renderHeader->Option.isSome
        ? "overflow-hidden border-b border-gray-200 bg-gray-50/50 dark:border-[#34353a] dark:bg-[#202125]"
        : "overflow-hidden mx-4 md:mx-6 my-2 rounded-lg border border-gray-200 bg-white dark:border-[#3a3b40] dark:bg-[#1e1f23]"}>
      <div className={renderHeader->Option.isSome ? "px-4 py-4 md:px-6" : "px-3 py-2.5"}>
        <div className="flex items-center justify-between mb-2">
          <span
            className="text-[11px] font-mono tracking-wider uppercase text-gray-600 dark:text-gray-300">
            {(ts`When can you play ${dayWord}?`)->React.string}
          </span>
          <button
            onClick={_ => setEditing(_ => false)}
            className="text-gray-400 hover:text-gray-700 dark:hover:text-gray-200"
            title={ts`Cancel`}>
            <Lucide.X size=14 />
          </button>
        </div>
        <div className="flex flex-wrap gap-1.5 mb-2.5">
          {presets
          ->Array.map(p => {
            let active = TimeWindowPicker.matchPreset(draft) === Some(p.id)
            <button
              key={p.id}
              onClick={_ =>
                setDraft(_ => [{id: TimeWindowPicker.wid(), start: p.start, end: p.end}])}
              className={`inline-flex items-baseline gap-1.5 px-2.5 py-1 text-xs font-medium rounded-md border transition-colors ${active
                  ? "bg-[#bdf25d] border-[#a3d949] text-black"
                  : "bg-white dark:bg-[#1e1f23] border-gray-200 dark:border-[#3a3b40] text-gray-700 dark:text-gray-200 hover:border-[#a3d949] hover:text-black dark:hover:text-white"}`}>
              <span> {p.label->React.string} </span>
              <span className="font-mono text-[10px] opacity-70">
                {(formatHour(p.start->Float.toInt) ++ "–" ++ formatHour(p.end->Float.toInt))
                  ->React.string}
              </span>
            </button>
          })
          ->React.array}
        </div>
        <React.Suspense
          fallback={<TimeWindowPicker
            intents=draft
            onChange={intents => setDraft(_ => intents)}
            courtAvailability
            existingEvents=events
          />}>
          <TimePickerWithHeatmap
            localDate
            draft
            onChange={intents => setDraft(_ => intents)}
            activityId=?resolvedActivityId
            ?clubId
            ?clubSlug
            courtAvailability
            existingEvents=events
          />
        </React.Suspense>
        {draft->Array.length > 0
          ? <div className="mt-2 flex flex-wrap gap-1.5">
              {draft
              ->Array.toSorted((a: TimeWindow.playIntent, b: TimeWindow.playIntent) =>
                a.start -. b.start
              )
              ->Array.map(w =>
                <TimeRangeChip key={w.id->Int.toString} startHour=w.start endHour={w.end} />
              )
              ->React.array}
            </div>
          : React.null}
        // Court-first summary: only courts whose contiguous opening covers a
        // complete drafted window.
        {draft->Array.length > 0
          ? courtsForDraftWindows->Array.length > 0
              ? <div className="mt-2">
                  <CourtAvailabilityGroups
                    title={ts`Courts covering your complete time`}
                    courtAvailability=courtsForDraftWindows
                    createEvent={CourtOpeningCard.localDate: localDate, activityId: ?resolvedActivityId}
                  />
                </div>
              : <p className="mt-2 text-[10px] text-gray-500 dark:text-gray-400">
                  {(ts`No court is currently available for an entire selected window.`)
                    ->React.string}
                </p>
          : React.null}
        {userDays->Array.length > 0
          ? <div className="mt-2">
              <button
                onClick={_ => setDemandListOpen(v => !v)}
                className="w-full flex items-center justify-between gap-2 text-[11px] text-violet-700 dark:text-violet-300 hover:text-violet-900 dark:hover:text-violet-200 transition-colors">
                <span className="inline-flex items-center gap-1.5 font-medium">
                  <Lucide.Users size=11 />
                  {(Lingui.UtilString.plural(
                    userDays->Array.length,
                    {
                      one: ts`${userDays->Array.length->Int.toString} person`,
                      other: ts`${userDays->Array.length->Int.toString} people`,
                    },
                  ) ++
                  peak
                  ->Option.map(((s, e)) => " " ++ ts`· peak ${formatHour(s)}–${formatHour(e)}`)
                  ->Option.getOr(""))->React.string}
                </span>
                <Lucide.ChevronDown
                  size=13 className={`transition-transform ${demandListOpen ? "rotate-180" : ""}`}
                />
              </button>
              <AvailabilityDemandList userDays open_=demandListOpen innerClassName="space-y-1.5 mt-2" />
            </div>
          : React.null}
        {hostOptions
        ->Option.map(options => <div className="mt-3"> {options} </div>)
        ->Option.getOr(React.null)}
        <div className="mt-3">
          <div className="flex items-center justify-between gap-2 flex-wrap">
            {isActive
              ? <button
                  onClick={_ => {
                    commitAvailability([])
                    setDraft(_ => [])
                    setEditing(_ => false)
                  }}
                  className="px-2.5 py-1 text-xs font-medium rounded-md text-gray-600 dark:text-gray-300 hover:text-red-600 dark:hover:text-red-400 hover:bg-red-50 dark:hover:bg-red-900/20 transition-colors">
                  {(ts`Remove all`)->React.string}
                </button>
              : <span />}
            <div className="flex items-center gap-1.5">
              {onCreateEvent
              ->Option.map(cb =>
                <button
                  onClick={_ =>
                    switch draft {
                    | [window] =>
                      setEditing(_ => false)
                      cb(window)
                    | _ => ()
                    }}
                  disabled={draft->Array.length !== 1}
                  title={if draft->Array.length !== 1 {
                    ts`Pick one time window to host an event`
                  } else {
                    ts`Host an event at this time`
                  }}
                  className="inline-flex items-center gap-1 px-3 py-1 text-xs font-semibold rounded-md border border-gray-300 dark:border-[#3a3b40] text-gray-800 dark:text-gray-200 hover:border-gray-400 dark:hover:border-gray-500 hover:bg-white dark:hover:bg-[#2a2b30] transition-colors disabled:opacity-40 disabled:cursor-not-allowed">
                  <Lucide.Plus size=12 strokeWidth=2.5 />
                  {(ts`Host event`)->React.string}
                </button>
              )
              ->Option.getOr(React.null)}
              <button
                onClick={_ => commit()}
                disabled={draft->Array.length === 0}
                className="inline-flex items-center gap-1 px-3 py-1 text-xs font-semibold rounded-md bg-[#bdf25d] hover:bg-[#aee050] text-black transition-colors disabled:opacity-50 disabled:cursor-not-allowed">
                <Lucide.Check size=12 strokeWidth=2.5 />
                {(ts`Mark available`)->React.string}
              </button>
            </div>
          </div>
        </div>
      </div>
    </FramerMotion.DivCss>

  let activeBlock =
    <div
      className="mx-4 md:mx-6 my-2 rounded-lg border border-[#bdf25d]/70 dark:border-[#bdf25d]/40 bg-[#bdf25d]/15 dark:bg-[#bdf25d]/10 overflow-hidden">
      <div className="px-3 py-2 flex items-center gap-2.5">
        <div
          className="w-6 h-6 rounded-full bg-[#bdf25d] flex items-center justify-center flex-shrink-0">
          <Lucide.Sparkles size=12 strokeWidth=2.5 className="text-black" />
        </div>
        <div className="flex-1 min-w-0">
          <div className="text-sm text-gray-900 dark:text-gray-100 font-medium leading-tight">
            {(ts`You want to play ${dayWord}`)->React.string}
          </div>
          <div className="flex flex-wrap items-center gap-1.5 mt-1">
            {sortedIntents
            ->Array.map(w =>
              <TimeRangeChip
                key={w.id->Int.toString}
                startHour=w.start
                endHour={w.end}
                className="inline-flex items-center"
              />
            )
            ->React.array}
          </div>
          {demandCount > 0
            ? <button
                onClick={_ => setDemandListOpen(v => !v)}
                className="text-[11px] text-violet-600 dark:text-violet-400 mt-1 flex items-center gap-1 hover:text-violet-800 dark:hover:text-violet-200 transition-colors">
                <Lucide.Users size=10 />
                {(Lingui.UtilString.plural(
                  demandCount,
                  {
                    one: ts`${demandCount->Int.toString} person wants to play`,
                    other: ts`${demandCount->Int.toString} people want to play`,
                  },
                ) ++
                peak
                ->Option.map(((s, e)) => " " ++ ts`· peak ${formatHour(s)}–${formatHour(e)}`)
                ->Option.getOr(""))->React.string}
                <Lucide.ChevronDown
                  size=11
                  className={`transition-transform ${demandListOpen ? "rotate-180" : ""}`}
                />
              </button>
            : React.null}
        </div>
        <button
          onClick={_ => requireProfile(openEditor)}
          className="text-gray-500 hover:text-gray-900 dark:text-gray-400 dark:hover:text-white p-1 flex-shrink-0"
          title={ts`Change times`}>
          <Lucide.Pencil size=12 />
        </button>
        <button
          onClick={_ => commitAvailability([])}
          className="text-gray-400 hover:text-red-600 dark:text-gray-500 dark:hover:text-red-400 p-1 flex-shrink-0"
          title={ts`Remove all`}>
          <Lucide.X size=14 />
        </button>
      </div>
      <AvailabilityDemandList userDays open_=demandListOpen />
    </div>

  switch renderHeader {
  | Some(headerFn) =>
    <div className="flex flex-col">
      {if editing { headerFn(React.null) } else { headerFn(compactTrigger) }}
      {if editing { React.null } else { demandRow }}
      {if editing { React.null } else { queuePrompt }}
      {if editing { editorBlock } else { React.null }}
    </div>
  | None =>
    if editing {
      editorBlock
    } else if isActive {
      <> {activeBlock} {queuePrompt} </>
    } else {
      <> {demandRow} {queuePrompt} </>
    }
  }
}
