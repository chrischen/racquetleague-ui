%%raw("import { t, plural } from '@lingui/macro'")

let ts = Lingui.UtilString.t

// A day's header in the events lists: the day, its date and event count (and
// on lists that show open courts, how many court slots), and the availability
// row's trigger, ruled off from the day's rows below. Shared by the Discover
// and club lists.
module DayHeader = {
  @react.component
  let make = (~label: string, ~meta: string, ~courtSlots: int=0, ~trigger: React.element) =>
    <header
      className="flex items-center justify-between gap-3 border-b border-gray-200 px-4 pb-3 md:px-6 dark:border-[#34353a]">
      <div className="flex min-w-0 items-baseline gap-3">
        <h3 className="text-base font-bold text-gray-950 dark:text-white">
          {label->React.string}
        </h3>
        <span className="truncate font-mono text-xs text-gray-500 dark:text-gray-400">
          {meta->React.string}
          {if courtSlots > 0 {
            let slotCount = courtSlots->Int.toString
            <span className="text-cyan-700 dark:text-cyan-400">
              {(" · " ++
              Lingui.UtilString.plural(
                courtSlots,
                {one: ts`${slotCount} court slot`, other: ts`${slotCount} court slots`},
              ))->React.string}
            </span>
          } else {
            React.null
          }}
        </span>
      </div>
      trigger
    </header>
}

@react.component
let make = (
  ~totalEvents: int,
  // Each tuple: (bucketKey, rendered day content).
  // Key is used for the scroll-target id="bucket-{key}" and React key prop.
  ~buckets: array<(string, React.element)>,
  ~weekendBucketKey: string,
  ~filterByDate: option<Js.Date.t>=?,
  ~onClearFilter: option<unit => unit>=?,
  ~selectedDate: option<Js.Date.t>=?,
  ~onSelectDate: option<Js.Date.t => unit>=?,
  ~onClearDate: option<unit => unit>=?,
  ~eventDates: option<array<Js.Date.t>>=?,
  ~hasPrevious: bool=false,
  ~isLoadingPrevious: bool=false,
  ~onPrevious: option<unit => unit>=?,
  ~hasNext: bool=false,
  ~onNext: option<unit => unit>=?,
  ~onRefresh: option<unit => Promise.t<unit>>=?,
  // Optional location filter bar, rendered just above the list header (the
  // Discover list opts in; see PkEventsList's showLocationFilter).
  ~locationFilter: option<React.element>=?,
) => {
  open Lingui.Util
  let (activePill, setActivePill) = React.useState((): option<string> => None)
  let containerRef: React.ref<Js.Nullable.t<Dom.element>> = React.useRef(Js.Nullable.null)
  let {pullDistance, isRefreshing, isPullRefreshing, triggerRefresh} = PullToRefresh.usePullToRefresh(
    containerRef,
    onRefresh->Option.getOr(() => Js.Promise.resolve()),
  )

  <WaitForMessages>
    {() =>
      <div className="flex-1 min-w-0" ref={ReactDOM.Ref.domRef(containerRef)}>
        <PullToRefresh.Indicator pullDistance isRefreshing={isPullRefreshing} />
        {switch onSelectDate {
        | Some(onSelectDate_) =>
          <div className="px-4 py-2 border-b border-gray-200 dark:border-[#2a2b30]">
            <CompactCalendar
              selectedDate
              onSelectDate=onSelectDate_
              onClearDate={onClearDate->Option.getOr(() => ())}
              eventDates={eventDates->Option.getOr([])}
            />
          </div>
        | None =>
          <div
            className="px-4 py-3 border-b border-gray-200 dark:border-[#2a2b30] flex items-center gap-3 overflow-x-auto">
            <div
              className="flex items-center p-0.5 bg-white dark:bg-[#1e1f23] border border-gray-200 dark:border-[#3a3b40] rounded-lg flex-shrink-0">
              {[("today", ts`Today`), ("tomorrow", ts`Tomorrow`), (weekendBucketKey, ts`Weekend`)]
              ->Array.map(((key, label)) =>
                <button
                  key=label
                  className={Util.cx([
                    "px-3 py-1.5 text-sm rounded-md border whitespace-nowrap",
                    activePill == Some(key)
                      ? "bg-gray-100 dark:bg-[#2a2b30] border-gray-200 dark:border-[#3a3b40] font-medium dark:text-gray-100"
                      : "bg-white dark:bg-transparent border-transparent hover:bg-gray-50 dark:hover:bg-[#2a2b30] text-gray-600 dark:text-gray-400",
                  ])}
                  onClick={_ => {
                    setActivePill(_ => Some(key))
                    EventsListUtils.scrollToGroup(key)
                  }}>
                  {label->React.string}
                </button>
              )
              ->React.array}
            </div>
            {filterByDate
            ->Option.map(_ =>
              <div
                className="flex items-center gap-1 px-2.5 py-1 text-sm bg-white dark:bg-transparent border border-gray-800 dark:border-gray-400 rounded-md font-mono dark:text-gray-300 flex-shrink-0">
                <span> {(ts`Filtered by date`)->React.string} </span>
                <button onClick={_ => onClearFilter->Option.forEach(f => f())}>
                  <Lucide.X
                    size=12
                    className="text-gray-500 dark:text-gray-400 hover:text-black dark:hover:text-white"
                  />
                </button>
              </div>
            )
            ->Option.getOr(React.null)}
          </div>
        }}
        {locationFilter->Option.getOr(React.null)}
        // List header
        <div
          className="px-4 md:px-6 py-4 border-b border-gray-100 dark:border-[#2a2b30] flex items-center justify-between">
          <h2 className="text-[11px] font-mono text-gray-500 dark:text-gray-400 tracking-wider">
            {(Int.toString(totalEvents) ++
            " " ++
            Lingui.UtilString.plural(
              totalEvents,
              {one: ts`event`, other: ts`events`},
            )->String.toUpperCase ++
            " · " ++
            (ts`SORTED BY START TIME`))->React.string}
          </h2>
          <div className="flex items-center gap-3">
            {onRefresh
            ->Option.map(_ =>
              <button
                onClick={_ => triggerRefresh()}
                disabled=isRefreshing
                className={Util.cx([
                  "hidden md:inline-flex items-center gap-1.5 text-[11px] font-mono transition-colors",
                  "text-gray-400 dark:text-gray-500 hover:text-gray-700 dark:hover:text-gray-300",
                  "disabled:opacity-60 disabled:cursor-not-allowed",
                ])}>
                <Lucide.RotateCcw
                  className={Util.cx(["w-3 h-3", isRefreshing ? "animate-spin" : ""])}
                />
                <span> {(isRefreshing ? ts`Refreshing…` : ts`Refresh`)->React.string} </span>
              </button>
            )
            ->Option.getOr(React.null)}
            <AddToCalendar />
          </div>
        </div>
        // Events
        <div>
          {!isLoadingPrevious && hasPrevious
            ? <button
                key="prev"
                className="w-full py-3 text-center text-sm font-medium text-[#bdf25d] hover:bg-gray-50 dark:hover:bg-[#2a2b30] transition-colors"
                onClick={_ => onPrevious->Option.forEach(f => f())}>
                {t`← previous`}
              </button>
            : React.null}
          // Days run edge to edge, set apart by vertical space and a hairline
          // rather than framed as cards. Their own wrapper, so first/last
          // mean the first and last day.
          <div>
            {buckets
            ->Array.map(((key, dayContent)) =>
              <section
                key
                id={"bucket-" ++ key}
                className="border-b border-gray-100 py-6 first:pt-5 last:border-none last:pb-6 dark:border-[#2a2b30]">
                dayContent
              </section>
            )
            ->React.array}
          </div>
          {hasNext
            ? <button
                key="next"
                className="w-full py-3 text-center text-sm font-medium text-[#bdf25d] hover:bg-gray-50 dark:hover:bg-[#2a2b30] transition-colors"
                onClick={_ => onNext->Option.forEach(f => f())}>
                {t`more →`}
              </button>
            : React.null}
        </div>
      </div>}
  </WaitForMessages>
}
