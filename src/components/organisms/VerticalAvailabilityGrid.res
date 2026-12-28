%%raw("import { t, plural } from '@lingui/macro'")
open Lingui.Util

let ts = Lingui.UtilString.t

// ─── Public types ─────────────────────────────────────────────────────────────

type existingEvent = TimeWindowPicker.existingEvent
type playerDemand = TimeWindowPicker.playerDemand
type courtAvailability = TimeWindow.courtAvailability

type interval = {startHour: int, endHour: int}

type dayData = {
  dayIdx: int,
  label: string,
  dateLabel: string,
  isoDate: string,
  isWeekend: bool,
  isToday: bool,
  initialIntervals: array<interval>,
}

type intervalUpdate = {
  isoDate: string,
  intervals: array<interval>,
}

// ─── DOM bindings ─────────────────────────────────────────────────────────────

type pointerEv2
@get external pClientY: pointerEv2 => float = "clientY"
@get external pClientX2: pointerEv2 => float = "clientX"
@val external document2: Dom.element = "document"
@send
external addPointerListener2: (Dom.element, string, pointerEv2 => unit) => unit = "addEventListener"
@send
external removePointerListener2: (Dom.element, string, pointerEv2 => unit) => unit =
  "removeEventListener"
type domRect2 = {left: float, top: float, width: float, height: float}
@send external getBoundingClientRect2: Dom.element => domRect2 = "getBoundingClientRect"

// ─── Config ───────────────────────────────────────────────────────────────────

let snap = 1.0
let minDurationGrid = 1.0
let defaultDurationGrid = 2.0

// ─── VerticalWindowChip ───────────────────────────────────────────────────────

type vertDragMode = VMove | VResizeTop | VResizeBottom

type vertDragState = {
  mode: vertDragMode,
  startY: float,
  initial: TimeWindow.playIntent,
  current: TimeWindow.playIntent,
  targetDayIdx: int,
}

module VerticalWindowChip = {
  @react.component
  let make = (
    ~dayArrayIdx: int,
    ~intent: TimeWindow.playIntent,
    ~trackRef: React.ref<Js.Nullable.t<Dom.element>>,
    ~onChange: TimeWindow.playIntent => unit,
    ~onDelete: unit => unit,
    ~onMoveDay: (int, TimeWindow.playIntent) => unit,
    ~getTargetDayArrayIdx: float => int,
    ~getColTranslateX: (int, int) => float,
    // The column adds a window on click; it needs to know a drag is underway so
    // the click that ends one doesn't add a window too.
    ~onDragStart: unit => unit=() => (),
    ~onDragEnd: unit => unit=() => (),
  ) => {
    let hourMinF = TimeWindowPicker.hourMin->Float.fromInt
    let hourMaxF = TimeWindowPicker.hourMax->Float.fromInt
    let hourRangeF = TimeWindowPicker.hourRange->Float.fromInt
    let intl = ReactIntl.useIntl()

    let (drag, setDrag) = React.useState(() => None)
    let onChangeRef = React.useRef(onChange)
    onChangeRef.current = onChange
    let onMoveDayRef = React.useRef(onMoveDay)
    onMoveDayRef.current = onMoveDay
    let getTargetRef = React.useRef(getTargetDayArrayIdx)
    getTargetRef.current = getTargetDayArrayIdx
    let getTranslateRef = React.useRef(getColTranslateX)
    getTranslateRef.current = getColTranslateX

    React.useEffect1(() => {
      switch drag {
      | None => None
      | Some(d) =>
        let handleMove = (e: pointerEv2) => {
          switch trackRef.current->Js.Nullable.toOption {
          | None => ()
          | Some(el) =>
            let rect = el->getBoundingClientRect2
            if rect.height !== 0.0 {
              let dy = e->pClientY -. d.startY
              let dHours = dy /. rect.height *. hourRangeF
              let next = switch d.mode {
              | VMove =>
                let duration = d.initial.end -. d.initial.start
                let ns = TimeWindowPicker.clamp(
                  TimeWindowPicker.snapTo(d.initial.start +. dHours, snap),
                  hourMinF,
                  hourMaxF -. duration,
                )
                {...d.initial, start: ns, end: ns +. duration}
              | VResizeTop => {
                  ...d.initial,
                  start: TimeWindowPicker.clamp(
                    TimeWindowPicker.snapTo(d.initial.start +. dHours, snap),
                    hourMinF,
                    d.initial.end -. minDurationGrid,
                  ),
                }
              | VResizeBottom => {
                  ...d.initial,
                  end: TimeWindowPicker.clamp(
                    TimeWindowPicker.snapTo(d.initial.end +. dHours, snap),
                    d.initial.start +. minDurationGrid,
                    hourMaxF,
                  ),
                }
              }
              let targetDayArrayIdx = if d.mode == VMove {
                getTargetRef.current(e->pClientX2)
              } else {
                d.targetDayIdx
              }
              setDrag(_ => Some({...d, current: next, targetDayIdx: targetDayArrayIdx}))
            }
          }
        }
        let handleEnd = (_: pointerEv2) => {
          onDragEnd()
          setDrag(prev => {
            switch prev {
            | None => ()
            | Some(d) =>
              if d.targetDayIdx !== dayArrayIdx {
                onMoveDayRef.current(d.targetDayIdx, d.current)
              } else {
                onChangeRef.current(d.current)
              }
            }
            None
          })
        }
        document2->addPointerListener2("pointermove", handleMove)
        document2->addPointerListener2("pointerup", handleEnd)
        document2->addPointerListener2("pointercancel", handleEnd)
        Some(
          () => {
            document2->removePointerListener2("pointermove", handleMove)
            document2->removePointerListener2("pointerup", handleEnd)
            document2->removePointerListener2("pointercancel", handleEnd)
          },
        )
      }
    }, [drag])

    let begin_ = (mode: vertDragMode) => (e: ReactEvent.Pointer.t) => {
      e->ReactEvent.Pointer.preventDefault
      e->ReactEvent.Pointer.stopPropagation
      onDragStart()
      let y = e->ReactEvent.Pointer.clientY->Float.fromInt
      setDrag(_ => Some({
        mode,
        startY: y,
        initial: intent,
        current: intent,
        targetDayIdx: dayArrayIdx,
      }))
    }

    let displayIntent = drag->Option.map(d => d.current)->Option.getOr(intent)
    let topPct = (displayIntent.start -. hourMinF) /. hourRangeF *. 100.0
    let heightPct = (displayIntent.end -. displayIntent.start) /. hourRangeF *. 100.0

    let translateX = switch drag {
    | Some({mode: VMove, targetDayIdx}) if targetDayIdx !== dayArrayIdx =>
      Some(getTranslateRef.current(dayArrayIdx, targetDayIdx))
    | _ => None
    }

    <div
      className={`absolute left-2 right-2 select-none touch-none group rounded border shadow-sm flex flex-col items-center justify-between gap-1 ${drag->Option.isSome
          ? "bg-[#aee050] border-[#94c93a] z-30"
          : "bg-[#bdf25d] border-[#a3d949] z-20 hover:bg-[#aee050]"}`}
      style={ReactDOM.Style.make(
        ~top=topPct->Float.toString ++ "%",
        ~height=heightPct->Float.toString ++ "%",
        ~transform=translateX
        ->Option.map(tx => `translateX(${tx->Float.toString}px)`)
        ->Option.getOr(""),
        ~cursor=switch drag {
        | Some({mode: VMove}) => "grabbing"
        | _ => "grab"
        },
        (),
      )}
      onPointerDown={begin_(VMove)}
      onClick={e => e->ReactEvent.Mouse.stopPropagation}>
      <div
        onPointerDown={begin_(VResizeTop)}
        onClick={e => e->ReactEvent.Mouse.stopPropagation}
        className="absolute top-0 left-0 right-0 h-2.5 cursor-ns-resize flex items-center justify-center touch-none">
        <div className="w-4 h-0.5 bg-black/40 rounded-full" />
      </div>
      <div
        className="flex-1 flex flex-col items-center justify-center min-h-0 pointer-events-none overflow-hidden py-2">
        <span className="text-[10px] font-mono font-semibold text-black/80 leading-tight">
          {React.string(TimeWindow.hourLabelIntl(intl, displayIntent.start))}
        </span>
        <span className="text-[10px] font-mono font-semibold text-black/80 leading-tight">
          {React.string(TimeWindow.hourLabelIntl(intl, displayIntent.end))}
        </span>
      </div>
      <div
        onPointerDown={begin_(VResizeBottom)}
        onClick={e => e->ReactEvent.Mouse.stopPropagation}
        className="absolute bottom-0 left-0 right-0 h-2.5 cursor-ns-resize flex items-center justify-center touch-none">
        <div className="w-4 h-0.5 bg-black/40 rounded-full" />
      </div>
      <button
        onClick={e => {
          e->ReactEvent.Mouse.stopPropagation
          onDelete()
        }}
        className="absolute -top-2 -right-2 w-5 h-5 bg-white dark:bg-[#2a2b30] border border-gray-200 dark:border-[#3a3b40] rounded-full flex items-center justify-center text-gray-500 hover:text-red-500 shadow-sm opacity-0 group-hover:opacity-100 transition-opacity z-40">
        <Lucide.Trash2 className="w-2.5 h-2.5" />
      </button>
    </div>
  }
}

// ─── VerticalDayColumn ────────────────────────────────────────────────────────

module VerticalDayColumn = {
  @react.component
  let make = (
    ~dayArrayIdx: int,
    ~dayLabel: string,
    ~dateLabel: string=?,
    ~isWeekend: bool=false,
    ~isToday: bool=false,
    ~windows: array<TimeWindow.playIntent>,
    ~existingEvents: array<existingEvent>=[],
    ~demand: array<playerDemand>=[],
    ~courtAvailability: array<courtAvailability>=[],
    ~onUpdate: array<TimeWindow.playIntent> => unit,
    ~onMoveDay: (int, int, TimeWindow.playIntent) => unit,
    ~getTargetDayArrayIdx: float => int,
    ~getColTranslateX: (int, int) => float,
    ~colRef: React.ref<Js.Nullable.t<Dom.element>>,
  ) => {
    let hourMinF = TimeWindowPicker.hourMin->Float.fromInt
    let hourRangeF = TimeWindowPicker.hourRange->Float.fromInt
    let trackRef = colRef
    let intl = ReactIntl.useIntl()

    // Releasing a chip drag away from the chip makes the browser report a click
    // on this column — the nearest common ancestor of the press and release
    // targets — which would add a window where the drag happened to end. Chips
    // stop pointerdown propagation, so this is only ever set by a chip drag,
    // and the next press that does reach the column clears it. A drag released
    // over a *different* day lands its click on the shared grid ancestor, so it
    // never reaches either column's handler.
    let suppressNextClickRef = React.useRef(false)
    // The same drag, for the cursor: the column must not offer "add" mid-drag.
    let (isChipDragging, setIsChipDragging) = React.useState(() => false)

    let updateWindow = (id, next) =>
      onUpdate(
        windows->Array.map(w =>
          if w.id === id {
            next
          } else {
            w
          }
        ),
      )

    let deleteWindow = id => onUpdate(windows->Array.filter(w => w.id !== id))

    let handleTrackClick = (e: ReactEvent.Mouse.t) => {
      switch (suppressNextClickRef.current, trackRef.current->Js.Nullable.toOption) {
      | (true, _)
      | (_, None) => ()
      | (false, Some(el)) =>
        let rect = el->getBoundingClientRect2
        if rect.height !== 0.0 {
          let ratio = (e->ReactEvent.Mouse.clientY->Float.fromInt -. rect.top) /. rect.height
          let tapHour = hourMinF +. ratio *. hourRangeF
          let start = TimeWindowPicker.clamp(
            TimeWindowPicker.snapTo(tapHour -. defaultDurationGrid /. 2.0, snap),
            hourMinF,
            hourMinF +. hourRangeF -. defaultDurationGrid,
          )
          let end_ = start +. defaultDurationGrid
          let overlaps = windows->Array.some(w => start < w.end && end_ > w.start)
          if !overlaps {
            onUpdate(Belt.Array.concat(windows, [{id: TimeWindowPicker.wid(), start, end: end_}]))
          }
        }
      }
    }

    let demandIntents = demand->Array.flatMap(d => d.intents)
    let (densityCounts, densityMax) =
      demand->Array.length > 0 ? TimeWindowPicker.computeDensity(demandIntents) : ([], 0)
    let courtBands = TimeWindow.groupCourtAvailabilityIntoBands(courtAvailability)

    <div
      className={`flex-1 min-w-[60px] md:min-w-[80px] flex flex-col border-r last:border-r-0 border-gray-200 dark:border-[#2a2b30] ${isWeekend
          ? "bg-sky-50/50 dark:bg-sky-950/20"
          : ""}`}>
      <div
        className={`h-14 flex-shrink-0 flex flex-col items-center justify-center border-b border-gray-200 dark:border-[#2a2b30] ${isWeekend
            ? "bg-sky-100/60 dark:bg-sky-900/30"
            : "bg-gray-50/60 dark:bg-[#1c1d21]"}`}>
        <div
          className={`text-xs font-semibold flex items-center gap-1 ${isWeekend
              ? "text-sky-700 dark:text-sky-300"
              : "text-gray-800 dark:text-gray-100"}`}>
          {React.string(dayLabel)}
          {isToday
            ? <span className="w-1.5 h-1.5 rounded-full bg-[#bdf25d] flex-shrink-0" />
            : React.null}
        </div>
        {dateLabel
        ->Option.map(dl =>
          <div
            className={`font-mono text-[10px] mt-0.5 ${isWeekend
                ? "text-sky-500/80 dark:text-sky-400/80"
                : "text-gray-400 dark:text-gray-500"}`}>
            {React.string(dl)}
          </div>
        )
        ->Option.getOr(React.null)}
      </div>
      <div
        className={"relative h-[600px] " ++ (isChipDragging ? "cursor-default" : "cursor-copy")}
        ref={ReactDOM.Ref.domRef(trackRef)}
        onClick=handleTrackClick
        onPointerDown={_ => suppressNextClickRef.current = false}>
        {densityMax > 0
          ? <div
              className="absolute inset-0 z-0 flex flex-col pointer-events-none"
              role="img"
              ariaLabel={Lingui.UtilString.t`Player demand heatmap`}>
              {densityCounts
              ->Array.mapWithIndex((count, i) => {
                let intensity = if densityMax > 0 {
                  count->Float.fromInt /. densityMax->Float.fromInt
                } else {
                  0.0
                }
                let opacity = if count === 0 {
                  "0"
                } else {
                  (0.08 +. intensity *. 0.2)->Float.toFixed(~digits=2)
                }
                <div
                  key={i->Int.toString}
                  className="flex-1 w-full border-x border-violet-200/40 dark:border-violet-800/25"
                  style={ReactDOM.Style.make(
                    ~backgroundColor=if count === 0 {
                      "transparent"
                    } else {
                      "rgba(139, 92, 246, " ++ opacity ++ ")"
                    },
                    (),
                  )}
                />
              })
              ->React.array}
            </div>
          : React.null}
        <div className="absolute inset-0 z-[1] pointer-events-none flex flex-col">
          {Belt.Array.makeBy(TimeWindowPicker.hourRange, i => {
            let hour = TimeWindowPicker.hourMin + i
            let isMajor = mod(hour, 3) === 0
            <div
              key={i->Int.toString}
              className={`flex-1 border-t ${isMajor
                  ? "border-gray-200 dark:border-[#34353a]"
                  : "border-gray-100/70 dark:border-[#292a2e]"}`}
            />
          })->React.array}
        </div>
        {existingEvents
        ->Array.map(ev => {
          let topPct = (ev.startHour -. hourMinF) /. hourRangeF *. 100.0
          let heightPct = (ev.endHour -. ev.startHour) /. hourRangeF *. 100.0
          if topPct >= 100.0 || heightPct <= 0.0 {
            React.null
          } else {
            <div
              key={ev.id}
              className="user-event-block absolute inset-x-2 z-[15] pointer-events-none flex items-center justify-center overflow-hidden rounded border shadow-sm"
              style={ReactDOM.Style.make(
                ~top=topPct->Float.toString ++ "%",
                ~height=heightPct->Float.toString ++ "%",
                (),
              )}
              title={ev.title ++
              " · " ++
              TimeWindow.hourLabelIntl(intl, ev.startHour) ++
              "–" ++
              TimeWindow.hourLabelIntl(intl, ev.endHour)}>
              <span
                className="max-h-full overflow-hidden whitespace-nowrap font-mono text-[8px] font-semibold text-amber-950 dark:text-amber-200"
                style={ReactDOM.Style.make(~writingMode="vertical-rl", ())}>
                {React.string(ev.title)}
              </span>
            </div>
          }
        })
        ->React.array}
        // Read-only court layer: one smooth cyan silhouette per contiguous band,
        // anchored to the column's left edge (the horizontal logistic profile
        // rotated 90°). Context only, never mutates the day's windows.
        <CourtAvailabilityBandOverlay
          bands=courtBands
          hourMin=TimeWindowPicker.hourMin
          hourMax=TimeWindowPicker.hourMax
          orientation=CourtAvailabilityBandOverlay.Vertical
          placement=CourtAvailabilityBandOverlay.Start
        />
        {windows->Array.length === 0
          ? <span
              className="pointer-events-none absolute left-1/2 top-2 z-[15] -translate-x-1/2 text-sm text-gray-300 dark:text-gray-600">
              {React.string("+")}
            </span>
          : React.null}
        {windows
        ->Array.map(w =>
          <VerticalWindowChip
            key={w.id->Int.toString}
            dayArrayIdx
            intent=w
            trackRef
            onChange={nw => updateWindow(w.id, nw)}
            onDelete={() => deleteWindow(w.id)}
            onMoveDay={(targetDayArrayIdx, nw) => onMoveDay(w.id, targetDayArrayIdx, nw)}
            getTargetDayArrayIdx
            getColTranslateX
            onDragStart={() => {
              suppressNextClickRef.current = true
              setIsChipDragging(_ => true)
            }}
            onDragEnd={() => setIsChipDragging(_ => false)}
          />
        )
        ->React.array}
      </div>
    </div>
  }
}

// ─── VerticalAvailabilityGrid ─────────────────────────────────────────────────

/* How much time is picked, as the summary's badge has it. */
let hoursSelectedText = (hours: float): string => {
  let count = hours->Float.toString
  ts`${count}h selected`
}

@react.component
let make = (
  ~days: array<dayData>,
  ~onSave: array<intervalUpdate> => unit,
  ~isSaving: bool=?,
  ~existingEvents: Js.Dict.t<array<existingEvent>>=?,
  ~demand: Js.Dict.t<array<playerDemand>>=?,
  ~courtAvailability: Js.Dict.t<array<courtAvailability>>=?,
) => {
  let intl = ReactIntl.useIntl()
  let (windows, setWindows) = React.useState(() =>
    days->Array.map(day =>
      if day.initialIntervals->Array.length > 0 {
        day.initialIntervals->Array.map(
          (iv): TimeWindow.playIntent => {
            id: TimeWindowPicker.wid(),
            start: Float.fromInt(iv.startHour),
            end: Float.fromInt(iv.endHour),
          },
        )
      } else {
        []
      }
    )
  )

  // Refs to each column track for computing cross-day drag translateX
  let colTrackRefs: array<React.ref<Js.Nullable.t<Dom.element>>> = React.useMemo0(() =>
    Belt.Array.makeBy(days->Array.length, _ => React.createRef())
  )

  let updateDay = (idx: int, ws: array<TimeWindow.playIntent>) =>
    setWindows(prev =>
      prev->Array.mapWithIndex((w, i) =>
        if i === idx {
          ws
        } else {
          w
        }
      )
    )

  let handleMoveDay = (
    sourceDayArrayIdx: int,
    windowId: int,
    targetDayArrayIdx: int,
    next: TimeWindow.playIntent,
  ) => {
    setWindows(prev =>
      prev->Array.mapWithIndex((ws, i) =>
        if i === sourceDayArrayIdx {
          ws->Array.filter(w => w.id !== windowId)
        } else if i === targetDayArrayIdx {
          Belt.Array.concat(ws, [next])
        } else {
          ws
        }
      )
    )
  }

  // Given pointer X, return the closest column array index
  let getTargetDayArrayIdx = (pointerX: float): int => {
    let best = ref(0)
    let bestDist = ref(1.0e18)
    colTrackRefs->Array.forEachWithIndex((colRef, i) => {
      switch colRef.current->Js.Nullable.toOption {
      | None => ()
      | Some(el) =>
        let rect = el->getBoundingClientRect2
        let center = rect.left +. rect.width /. 2.0
        let dist = Js.Math.abs_float(pointerX -. center)
        if dist < bestDist.contents {
          bestDist := dist
          best := i
        }
      }
    })
    best.contents
  }

  // Given source and target column indices, return the X offset so the chip
  // visually moves to the target column during cross-day drag.
  let getColTranslateX = (sourceIdx: int, targetIdx: int): float => {
    let getLeft = (idx: int): option<float> =>
      switch (colTrackRefs->Array.getUnsafe(idx)).current->Js.Nullable.toOption {
      | None => None
      | Some(el) => Some((el->getBoundingClientRect2).left)
      }
    switch (getLeft(sourceIdx), getLeft(targetIdx)) {
    | (Some(sl), Some(tl)) => tl -. sl
    | _ => 0.0
    }
  }

  let applyPreset = (preset: string) => {
    setWindows(prev =>
      days->Array.mapWithIndex((d, i) =>
        switch preset {
        | "weekday-evenings" if !d.isWeekend =>
          Belt.Array.concat(
            prev->Array.getUnsafe(i),
            [{id: TimeWindowPicker.wid(), start: 18.0, end: 22.0}],
          )
        | "weekend-mornings" if d.isWeekend =>
          Belt.Array.concat(
            prev->Array.getUnsafe(i),
            [{id: TimeWindowPicker.wid(), start: 7.0, end: 12.0}],
          )
        | "clear" => []
        | _ => prev->Array.getUnsafe(i)
        }
      )
    )
  }

  let totalHours = React.useMemo1(
    () =>
      windows->Array.reduce(0.0, (sum, dayWins) =>
        dayWins->Array.reduce(sum, (s, w) => s +. (w.end -. w.start))
      ),
    [windows],
  )

  let axisHours = Belt.Array.makeBy(TimeWindowPicker.hourRange / 3 + 1, i =>
    TimeWindowPicker.hourMin + i * 3
  )

  let handleSave = _ => {
    let changes = days->Array.mapWithIndex((d, i) => {
      let r: intervalUpdate = {
        isoDate: d.isoDate,
        intervals: windows
        ->Array.getUnsafe(i)
        ->Array.map(w => {
          let iv: interval = {
            startHour: w.start->Js.Math.round->Float.toInt,
            endHour: w.end->Js.Math.round->Float.toInt,
          }
          iv
        }),
      }
      r
    })
    onSave(changes)
  }

  <WaitForMessages>
    {_ =>
      <div className="flex-1 overflow-y-auto bg-white dark:bg-[#222326]">
        <div className="max-w-5xl mx-auto px-4 md:px-6 py-6 pb-24 md:pb-10">
          <div className="mb-6 border-b border-gray-200 pb-5 dark:border-[#34353a]">
            <div
              className="mb-1 font-mono text-[10px] uppercase tracking-wider text-cyan-700 dark:text-cyan-400">
              {t`Courts`}
            </div>
            <h1 className="text-2xl font-semibold leading-tight text-gray-900 dark:text-gray-100">
              {t`Find open courts`}
            </h1>
            <p className="mt-1 max-w-2xl text-sm leading-relaxed text-gray-500 dark:text-gray-400">
              {t`Choose when you want to play over the next two weeks. We'll surface courts that stay open for your full time window.`}
            </p>
          </div>
          <section ariaLabelledby="court-times-heading">
          <div className="mb-3 flex flex-col justify-between gap-3 sm:flex-row sm:items-end">
            <div>
              <div className="flex items-center gap-2">
                <span
                  className="flex h-5 w-5 items-center justify-center rounded-full bg-gray-900 font-mono text-[10px] font-bold text-white dark:bg-gray-100 dark:text-gray-950">
                  {"1"->React.string}
                </span>
                <h2
                  id="court-times-heading"
                  className="text-base font-semibold text-gray-900 dark:text-gray-100">
                  {t`Choose when you want to play`}
                </h2>
              </div>
              <p className="mt-1 pl-7 text-xs text-gray-500 dark:text-gray-400">
                {t`Use a shortcut or draw a custom window. Cyan bands show how many courts are open.`}
              </p>
            </div>
            <div className="flex flex-wrap items-center gap-1.5">
              <button
                type_="button"
                onClick={_ => applyPreset("weekday-evenings")}
                className="inline-flex items-center gap-1 px-2.5 py-1 text-xs font-mono rounded-md border border-gray-200 dark:border-[#3a3b40] text-gray-600 dark:text-gray-300 hover:bg-gray-50 dark:hover:bg-[#2a2b30] transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a]">
                <Lucide.Moon size=11 \"aria-hidden"="true" />
                {t`Weekday eves`}
              </button>
              <button
                type_="button"
                onClick={_ => applyPreset("weekend-mornings")}
                className="inline-flex items-center gap-1 px-2.5 py-1 text-xs font-mono rounded-md border border-gray-200 dark:border-[#3a3b40] text-gray-600 dark:text-gray-300 hover:bg-gray-50 dark:hover:bg-[#2a2b30] transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a]">
                <Lucide.Sun size=11 \"aria-hidden"="true" />
                {t`Weekend morns`}
              </button>
              <button
                type_="button"
                onClick={_ => applyPreset("clear")}
                className="inline-flex items-center gap-1 px-2.5 py-1 text-xs font-mono rounded-md border border-gray-200 dark:border-[#3a3b40] text-gray-500 dark:text-gray-400 hover:bg-gray-50 dark:hover:bg-[#2a2b30] hover:text-red-600 dark:hover:text-red-400 transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a]">
                <Lucide.Trash2 className="w-[11px] h-[11px]" />
                {t`Clear`}
              </button>
            </div>
          </div>
          <div
            className="overflow-hidden rounded-lg border border-gray-200 bg-gray-50/60 p-3 dark:border-[#34353a] dark:bg-[#1e1f23]">
            <div
              className="mb-3 flex flex-wrap items-center gap-x-3 gap-y-1.5 font-mono text-[9px] uppercase tracking-wider text-gray-500 dark:text-gray-400">
              <span className="inline-flex items-center gap-1.5">
                <span
                  ariaHidden=true className="h-2.5 w-3.5 rounded-sm border border-[#a3d949] bg-[#bdf25d]"
                />
                {t`Your time`}
              </span>
              <span className="inline-flex items-center gap-1.5">
                // Sample silhouette growing thin → thick, matching the overlay's
                // softened fill.
                <svg
                  viewBox="0 0 36 16"
                  className="h-4 w-9 text-cyan-500/45 dark:text-cyan-400/40"
                  ariaHidden=true>
                  <path
                    fill="currentColor"
                    d="M1 14c6 0 8.5-.2 11-1 3.4-1.1 4.2-8.6 9.5-10.2 2.7-.8 6.4-.8 13.5-.8v13H1z"
                  />
                </svg>
                {t`Open courts · thickness = count`}
              </span>
              <span className="inline-flex items-center gap-1.5">
                <span ariaHidden=true className="user-event-block h-2.5 w-3.5 rounded-sm border" />
                {t`Your events`}
              </span>
              <span className="inline-flex items-center gap-1.5">
                <span
                  ariaHidden=true
                  className="h-2.5 w-3.5 rounded-sm border border-violet-400 bg-violet-200/70 dark:bg-violet-900/60"
                />
                {t`Player demand`}
              </span>
            </div>
          <div
            className="border border-gray-200 dark:border-[#2a2b30] rounded-lg bg-white dark:bg-[#1e1f23] overflow-x-auto overflow-y-hidden">
            <div className="min-w-[700px] flex items-stretch">
              <div
                className="w-12 md:w-14 flex-shrink-0 border-r border-gray-200 dark:border-[#2a2b30] bg-gray-50 dark:bg-[#1c1d21] sticky left-0 z-30 flex flex-col">
                <div className="h-14 border-b border-gray-200 dark:border-[#2a2b30]" />
                <div className="relative h-[600px]">
                  {axisHours
                  ->Array.mapWithIndex((h, i) => {
                    let topPct =
                      Float.fromInt(h - TimeWindowPicker.hourMin) /.
                      Float.fromInt(TimeWindowPicker.hourRange) *. 100.0
                    <div
                      key={h->Int.toString}
                      className="absolute left-0 right-2 flex items-center justify-end"
                      style={ReactDOM.Style.make(
                        ~top=topPct->Float.toString ++ "%",
                        ~transform=if i === 0 {
                          "translateY(0)"
                        } else if i === axisHours->Array.length - 1 {
                          "translateY(-100%)"
                        } else {
                          "translateY(-50%)"
                        },
                        (),
                      )}>
                      <span className="font-mono text-[10px] text-gray-400 dark:text-gray-500">
                        {React.string(TimeWindow.hourLabelIntl(intl, Float.fromInt(h)))}
                      </span>
                    </div>
                  })
                  ->React.array}
                </div>
              </div>
              <div className="flex-1 flex items-stretch">
                {days
                ->Array.mapWithIndex((d, i) =>
                  <VerticalDayColumn
                    key={d.dayIdx->Int.toString}
                    dayArrayIdx=i
                    dayLabel={d.label}
                    dateLabel={d.dateLabel}
                    isWeekend={d.isWeekend}
                    isToday={d.isToday}
                    windows={windows->Array.getUnsafe(i)}
                    existingEvents={existingEvents
                    ->Option.flatMap(dict => dict->Js.Dict.get(d.isoDate))
                    ->Option.getOr([])}
                    demand={demand
                    ->Option.flatMap(dict => dict->Js.Dict.get(d.isoDate))
                    ->Option.getOr([])}
                    courtAvailability={courtAvailability
                    ->Option.flatMap(dict => dict->Js.Dict.get(d.isoDate))
                    ->Option.getOr([])}
                    onUpdate={ws => updateDay(i, ws)}
                    onMoveDay={(windowId, targetDayArrayIdx, nw) =>
                      handleMoveDay(i, windowId, targetDayArrayIdx, nw)}
                    getTargetDayArrayIdx
                    getColTranslateX
                    colRef={colTrackRefs->Array.getUnsafe(i)}
                  />
                )
                ->React.array}
              </div>
            </div>
          </div>
          <p className="text-[11px] font-mono text-gray-400 dark:text-gray-500 mt-2 px-1">
            {t`Tap empty time to add \xb7 drag to move \xb7 grab edges to resize`}
          </p>
          </div>
          </section>
          <section
            ariaLabelledby="courts-summary-heading"
            className="mt-8 border-t border-gray-200 pt-6 dark:border-[#34353a]">
            <div className="mb-4 flex items-start justify-between gap-3">
              <div>
                <div className="flex items-center gap-2">
                  <span
                    className="flex h-5 w-5 items-center justify-center rounded-full bg-cyan-600 font-mono text-[10px] font-bold text-white dark:bg-cyan-400 dark:text-gray-950">
                    {"2"->React.string}
                  </span>
                  <h2
                    id="courts-summary-heading"
                    className="text-lg font-semibold text-gray-900 dark:text-gray-100">
                    {t`Courts for your times`}
                  </h2>
                </div>
                <p className="mt-1 pl-7 text-xs text-gray-500 dark:text-gray-400">
                  {t`Results are grouped by day and include courts open for your complete window.`}
                </p>
              </div>
              <span
                className="whitespace-nowrap rounded-full bg-gray-100 px-2.5 py-1 font-mono text-[10px] text-gray-500 dark:bg-[#2a2b30] dark:text-gray-400">
                {hoursSelectedText(totalHours)->React.string}
              </span>
            </div>
            {windows->Array.every(ws => ws->Array.length === 0)
              ? <div
                  className="rounded-lg border border-dashed border-gray-300 py-8 text-center font-mono text-xs text-gray-400 dark:border-[#3a3b40] dark:text-gray-500">
                  {t`Pick times above to see open courts`}
                </div>
              : <div className="space-y-3">
                  {days
                  ->Array.mapWithIndex((d, i) => {
                    let ws =
                      windows
                      ->Array.getUnsafe(i)
                      ->Array.toSorted((
                        a: TimeWindow.playIntent,
                        b: TimeWindow.playIntent,
                      ) => a.start -. b.start)
                    if ws->Array.length === 0 {
                      React.null
                    } else {
                      // Only courts whose contiguous opening covers a complete
                      // saved window for the day.
                      let qualifyingCourts = TimeWindow.filterCourtAvailabilityByFullWindow(
                        courtAvailability
                        ->Option.flatMap(dict => dict->Js.Dict.get(d.isoDate))
                        ->Option.getOr([]),
                        ws,
                      )
                      <article
                        key={d.dayIdx->Int.toString}
                        className="rounded-md border border-gray-100 dark:border-[#2a2b30] bg-gray-50/60 dark:bg-[#1c1d21] p-3">
                        <div className="flex flex-col gap-2 sm:flex-row sm:items-start sm:gap-4">
                          <span
                            className="sm:w-20 flex-shrink-0 text-sm font-semibold text-gray-900 dark:text-gray-100">
                            {React.string(d.label ++ " ")}
                            <span
                              className="font-mono text-[10px] font-normal text-gray-400 dark:text-gray-500">
                              {React.string(d.dateLabel)}
                            </span>
                          </span>
                          <div className="flex flex-1 flex-wrap gap-1.5">
                            {ws
                            ->Array.map(w =>
                              <TimeRangeChip
                                key={w.id->Int.toString}
                                startHour=w.start
                                endHour={w.end}
                                className="bg-[#bdf25d]/30 dark:bg-[#bdf25d]/20"
                              />
                            )
                            ->React.array}
                          </div>
                        </div>
                        {qualifyingCourts->Array.length > 0
                          ? <div className="mt-2 sm:ml-24">
                              <CourtAvailabilityGroups
                                title={ts`Available courts`}
                                defaultExpanded=true
                                courtAvailability=qualifyingCourts
                                createEvent={CourtOpeningCard.localDate: d.isoDate}
                              />
                            </div>
                          : React.null}
                      </article>
                    }
                  })
                  ->React.array}
                </div>}
          </section>
          <div
            className="mt-4 flex items-center justify-between gap-3 p-4 rounded-lg border border-gray-200 dark:border-[#2a2b30] bg-gray-50 dark:bg-[#1e1f23]">
            <div className="flex items-center gap-2.5 min-w-0">
              <div
                className="w-8 h-8 rounded-full bg-[#bdf25d]/30 flex items-center justify-center flex-shrink-0">
                <Lucide.Users className="text-[#65a30d] dark:text-[#bdf25d]" />
              </div>
              <div className="min-w-0">
                <div className="text-sm font-medium text-gray-900 dark:text-gray-100">
                  {t`Share with your club`}
                </div>
                <div className="text-[11px] text-gray-500 dark:text-gray-400">
                  {t`Let hosts book courts when most of you are free`}
                </div>
              </div>
            </div>
            <button
              onClick=handleSave
              disabled={isSaving->Option.getOr(false)}
              className="inline-flex items-center gap-1.5 px-3.5 py-1.5 text-sm font-semibold bg-[#bdf25d] hover:bg-[#aee050] text-black rounded-md transition-colors shadow-sm flex-shrink-0 disabled:opacity-50 disabled:cursor-not-allowed">
              <Lucide.Check size=14 strokeWidth=2.5 />
              {isSaving->Option.getOr(false) ? t`Saving…` : t`Save`}
            </button>
          </div>
        </div>
      </div>}
  </WaitForMessages>
}
