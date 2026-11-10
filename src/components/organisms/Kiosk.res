%%raw("import { t } from '@lingui/macro'")
open Util

// Camera kiosk UI, converted from the Magic Patterns "COURTSIDE.AI" design.
//
// The kiosk runs full screen on a courtside touch device and has two session
// categories:
// - Live game: rolling capture with mid-game actions (clip last rally,
//   Challenge — bounce detection over the buffer via the tails analysis
//   server) and optional YouTube streaming with a viewer QR code.
// - Analysis: pick a mode (drop shot placement, serve speed), capture, then
//   end the session to view the result.
//
// Real today: the camera feed, the rolling-buffer clip extraction
// (lib/capture), the Challenge flow (Tails.res -> localhost analysis
// server), and court calibration (KioskCourtCalib). Still mock shells:
// analysis results and YouTube streaming — marked with TODO(kiosk).

type category = Live | Analysis
type liveAction = RallyClip | Challenge
type analysisMode = DropShot | ServeSpeed
type resultMode = LiveResult(liveAction) | AnalysisResult(analysisMode)
type stage = Ready | Active | Processing | Result
// The start screen. `Basic` (for now): what works today — a live session with
// rally clips, Challenge and auto-clip (the native apps' home). `Full`: the
// design's picker of a live game or an analysis mode, with YouTube streaming —
// mostly mock until those exist (TODO(kiosk)).
type startScreen = Basic | Full
// FeliCa test reader (Settings → FeliCa reader): a Sony RC-S300 over WebUSB;
// a scanned card pops up its IDm.
type felicaStatus =
  | FelicaOff
  | FelicaConnecting
  | FelicaListening(string) // reader name
  | FelicaFailed(string)
type felicaScan = {card: Felica.card, at: string}
let felicaStorageKey = "kiosk.felicaTest"

type notice =
  | ClipSaved
  | LiveEnded
  | CameraError
  | VideoUnreadable(string)
  | ChallengeRefused(string)
  | ClipFailed
  | TestClipMissing
  | HotRallyKept
  | CameraControlFailed(string)
  | CameraMoved

// A clip, its auto-clip debug record and a Challenge are what the host
// produces (KioskHost); the UI keeps them in its history and panels.
type heatSample = KioskHost.heatSample
type autoClipDebug = KioskHost.autoClipDebug
type clipState = KioskHost.clip
type challengeState = KioskHost.challenge

// Shifts server results from a cropped clip's pixels back into the full frame
// (KioskHost.reprojectAnalysis; kept here for its tests).
let reprojectAnalysis = KioskHost.reprojectAnalysis


// TODO(kiosk): real per-court stream URL once YouTube streaming is wired up.
let liveStreamUrl = "https://youtube.com/live/courtside-court04"

// The chosen camera persists across reloads so a provisioned kiosk keeps
// using the same device. Only touched from handlers/effects (no SSR access).
let cameraStorageKey = "kiosk.cameraDeviceId"

// Test mode: no camera needed — sessions start without a stream and the
// Challenge action runs against the server's fixed test_challenge.mov.
let testModeStorageKey = "kiosk.testMode"
// Auto-Rallies (which ended rallies become clips) and whether the kept rallies
// are joined into one video when the session ends.
let autoRalliesStorageKey = "kiosk.autoRallies"
let kitchenStorageKey = "kiosk.kitchen"
// Before Auto-Rallies: auto-clip (hot rallies), its threshold, and Record
// Rallies (every rally, as one video) — carried over once.
let legacyAutoClipKey = "kiosk.autoClip"
let legacyRecordRalliesKey = "kiosk.recordRallies"
let legacyThresholdKey = "kiosk.autoClipThreshold"
// The camera's capture mode ("1920x1080@60"; unset: 1080p) and each lens's zoom.
let cameraModeStorageKey = "kiosk.cameraMode"
let cameraZoomStorageKey = "kiosk.cameraZoom"

let modeKey = (m: KioskHost.cameraMode) =>
  m.width->Int.toString ++ "x" ++ m.height->Int.toString ++ "@" ++ m.fps->Int.toString

let modeOfKey = (key: string): option<KioskHost.cameraMode> =>
  switch key->String.split("@") {
  | [size, fps] =>
    switch (size->String.split("x")->Array.map(v => Int.fromString(v)), Int.fromString(fps)) {
    | ([Some(width), Some(height)], Some(fps)) => Some({width, height, fps})
    | _ => None
    }
  | _ => None
  }

// The modes Settings offers before a camera is open (it then reports its own);
// a camera without one opens at its nearest.
let commonModes: array<KioskHost.cameraMode> = [
  {width: 1280, height: 720, fps: 30},
  {width: 1920, height: 1080, fps: 30},
  {width: 1920, height: 1080, fps: 60},
  {width: 2560, height: 1440, fps: 30},
  {width: 3840, height: 2160, fps: 30},
  {width: 3840, height: 2160, fps: 60},
]
// The minimum-heat slider (what makes a rally hot): rally heat from 40 % to
// 95 %, in 5 % steps.
let minHeatLow = 0.4
let minHeatHigh = 0.95
let clampMinHeat = v => Math.min(minHeatHigh, Math.max(minHeatLow, Math.round(v *. 20.) /. 20.))

// "1 clip" / "N clips".
let clipsCount = (n: int) =>
  n == 1 ? Lingui.UtilString.t`1 clip` : Lingui.UtilString.t`${n->Int.toString} clips`

// Bytes as the device's storage settings show them (decimal units).
let formatBytes = (bytes: float) =>
  bytes >= 1e9
    ? (bytes /. 1e9)->Float.toFixed(~digits=1) ++ " GB"
    : bytes >= 1e6
    ? (bytes /. 1e6)->Float.toFixed(~digits=0) ++ " MB"
    : (bytes /. 1e3)->Float.toFixed(~digits=0) ++ " KB"

// Kept clips (newest first) in runs of the local day they were made, each
// with its day's heading as seen `now` (ms since 1970): Today, Yesterday, or
// the date. A clip without its time of making goes under Earlier.
@send external localeDate: (Date.t, Nullable.t<string>, {..}) => string = "toLocaleDateString"
let clipsByDay = (kept: array<KioskHost.keptClip>, ~now: float) => {
  let dayOf = (ms: float) => Date.fromTime(ms)->Date.toDateString
  let yesterday = {
    let date = Date.fromTime(now)
    date->Date.setDate(date->Date.getDate - 1)
    date->Date.toDateString
  }
  let heading = (kept: KioskHost.keptClip) =>
    switch kept.clip.createdAt {
    | Some(ms) if dayOf(ms) == dayOf(now) => Lingui.UtilString.t`Today`
    | Some(ms) if dayOf(ms) == yesterday => Lingui.UtilString.t`Yesterday`
    | Some(ms) =>
      Date.fromTime(ms)->localeDate(Nullable.undefined, {"weekday": "long", "month": "long", "day": "numeric"})
    | None => Lingui.UtilString.t`Earlier`
    }
  kept->Array.reduce([], (days: array<(string, array<KioskHost.keptClip>)>, clip) => {
    let day = heading(clip)
    switch days->Array.at(-1) {
    | Some((last, clips)) if last == day =>
      days->Array.slice(~start=0, ~end=-1)->Array.concat([(last, clips->Array.concat([clip]))])
    | _ => days->Array.concat([(day, [clip])])
    }
  })
}

// Seconds as m:ss (to the nearest second).
let formatClock = (seconds: float) => {
  let total = Math.round(Math.max(0., seconds))->Float.toInt
  (total / 60)->Int.toString ++ ":" ++ (total->mod(60))->Int.toString->String.padStart(2, "0")
}

type storedRules = {on: bool, level: string, minHeat: float}
let autoRalliesJson = (rules: KioskHost.autoRallies) =>
  JSON.stringifyAny({
    "on": rules.on,
    "level": rules.level == KioskHost.EveryRally ? "every" : "hot",
    "minHeat": rules.minHeat,
  })->Option.getOr("")
let autoRalliesOfJson = (raw: string): option<KioskHost.autoRallies> =>
  try {
    let stored: storedRules = JSON.parseExn(raw)->Obj.magic
    switch (stored.level, Js.typeof(stored.on), Js.typeof(stored.minHeat)) {
    | ("every" | "hot", "boolean", "number") =>
      Some({
        on: stored.on,
        level: stored.level == "hot" ? KioskHost.HotRallies : KioskHost.EveryRally,
        minHeat: clampMinHeat(stored.minHeat),
      })
    | _ => None
    }
  } catch {
  | _ => None
  }


@val @scope("localStorage") external getStoredItem: string => Nullable.t<string> = "getItem"
@val @scope("localStorage") external setStoredItem: (string, string) => unit = "setItem"
@val @scope("localStorage") external removeStoredItem: string => unit = "removeItem"

open Lingui.Util

let liveActionKey = action =>
  switch action {
  | RallyClip => "rally-clip"
  | Challenge => "challenge"
  }

let liveActionName = action =>
  switch action {
  | RallyClip => t`Clip last rally`
  | Challenge => t`Challenge`
  }

let liveActionDescription = action =>
  switch action {
  | RallyClip => t`Create a clean, shareable clip from the rolling video buffer.`
  | Challenge => t`Overlay detected bounces on the buffered footage and replay any of them.`
  }

let analysisModeKey = mode =>
  switch mode {
  | DropShot => "drop-shot"
  | ServeSpeed => "serve-speed"
  }

let analysisModeName = mode =>
  switch mode {
  | DropShot => t`Drop shot analysis`
  | ServeSpeed => t`Serve speed analysis`
  }

let analysisModeDescription = mode =>
  switch mode {
  | DropShot => t`Track drop-shot placement and reveal landing patterns.`
  | ServeSpeed => t`Measure serve speed and review the detected serve clip.`
  }

let analysisModeHelper = mode =>
  switch mode {
  | DropShot => t`End the session when you have collected enough shots.`
  | ServeSpeed => t`Capture several serves, then end to view the result.`
  }

// Icons the shared Lucide bindings lack (the design's).
module Icons = {
  module LayoutGrid = {
    @module("lucide-react") @react.component
    external make: (~size: int=?, ~className: string=?, ~\"aria-hidden": string=?) => React.element =
      "LayoutGrid"
  }
  module Undo2 = {
    @module("lucide-react") @react.component
    external make: (~size: int=?, ~className: string=?, ~\"aria-hidden": string=?) => React.element = "Undo2"
  }
  module Delete = {
    @module("lucide-react") @react.component
    external make: (~size: int=?, ~className: string=?, ~\"aria-hidden": string=?) => React.element = "Delete"
  }
}

module ModeCard = {
  @react.component
  let make = (~mode: analysisMode, ~selected: bool, ~onSelect: analysisMode => unit) => {
    let icon = switch mode {
    | DropShot => <Lucide.Target \"aria-hidden"="true" size=30 strokeWidth=2.2 />
    | ServeSpeed => <Lucide.Activity \"aria-hidden"="true" size=30 strokeWidth=2.2 />
    }
    <button
      type_="button"
      onClick={_ => onSelect(mode)}
      ariaPressed={selected ? #"true" : #"false"}
      className={cx([
        "flex min-h-32 w-full items-center gap-5 rounded-2xl border-2 p-5 text-left transition-[background-color,border-color,transform] duration-150 ease-out active:translate-y-1",
        selected
          ? "border-kiosk-accent bg-kiosk-accent text-kiosk-bg"
          : "border-kiosk-border bg-kiosk-surface text-white active:bg-kiosk-raised",
      ])}>
      <span
        className={cx([
          "flex h-16 w-16 shrink-0 items-center justify-center border-2",
          selected ? "border-kiosk-bg/30" : "border-kiosk-border bg-kiosk-raised",
        ])}>
        icon
      </span>
      <span className="min-w-0">
        <span className="block text-xl font-extrabold leading-tight"> {analysisModeName(mode)} </span>
        <span
          className={cx([
            "mt-2 block text-sm leading-5",
            selected ? "text-kiosk-bg/70" : "text-kiosk-muted",
          ])}>
          {analysisModeDescription(mode)}
        </span>
      </span>
    </button>
  }
}

module LiveFeed = {
  // `native`: the host draws the feed itself, under the see-through page
  // (KioskHost.Native) — nothing is rendered here.
  // The camera picture filling its box, letterboxed (object-contain): the
  // court overlays assume the whole frame is visible, so it is never cropped.
  // No stream (test mode) shows a placeholder court.
  @react.component
  let make = (~stream: option<UserMedia.t>, ~native: bool=false) => {
    let videoRef = React.useRef(Nullable.null)
    React.useEffect1(() => {
      switch videoRef.current->Nullable.toOption {
      | Some(video) =>
        video->UserMedia.setSrcObject(
          switch stream {
          | Some(stream) => Nullable.make(stream)
          | None => Nullable.null
          },
        )
      | None => ()
      }
      None
    }, [stream])
    switch (native, stream) {
    | (true, _) => React.null
    | (false, Some(_)) =>
      <video
        ref={ReactDOM.Ref.domRef(videoRef)}
        autoPlay=true
        muted=true
        playsInline=true
        className="absolute inset-0 h-full w-full bg-black object-contain"
      />
    | (false, None) =>
      <div className="absolute inset-0 overflow-hidden bg-kiosk-court">
        <div className="absolute inset-x-[8%] bottom-[-10%] top-[19%] [perspective:600px]">
          <div
            className="relative h-full w-full [transform:rotateX(58deg)] border-[3px] border-white/70 bg-kiosk-courtLight">
            <span className="absolute inset-y-0 left-1/2 w-[2px] -translate-x-1/2 bg-white/65" />
            <span className="absolute inset-x-0 top-1/2 h-[2px] -translate-y-1/2 bg-white/65" />
            <span className="absolute inset-y-0 left-1/4 w-[2px] bg-white/45" />
            <span className="absolute inset-y-0 right-1/4 w-[2px] bg-white/45" />
          </div>
        </div>
        <div className="absolute left-[18%] top-[41%] h-16 w-7 rounded-full bg-kiosk-bg/80 shadow-xl" />
        <div className="absolute right-[20%] top-[35%] h-20 w-8 rounded-full bg-kiosk-bg/80 shadow-xl" />
        <div
          className="absolute right-[34%] top-[57%] h-3 w-3 rounded-full bg-kiosk-accent shadow-[0_0_0_4px_rgba(198,255,61,0.18)]"
        />
      </div>
    }
  }
}

module CameraView = {
  // An analysis session's feed with its recording badge and session label.
  @react.component
  let make = (~sessionLabel: React.element, ~elapsed: int, ~stream: option<UserMedia.t>) => {
    let minutes = (elapsed / 60)->Int.toString->String.padStart(2, "0")
    let seconds = (elapsed->mod(60))->Int.toString->String.padStart(2, "0")
    // Fills whatever area the session layout gives it (no min-height with a
    // stream, so it can never push the controls below off screen).
    <div
      className={cx([
        "relative h-full w-full overflow-hidden border-2 border-kiosk-border",
        stream->Option.isSome ? "bg-black" : "min-h-[330px]",
      ])}>
      <LiveFeed stream />
      <div className="absolute inset-x-0 top-0 flex items-center justify-between p-4 sm:p-5">
        <div
          className="flex min-h-12 items-center gap-2 border border-white/20 bg-kiosk-bg/90 px-4 font-mono text-xs font-semibold text-white backdrop-blur-sm">
          <Lucide.Camera \"aria-hidden"="true" size=16 />
          {React.string("COURT CAM 01")}
        </div>
        <div
          className="flex min-h-12 items-center gap-2 border border-white/20 bg-kiosk-bg/90 px-4 font-mono text-xs font-semibold text-white">
          <Lucide.Circle \"aria-hidden"="true" className="fill-red-500 text-red-500" size=10 />
          {React.string("REC · " ++ minutes ++ ":" ++ seconds)}
        </div>
      </div>
      <div
        className="absolute bottom-4 left-4 right-4 flex items-end justify-between sm:bottom-5 sm:left-5 sm:right-5">
        <div className="border-l-4 border-kiosk-accent bg-kiosk-bg/90 px-4 py-3 backdrop-blur-sm">
          <p className="text-xs font-medium text-kiosk-muted"> {t`ACTIVE SESSION`} </p>
          <p className="mt-0.5 font-bold text-white"> sessionLabel </p>
        </div>
        <div
          className="hidden border border-white/20 bg-kiosk-bg/90 px-3 py-2 text-xs text-white/80 sm:block">
          {React.string("1080p · 60 FPS")}
        </div>
      </div>
    </div>
  }
}

module VideoMock = {
  // TODO(kiosk): replace with a real clip player once clips exist.
  @react.component
  let make = (~label: React.element, ~playLabel: string) => {
    <div className="relative aspect-video overflow-hidden border-2 border-kiosk-border bg-kiosk-court">
      <span className="absolute inset-y-[12%] left-1/2 w-0.5 bg-white/50" />
      <span className="absolute inset-x-[10%] top-1/2 h-0.5 bg-white/50" />
      <button
        type_="button"
        ariaLabel=playLabel
        className="absolute left-1/2 top-1/2 flex h-20 w-20 -translate-x-1/2 -translate-y-1/2 items-center justify-center border-4 border-white bg-kiosk-bg/90 text-white transition-[background-color,transform] duration-150 ease-out active:-translate-y-[46%] active:bg-kiosk-accent active:text-kiosk-bg">
        <Lucide.Play \"aria-hidden"="true" className="ml-1 fill-current" size=31 />
      </button>
      <span
        className="absolute bottom-3 left-3 border border-white/30 bg-kiosk-bg/90 px-3 py-2 text-xs font-semibold text-white">
        label
      </span>
    </div>
  }
}

module AutoClipReplay = {
  // The heat timeline an AUTO clip was cut from, under its playback: all on
  // the stream clock, with a playhead that follows the clip's video. Answers "did the detection see the heated moment" (the
  // rolling heat rises while it plays) vs "did the clip miss it" (the heat
  // rose outside the delivered range, or the start had left the ring).
  @get external currentTime: Dom.element => float = "currentTime"
  @set external setCurrentTime: (Dom.element, float) => unit = "currentTime"
  @val external requestAnimationFrame: (float => unit) => int = "requestAnimationFrame"
  @val external cancelAnimationFrame: int => unit = "cancelAnimationFrame"
  type rect = {left: float, width: float}
  @send external getBoundingClientRect: Dom.element => rect = "getBoundingClientRect"
  // Download the debug record as JSON. The file is made ON CLICK (an object
  // URL made at mount and revoked on unmount dies under StrictMode's
  // mount/unmount/mount, cancelling the download) and revoked a minute later.
  let downloadJson: ('a, string) => unit = %raw(`(value, filename) => {
    const url = URL.createObjectURL(
      new Blob([JSON.stringify(value, null, 1)], { type: "application/json" }));
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 60000);
  }`)

  // Chart geometry (SVG user units).
  let chartW = 1000.
  let chartH = 190.
  let padX = 16.
  let plotTop = 24.
  let plotH = 120.

  @react.component
  let make = (~clip: clipState, ~debug: autoClipDebug, ~videoRef: React.ref<Nullable.t<Dom.element>>) => {
    let chartRef = React.useRef(Nullable.null)
    let (now, setNow) = React.useState(() => 0.)
    React.useEffect0(() => {
      let handle = ref(None)
      let rec tick = _ => {
        switch videoRef.current->Nullable.toOption {
        | Some(el) => {
            let t = el->currentTime
            setNow(previous => Math.abs(previous -. t) > 0.01 ? t : previous)
          }
        | None => ()
        }
        handle := Some(requestAnimationFrame(tick))
      }
      handle := Some(requestAnimationFrame(tick))
      Some(() => handle.contents->Option.forEach(cancelAnimationFrame))
    })
    let saveDebug = () =>
      downloadJson(
        {
          "kind": "kiosk-auto-clip-debug",
          "clipCapturedAt": clip.capturedAt,
          "clipDurationSeconds": clip.durationSeconds,
          "debug": debug,
        },
        "courtside-autoclip-debug-" ++ Date.now()->Float.toString ++ ".json",
      )

    let samples = debug.samples
    let firstT = samples->Array.get(0)->Option.mapOr(debug.requestedStart, s => s.t)
    let t0 = Math.min(firstT, Math.min(debug.requestedStart, debug.clipStart)) -. 1.
    let t1 = Math.max(debug.decidedAt, debug.clipEnd) +. 1.
    let x = t => padX +. (t -. t0) /. Math.max(t1 -. t0, 0.1) *. (chartW -. 2. *. padX)
    let y = v => plotTop +. (1. -. Math.min(1., Math.max(0., v))) *. plotH
    let fmt = v => v->Float.toFixed(~digits=1)
    let playT = debug.clipStart +. now
    let polyline = (value: heatSample => float) =>
      samples->Array.map(s => fmt(x(s.t)) ++ "," ++ fmt(y(value(s))))->Array.join(" ")
    // The reading covering the playhead: the first window ending at or after it.
    let atPlayhead =
      samples->Array.find(s => s.t >= playT)->Option.orElse(samples->Array.last)
    let rel = t => {
      let d = t -. debug.clipStart
      (d >= 0. ? "+" : "−") ++ Math.abs(d)->Float.toFixed(~digits=1) ++ " s"
    }
    let startLost = debug.clipStart > debug.requestedStart +. 0.5
    let endShort = debug.clipEnd < debug.requestedEnd -. 0.5
    let latency = debug.decidedAt -. debug.requestedEnd
    let seekTo = (clientX: float) =>
      switch (chartRef.current->Nullable.toOption, videoRef.current->Nullable.toOption) {
      | (Some(chart), Some(video)) => {
          let r = chart->getBoundingClientRect
          let u = (clientX -. r.left) /. Math.max(r.width, 1.) *. chartW
          let t = t0 +. (u -. padX) /. (chartW -. 2. *. padX) *. (t1 -. t0)
          video->setCurrentTime(Math.max(0., Math.min(clip.durationSeconds, t -. debug.clipStart)))
        }
      | _ => ()
      }

    <div className="mb-4 border-2 border-kiosk-border bg-kiosk-bg p-3">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <p className="font-mono text-xs font-semibold text-kiosk-muted"> {t`HEAT DEBUG`} </p>
        <button
          type_="button"
          onClick={_ => saveDebug()}
          className="font-mono text-xs font-semibold text-kiosk-accent underline">
          {t`Download debug JSON`}
        </button>
      </div>
      <svg
        ref={ReactDOM.Ref.domRef(chartRef)}
        viewBox={"0 0 " ++ fmt(chartW) ++ " " ++ fmt(chartH)}
        className="mt-2 w-full cursor-crosshair"
        onClick={event => seekTo(ReactEvent.Mouse.clientX(event)->Int.toFloat)}>
        // Delivered clip range.
        <rect
          x={fmt(x(debug.clipStart))}
          y={fmt(plotTop)}
          width={fmt(Math.max(0., x(debug.clipEnd) -. x(debug.clipStart)))}
          height={fmt(plotH)}
          fill="#bef264"
          fillOpacity="0.10"
        />
        // "Hot" phase stretches (each reading covers back to the previous one).
        {samples
        ->Array.mapWithIndex((s, i) =>
          s.hot
            ? {
                let from = i > 0 ? (samples->Array.getUnsafe(i - 1)).t : s.t -. 1.
                <rect
                  key={"hot" ++ i->Int.toString}
                  x={fmt(x(from))}
                  y={fmt(plotTop)}
                  width={fmt(Math.max(1., x(s.t) -. x(from)))}
                  height={fmt(plotH)}
                  fill="#ef4444"
                  fillOpacity="0.16"
                />
              }
            : React.null
        )
        ->React.array}
        <line
          x1={fmt(padX)} y1={fmt(y(0.))} x2={fmt(chartW -. padX)} y2={fmt(y(0.))} stroke="#ffffff" strokeOpacity="0.25"
        />
        <polyline
          points={polyline(s => s.threshold)}
          fill="none"
          stroke="#f87171"
          strokeWidth="1.5"
          strokeDasharray="6 5"
        />
        <polyline points={polyline(s => s.heat)} fill="none" stroke="#ffffff" strokeOpacity="0.45" strokeWidth="1.5" />
        <polyline points={polyline(s => s.avg)} fill="none" stroke="#bef264" strokeWidth="3" strokeLinejoin="round" />
        {samples
        ->Array.mapWithIndex((s, i) =>
          <circle key={"s" ++ i->Int.toString} cx={fmt(x(s.t))} cy={fmt(y(s.avg))} r="3" fill="#bef264" />
        )
        ->React.array}
        // Requested span (what the server asked for).
        {[("requested start", debug.requestedStart), ("requested end", debug.requestedEnd)]
        ->Array.map(((label, t)) =>
          <g key=label>
            <line
              x1={fmt(x(t))}
              y1={fmt(plotTop -. 8.)}
              x2={fmt(x(t))}
              y2={fmt(plotTop +. plotH)}
              stroke="#ffffff"
              strokeWidth="1.5"
              strokeDasharray="3 4"
            />
          </g>
        )
        ->React.array}
        <text x={fmt(x(debug.requestedStart))} y="12" fill="#ffffff" fontSize="12" fontFamily="monospace">
          {React.string("requested ▸")}
        </text>
        // When the decision arrived.
        <line
          x1={fmt(x(debug.decidedAt))}
          y1={fmt(plotTop -. 8.)}
          x2={fmt(x(debug.decidedAt))}
          y2={fmt(plotTop +. plotH)}
          stroke="#fbbf24"
          strokeWidth="2"
        />
        <text
          x={fmt(x(debug.decidedAt) -. 4.)}
          y="12"
          fill="#fbbf24"
          fontSize="12"
          fontFamily="monospace"
          textAnchor="end">
          {React.string("decided")}
        </text>
        // Playhead.
        <line
          x1={fmt(x(playT))}
          y1={fmt(plotTop -. 4.)}
          x2={fmt(x(playT))}
          y2={fmt(plotTop +. plotH +. 4.)}
          stroke="#ffffff"
          strokeWidth="2.5"
        />
        // Axis: seconds from the clip's first frame.
        // ("decided" is labelled at the top; on the axis it collided with the clip end.)
        {[debug.clipStart, debug.clipEnd]
        ->Array.mapWithIndex((t, i) =>
          <text
            key={"ax" ++ i->Int.toString}
            x={fmt(x(t))}
            y={fmt(plotTop +. plotH +. 20.)}
            fill="#9ca3af"
            fontSize="12"
            fontFamily="monospace"
            textAnchor="middle">
            {React.string(rel(t))}
          </text>
        )
        ->React.array}
        <text x={fmt(padX)} y={fmt(chartH -. 8.)} fill="#9ca3af" fontSize="11" fontFamily="monospace">
          {React.string(
            "green: rolling heat  white: window heat  red dashed: threshold  red shade: hot  green shade: clip",
          )}
        </text>
      </svg>
      <p className="mt-2 font-mono text-xs text-white">
        {React.string(
          switch atPlayhead {
          | Some(s) =>
            "@ " ++
            rel(playT) ++
            " · heat " ++
            s.heat->Float.toFixed(~digits=2) ++
            " · rolling " ++
            s.avg->Float.toFixed(~digits=2) ++
            " / " ++
            s.threshold->Float.toFixed(~digits=2) ++
            (s.hot ? " · HOT" : "") ++
            " · " ++
            s.exchanges->Int.toString ++
            " exchanges" ++
            s.speed->Option.mapOr("", v => " · " ++ v->Float.toFixed(~digits=1) ++ " m/s") ++
            " · reply latency " ++
            (s.receivedAt -. s.t)->Float.toFixed(~digits=1) ++
            " s (server " ++
            s.processingS->Float.toFixed(~digits=1) ++ " s)"
          | None => "no heat readings recorded"
          },
        )}
      </p>
      <p className="mt-1 font-mono text-xs text-kiosk-muted">
        {React.string(
          "requested " ++
          rel(debug.requestedStart) ++
          " → " ++
          rel(debug.requestedEnd) ++
          " (" ++
          (debug.requestedEnd -. debug.requestedStart)->Float.toFixed(~digits=1) ++
          " s) · delivered " ++
          rel(debug.clipStart) ++
          " → " ++
          rel(debug.clipEnd) ++
          " · decided " ++
          latency->Float.toFixed(~digits=1) ++ " s after the span ended",
        )}
      </p>
      {startLost
        ? <p className="mt-1 font-mono text-xs font-semibold text-red-300">
            {React.string(
              "START LOST: the requested start had already left the buffer — " ++
              (debug.clipStart -. debug.requestedStart)->Float.toFixed(~digits=1) ++
              " s of the rally's beginning is missing.",
            )}
          </p>
        : React.null}
      {endShort
        ? <p className="mt-1 font-mono text-xs font-semibold text-amber-300">
            {React.string(
              "END SHORT: the buffer ended " ++
              (debug.requestedEnd -. debug.clipEnd)->Float.toFixed(~digits=1) ++ " s before the requested end.",
            )}
          </p>
        : React.null}
    </div>
  }
}

module ControlButton = {
  // The playback screens' pill (the design's ChallengeControlButton): an icon
  // with its label, or the icon alone (`compact`; the label stays for screen
  // readers).
  @react.component
  let make = (
    ~label: string,
    ~icon: React.element,
    ~onClick: unit => unit,
    ~active: bool=false,
    ~compact: bool=false,
    // Icon-only below the sm breakpoint, labelled above it.
    ~compactOnMobile: bool=false,
    ~disabled: bool=false,
  ) =>
    <button
      type_="button"
      onClick={_ => onClick()}
      disabled
      ariaLabel=label
      ariaPressed={active ? #"true" : #"false"}
      className={cx([
        "flex min-h-14 items-center justify-center gap-2 whitespace-nowrap rounded-full border-2 px-4 font-semibold transition-[background-color,border-color,transform] duration-150 ease-out active:translate-y-1 disabled:cursor-not-allowed disabled:opacity-40 disabled:active:translate-y-0",
        active
          ? "border-kiosk-accent bg-kiosk-accent/15 text-kiosk-accent"
          : "border-white/30 bg-white/5 text-white",
        compact || compactOnMobile ? "min-w-14" : "",
      ])}>
      icon
      <span className={compact ? "sr-only" : compactOnMobile ? "sr-only sm:not-sr-only" : ""}>
        {React.string(label)}
      </span>
    </button>
}

module Cover = {
  // How playback opens over the live view — the native apps' presentation
  // (SwiftUI .fullScreenCover): the screen slides up from the bottom edge
  // while the live view stays put underneath, and slides back down when
  // dismissed. iOS's sheet curve; instant under reduce-motion.
  @val external requestAnimationFrame: (float => unit) => int = "requestAnimationFrame"
  type mediaQueryList = {matches: bool}
  @val @scope("window") external matchMedia: string => mediaQueryList = "matchMedia"
  let slideMs = 500

  // `children` is handed `close(andThen)`: slide down, then run `andThen`.
  @react.component
  let make = (~label: string, ~children: ((unit => unit) => unit) => React.element) => {
    let (raised, setRaised) = React.useState(() => false)
    let closing = React.useRef(false)
    React.useEffect0(() => {
      // Paint once at the bottom edge, then rise (two frames: the first can
      // run before the starting position is on screen).
      let _ = requestAnimationFrame(_ => {
        let _ = requestAnimationFrame(_ => setRaised(_ => true))
      })
      None
    })
    let close = (andThen: unit => unit) =>
      if !closing.current {
        closing.current = true
        if matchMedia("(prefers-reduced-motion: reduce)").matches {
          andThen()
        } else {
          setRaised(_ => false)
          let _ = setTimeout(andThen, slideMs)
        }
      }
    <section
      role="dialog"
      ariaLabel=label
      className={cx([
        "absolute inset-0 z-50 overflow-clip bg-black transition-transform duration-500 [transition-timing-function:cubic-bezier(0.32,0.72,0,1)] motion-reduce:transition-none",
        raised ? "translate-y-0" : "translate-y-full",
      ])}>
      {children(close)}
    </section>
  }
}

// Check call's rallies: the one on screen when it is not among the reviews
// (the rally in play, or the last seconds), then the reviews, newest first —
// each with its number in the session (`number`: the rallies ended so far
// count them; the one in play is the next).
type rallyChoice = {label: string, number: option<int>, inPlay: bool, review: challengeState}
let rallyChoices = (
  ~current: challengeState,
  ~reviews: array<challengeState>,
  ~number: challengeState => option<int>,
  ~ended: int,
): array<rallyChoice> => {
  let listed = reviews->Array.some(r => r.clip.url == current.clip.url)
  let inPlay = current.focus->Option.isSome
  let extra = listed
    ? []
    : [
        {
          label: inPlay ? Lingui.UtilString.t`This rally` : Lingui.UtilString.t`Last seconds`,
          number: inPlay ? Some(ended + 1) : None,
          inPlay,
          review: current,
        },
      ]
  extra->Array.concat(
    reviews->Array.mapWithIndex((review, i) => {
      label: i == 0 ? Lingui.UtilString.t`Last rally` : Lingui.UtilString.t`${(i + 1)->Int.toString} rallies ago`,
      number: number(review),
      inPlay: false,
      review,
    }),
  )
}

module ChallengeScreen = {
  // Check call, full screen (the design's check call sheet): a rally's clip
  // with the tracker's paths and ground bounces drawn over it. The bar holds
  // the rally's timeline — a marker per bounce, the loop window around the
  // chosen one — between arrows to the rallies before and after it, and the
  // transport; Zoom and Overlay sit above it. It opens playing ±6 frames
  // around the bounce the call is about (a rally's last) at ½×, looping —
  // not paused on it: iOS WebKit shows no frame for a video that has never
  // played (black, or its first frame, under the bounce's overlay).
  // Tap the video to hide every control; drag the header down to close.
  @send external play: Dom.element => promise<unit> = "play"
  @set external setCurrentTime: (Dom.element, float) => unit = "currentTime"
  @set external setPlaybackRate: (Dom.element, float) => unit = "playbackRate"
  @get external currentTime: Dom.element => float = "currentTime"
  @send external pause: Dom.element => unit = "pause"
  @get external isPaused: Dom.element => bool = "paused"
  @get external isEnded: Dom.element => bool = "ended"
  @get external isSeeking: Dom.element => bool = "seeking"
  @val external requestAnimationFrame: (float => unit) => int = "requestAnimationFrame"
  @val external cancelAnimationFrame: int => unit = "cancelAnimationFrame"

  // The frame on screen (requestVideoFrameCallback). WebKit reports a seek's
  // target as currentTime at once, but the picture changes only when the
  // decoder delivers that frame (a 4K seek takes ~0.4 s), so the overlay,
  // playhead and frame label follow the frame shown, not the time asked for.
  type frameMetadata = {mediaTime: float}
  @send
  external requestVideoFrameCallback: (Dom.element, (float, frameMetadata) => unit) => int =
    "requestVideoFrameCallback"
  @send external cancelVideoFrameCallback: (Dom.element, int) => unit = "cancelVideoFrameCallback"
  let hasFrameCallback: Dom.element => bool = %raw(`el => typeof el.requestVideoFrameCallback === "function"`)

  type domRect = {width: float, height: float}
  @send external getBoundingClientRect: Dom.element => domRect = "getBoundingClientRect"

  // Icons the shared Lucide bindings lack.
  module ChevronsLeft = {
    @module("lucide-react") @react.component
    external make: (~size: int=?, ~className: string=?, ~\"aria-hidden": string=?) => React.element =
      "ChevronsLeft"
  }
  module ChevronsRight = {
    @module("lucide-react") @react.component
    external make: (~size: int=?, ~className: string=?, ~\"aria-hidden": string=?) => React.element =
      "ChevronsRight"
  }
  module ZoomOut = {
    @module("lucide-react") @react.component
    external make: (~size: int=?, ~className: string=?, ~\"aria-hidden": string=?) => React.element =
      "ZoomOut"
  }

  let zoomFactor = 2.6

  // CSS transform that magnifies around a clip-space point: map the point's
  // letterboxed display position to the container centre under scale(k).
  // Applied to a wrapper holding BOTH the video and the overlay SVG, so the
  // drawn arcs/markers stay glued to the pixels at any zoom.
  let zoomTransformFor = (
    rect: domRect,
    frameW: float,
    frameH: float,
    (px, py): (float, float),
  ): string => {
    let scale = Math.min(rect.width /. frameW, rect.height /. frameH)
    let ox = (rect.width -. frameW *. scale) /. 2.
    let oy = (rect.height -. frameH *. scale) /. 2.
    let dx = ox +. px *. scale // the bounce's display position, container coords
    let dy = oy +. py *. scale
    let tx = rect.width /. 2. -. dx *. zoomFactor
    let ty = rect.height /. 2. -. dy *. zoomFactor
    "translate(" ++
    tx->Float.toFixed(~digits=1) ++
    "px, " ++
    ty->Float.toFixed(~digits=1) ++
    "px) scale(" ++
    zoomFactor->Float.toString ++
    ")"
  }

  // The ball's overlay position at time ``t``: the path segment containing
  // ``t``, linearly interpolated (paths are 30Hz samples of the fitted arcs,
  // so lerp error is sub-pixel).
  let ballAt = (paths: array<array<Tails.pathPoint>>, t: float): option<(float, float)> =>
    paths
    ->Array.find(path =>
      switch (path->Array.get(0), path->Array.get(path->Array.length - 1)) {
      | (Some(first), Some(last)) => first.t <= t && t <= last.t
      | _ => false
      }
    )
    ->Option.flatMap(path => {
      let index = ref(0)
      while (
        index.contents < path->Array.length - 2 &&
          (path->Array.getUnsafe(index.contents + 1)).t < t
      ) {
        index := index.contents + 1
      }
      switch (path->Array.get(index.contents), path->Array.get(index.contents + 1)) {
      | (Some(a), Some(b)) => {
          let span = b.t -. a.t
          let f = span <= 0. ? 0. : (t -. a.t) /. span
          Some((a.x +. (b.x -. a.x) *. f, a.y +. (b.y -. a.y) *. f))
        }
      | _ => None
      }
    })

  // A moment on the wall clock, to the second.
  let wallClock = (ms: float) => {
    let at = Date.fromTime(ms)
    let pad = n => n->Int.toString->String.padStart(2, "0")
    pad(at->Date.getHours) ++ ":" ++ pad(at->Date.getMinutes) ++ ":" ++ pad(at->Date.getSeconds)
  }

  // Whether a pointer went down on a button (the header's close does not start a drag).
  let onButton: ReactEvent.Pointer.t => bool = %raw(`e => !!(e.target && e.target.closest && e.target.closest("button"))`)

  // The rally's timeline: drag to scrub (pausing), a marker per bounce (tap
  // to replay it), the loop window around the chosen one, the playhead; under
  // the markers, each kitchen hit — a paddle contact from inside a kitchen (tap to
  // go to it).
  module Timeline = {
    @react.component
    let make = (
      ~label: string,
      ~bounces: array<Tails.bounce>,
      ~at: Tails.bounce => float, // a bounce's time in the video
      ~kitchen: array<Tails.kitchenHit>,
      ~toVideo: float => float, // an analysis time in the video
      ~duration: float,
      ~now: float,
      ~selected: option<int>,
      ~loop: option<(float, float)>,
      ~onSeek: float => unit,
      ~onStep: int => unit,
      ~onSelect: int => unit,
    ) => {
      let pct = t => (Math.max(0., Math.min(1., t /. duration)) *. 100.)->Float.toFixed(~digits=2) ++ "%"
      let seekAt = e => {
        let rect = PinchZoom.getBoundingClientRect(PinchZoom.currentTarget(e))
        let f = (PinchZoom.clientX(e) -. rect.left) /. Math.max(rect.width, 1.)
        onSeek(Math.max(0., Math.min(1., f)) *. duration)
      }
      <div className="relative h-14 min-w-0 flex-1 rounded-full border-2 border-white/30 bg-white/5 px-4 sm:px-8">
        <div
          role="slider"
          tabIndex=0
          ariaLabel=label
          ariaValuemin=0.
          ariaValuemax=duration
          ariaValuenow=now
          onPointerDown={e => {
            PinchZoom.capture(e)
            seekAt(e)
          }}
          onPointerMove={e =>
            if ReactEvent.Pointer.buttons(e) > 0 {
              seekAt(e)
            }}
          onKeyDown={e =>
            switch ReactEvent.Keyboard.key(e) {
            | "ArrowLeft" => onStep(-1)
            | "ArrowRight" => onStep(1)
            | _ => ()
            }}
          className="relative h-full cursor-pointer touch-none">
          <div className="absolute inset-x-0 top-1/2 h-1 -translate-y-1/2 rounded-full bg-white/10" />
          {switch loop {
          | Some((start, stop)) =>
            <div
              className="absolute top-1/2 h-1 min-w-2 -translate-y-1/2 rounded-full bg-kiosk-accent/60"
              style={ReactDOM.Style.make(~left=pct(start), ~width=pct(stop -. start), ())}
            />
          | None => React.null
          }}
          <span
            ariaHidden=true
            className="pointer-events-none absolute inset-y-1.5 w-1 -translate-x-1/2 rounded-full bg-white"
            style={ReactDOM.Style.make(~left=pct(now), ())}
          />
          {kitchen
          ->Array.mapWithIndex((k, index) => {
            let at = toVideo(k.t)
            <button
              key={"kitchen-" ++ index->Int.toString}
              type_="button"
              onPointerDown={e => ReactEvent.Pointer.stopPropagation(e)}
              onClick={_ => onSeek(at)}
              ariaLabel={Lingui.UtilString.t`Go to kitchen hit ${(index + 1)->Int.toString} at ${at->Float.toFixed(
                  ~digits=1,
                )} seconds, ${(-.k.margin *. 100.)->Float.toFixed(~digits=0)} cm in the ${k.near
                  ? "near"
                  : "far"} kitchen`}
              style={ReactDOM.Style.make(~left=pct(at), ())}
              className="absolute bottom-0.5 size-3.5 -translate-x-1/2 rotate-45 rounded-[3px] bg-red-500 ring-1 ring-black/60 active:bg-red-300"
            />
          })
          ->React.array}
          {bounces
          ->Array.mapWithIndex((bounce, index) => {
            let active = selected == Some(index)
            <button
              key={index->Int.toString}
              type_="button"
              onPointerDown={e => ReactEvent.Pointer.stopPropagation(e)}
              onClick={_ => onSelect(index)}
              ariaLabel={Lingui.UtilString.t`Replay bounce ${(index + 1)->Int.toString} at ${at(bounce)->Float.toFixed(
                  ~digits=1,
                )} seconds`}
              ariaPressed={active ? #"true" : #"false"}
              style={ReactDOM.Style.make(~left=pct(at(bounce)), ())}
              className={cx([
                "absolute top-1/2 flex size-[30px] -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full text-sm font-extrabold tabular-nums transition-[background-color,color] duration-150 ease-out sm:size-12 sm:text-base",
                active
                  ? "bg-kiosk-accent text-kiosk-bg"
                  : "bg-kiosk-bg text-white ring-1 ring-white/25 active:bg-kiosk-surface",
              ])}>
              {React.int(index + 1)}
            </button>
          })
          ->React.array}
        </div>
      </div>
    }
  }

  // To the rally before or after this one.
  module RallyArrow = {
    @react.component
    let make = (~later: bool, ~choice: option<rallyChoice>, ~name: rallyChoice => string, ~onPick) =>
      <button
        type_="button"
        onClick={_ => choice->Option.forEach(c => onPick(c.review))}
        disabled={choice->Option.isNone}
        ariaLabel={switch (choice, later) {
        | (Some(c), false) => Lingui.UtilString.t`Previous rally: ${name(c)}`
        | (Some(c), true) => Lingui.UtilString.t`Next rally: ${name(c)}`
        | (None, false) => Lingui.UtilString.t`No earlier rally`
        | (None, true) => Lingui.UtilString.t`No later rally`
        }}
        className="flex h-14 w-10 shrink-0 flex-col items-center justify-center rounded-full border-2 border-white/30 bg-white/5 text-white transition-[background-color,opacity] duration-150 ease-out active:bg-white/15 disabled:opacity-30 sm:w-14">
        {later
          ? <ChevronsRight \"aria-hidden"="true" size=22 />
          : <ChevronsLeft \"aria-hidden"="true" size=22 />}
        {switch choice->Option.flatMap(c => c.number) {
        | Some(n) =>
          <span className="hidden font-mono text-[11px] font-semibold leading-none text-white/60 sm:block">
            {React.string("R" ++ n->Int.toString)}
          </span>
        | None => React.null
        }}
      </button>
  }

  // Zoom and Overlay, over the video above the bar.
  module ViewToggle = {
    @react.component
    let make = (~label: string, ~icon: React.element, ~active: bool, ~disabled: bool=false, ~onClick) =>
      <button
        type_="button"
        ariaPressed={active ? #"true" : #"false"}
        ariaLabel=label
        disabled
        onClick={_ => onClick()}
        className={cx([
          "flex size-12 flex-col items-center justify-center gap-0.5 rounded-full text-xs font-semibold transition-[background-color,color] duration-150 ease-out disabled:opacity-40 sm:h-14 sm:w-[5.5rem] sm:rounded-2xl",
          active ? "bg-kiosk-accent text-kiosk-bg" : "bg-black/75 text-white active:bg-black/90",
        ])}>
        icon
        <span className="hidden sm:inline"> {React.string(label)} </span>
      </button>
  }

  @react.component
  let make = (
    ~challenge: challengeState,
    // Check call's rallies to step between (rallyChoices, newest first).
    ~rallies: array<rallyChoice>=[],
    ~onPick: challengeState => unit=_ => (),
    ~onDone: unit => unit,
  ) => {
    let videoRef = React.useRef(Nullable.null)
    let playerRef = React.useRef(Nullable.null)
    // The bounce on screen: the one the call is about, else the clip's last.
    let (selected, setSelected) = React.useState(() =>
      challenge.focus->Option.orElse(KioskHost.lastBounce(challenge.bounces))
    )
    let (rate, setRate) = React.useState(() => 0.5)
    let (overlayOn, setOverlayOn) = React.useState(() => true)
    let (now, setNow) = React.useState(() => 0.)
    // The impact loop (±6 frames around the bounce): on from the start.
    let (looping, setLooping) = React.useState(() => selected->Option.isSome)
    let (zoomed, setZoomed) = React.useState(() => false)
    let (playing, setPlaying) = React.useState(() => false)
    let (zoomTransform, setZoomTransform) = React.useState(() => (None: option<string>))
    // Tap the video to hide every control and see the whole frame.
    let (chrome, setChrome) = React.useState(() => true)
    // Pinch to zoom (and pan) the replay; a double tap resets.
    let (pinch, setPinch) = React.useState(() => PinchZoom.identity)
    let pinchHandlers = PinchZoom.use(
      ~view=pinch,
      ~maxScale=8.,
      ~onChange=view => setPinch(_ => view),
      ~onTap=(_, _) => setChrome(shown => !shown),
    )
    // The header dragged down (px), and where the drag began (y, ms).
    let (pull, setPull) = React.useState(() => 0.)
    let pullStart = React.useRef(None)
    let duration = Math.max(challenge.clip.durationSeconds, 0.1)
    let loopHalf = 6. /. Math.max(challenge.fps, 1.)
    // Bounces/paths are in analysis time (frame / fps); the video plays on
    // its real capture timeline. All seeks, marker reveals and the riding
    // ball go through this mapping so they stay on the actual frame.
    let timeline = FrameTimeline.make(~frameTimes=challenge.clip.frameTimes, ~fps=challenge.fps)
    let toVideo = t => timeline->FrameTimeline.toVideo(t)
    let bounceAt = (bounce: Tails.bounce) => toVideo(bounce.t)
    let selectedBounce = selected->Option.flatMap(i => challenge.bounces->Array.get(i))
    let windowOf = (bounce: Tails.bounce) => (
      Math.max(0., toVideo(bounce.t -. loopHalf)),
      Math.min(duration, toVideo(bounce.t +. loopHalf)),
    )
    let loop = looping ? selectedBounce->Option.map(windowOf) : None
    // Read by the once-mounted frame tick.
    let loopWindow = React.useRef(loop)
    loopWindow.current = loop
    // The media time of the frame on screen (None: none presented yet, or no
    // frame callbacks — then currentTime stands in).
    let shownAt: React.ref<option<float>> = React.useRef(None)

    // The frame on screen, as each one is presented.
    React.useEffect0(() => {
      let pending = ref(None)
      switch videoRef.current->Nullable.toOption {
      | Some(el) if hasFrameCallback(el) => {
          let rec onFrame = (_, meta: frameMetadata) => {
            shownAt.current = Some(meta.mediaTime)
            pending := Some(el->requestVideoFrameCallback(onFrame))
          }
          pending := Some(el->requestVideoFrameCallback(onFrame))
        }
      | _ => ()
      }
      Some(
        () =>
          switch (videoRef.current->Nullable.toOption, pending.contents) {
          | (Some(el), Some(id)) => el->cancelVideoFrameCallback(id)
          | _ => ()
          },
      )
    })

    // Track the frame shown at display rate for the overlay (timeupdate fires
    // only ~4Hz — too coarse for a riding ball marker): with frame callbacks,
    // only frames actually presented move it (nothing shown yet: it stays); a
    // playing loop goes round again past its window (or from before it) —
    // never while a seek is still landing (a new seek would restart it).
    React.useEffect1(() => {
      let handle = ref(None)
      let rec tick = _ => {
        switch videoRef.current->Nullable.toOption {
        | Some(el) => {
            let t = el->currentTime
            switch loopWindow.current {
            | Some((start, stop))
              if !(el->isPaused) && !(el->isSeeking) && (t >= stop || t < start -. 0.02) =>
              el->setCurrentTime(start)
            | _ => ()
            }
            let shown = hasFrameCallback(el) ? shownAt.current : Some(t)
            shown->Option.forEach(shown =>
              setNow(previous => Math.abs(previous -. shown) > 0.005 ? shown : previous)
            )
          }
        | None => ()
        }
        handle := Some(requestAnimationFrame(tick))
      }
      handle := Some(requestAnimationFrame(tick))
      Some(
        () =>
          switch handle.contents {
          | Some(id) => cancelAnimationFrame(id)
          | None => ()
          },
      )
    }, [])

    let withVideo = f => videoRef.current->Nullable.toOption->Option.forEach(f)
    let playFrom = (el, t) => {
      el->setPlaybackRate(rate)
      el->setCurrentTime(t)
      el->play->ignore
    }

    let retargetZoom = (bounce: Tails.bounce) =>
      switch playerRef.current->Nullable.toOption {
      | Some(el) => {
          let x = bounce.pixel->Array.get(0)->Option.getOr(0.)
          let y = bounce.pixel->Array.get(1)->Option.getOr(0.)
          setZoomTransform(_ => Some(
            zoomTransformFor(
              getBoundingClientRect(el),
              challenge.frameW->Int.toFloat,
              challenge.frameH->Int.toFloat,
              (x, y),
            ),
          ))
        }
      | None => ()
      }

    // A marker: replay from just before the bounce.
    let selectBounce = index =>
      challenge.bounces
      ->Array.get(index)
      ->Option.forEach(bounce => {
        setSelected(_ => Some(index))
        if zoomed {
          retargetZoom(bounce)
        }
        withVideo(el => playFrom(el, fst(windowOf(bounce))))
      })

    let seekTo = t =>
      withVideo(el => {
        el->pause
        el->setCurrentTime(t)
      })

    let stepBy = (frames: int) =>
      withVideo(el => {
        el->pause
        // Lands exactly on a real frame's timestamp, not a uniform 1/fps hop.
        el->setCurrentTime(
          Math.max(0., Math.min(duration, timeline->FrameTimeline.stepFrames(el->currentTime, frames))),
        )
      })
    let togglePlay = () =>
      withVideo(el =>
        if el->isPaused {
          el->setPlaybackRate(rate)
          if el->isEnded {
            el->setCurrentTime(loop->Option.mapOr(0., fst))
          }
          el->play->ignore
        } else {
          el->pause
        }
      )

    let cycleRate = () => {
      let next = rate == 1. ? 0.5 : rate == 0.5 ? 0.25 : 1.
      setRate(_ => next)
      withVideo(el => el->setPlaybackRate(next))
    }

    let toggleZoom = () =>
      switch selectedBounce {
      | Some(bounce) =>
        if zoomed {
          setZoomed(_ => false)
          setZoomTransform(_ => None)
        } else {
          setZoomed(_ => true)
          retargetZoom(bounce)
        }
      | None => ()
      }

    // Opens playing its bounce's loop (else the clip from the start), as soon
    // as the video knows its length.
    let opened = React.useRef(false)
    let onLoaded = _ =>
      if !opened.current {
        opened.current = true
        withVideo(el => playFrom(el, selectedBounce->Option.mapOr(0., bounce => fst(windowOf(bounce)))))
      }
    // A paused seek after playback: WebKit paints the frame it lands on but
    // calls no frame callback for it — that frame is now the one shown.
    let onSeeked = _ =>
      withVideo(el =>
        if el->isPaused && shownAt.current->Option.isSome {
          shownAt.current = Some(el->currentTime)
        }
      )
    // The clip played out inside the loop's window: round again.
    let onEnded = _ =>
      switch loopWindow.current {
      | Some((start, _)) => withVideo(el => playFrom(el, start))
      | None => ()
      }

    // Rallies: newest first, so the one before this is further on.
    let index = rallies->Array.findIndex(c => c.review.clip.url == challenge.clip.url)
    let current = rallies->Array.get(index)
    let earlier = index >= 0 ? rallies->Array.get(index + 1) : None
    let later = index > 0 ? rallies->Array.get(index - 1) : None
    let rallyName = (c: rallyChoice) =>
      c.number->Option.mapOr(c.label, n => Lingui.UtilString.t`Rally ${n->Int.toString}`)
    let rallyLine = switch current {
    | Some(c) => {
        let name = rallyName(c)
        switch (later, c.number, c.inPlay) {
        | (None, Some(_), true) => Lingui.UtilString.t`${name} (in play)`
        | (None, Some(_), false) => Lingui.UtilString.t`${name} (latest)`
        | _ => name
        }
      }
    | None => challenge.focus->Option.isSome ? Lingui.UtilString.t`This rally` : Lingui.UtilString.t`Last seconds`
    }
    let title = switch (selected, selectedBounce) {
    | (Some(i), Some(bounce)) => {
        let at = challenge.clip.startedAt->Option.mapOr(challenge.clip.capturedAt, ms =>
          wallClock(ms +. bounceAt(bounce) *. 1000.)
        )
        Lingui.UtilString.t`Bounce ${(i + 1)->Int.toString} · ${at}`
      }
    | _ => rallyLine ++ " · " ++ challenge.clip.capturedAt
    }
    let frame = timeline->FrameTimeline.frameIndexAt(now)
    let frameLabel = switch selectedBounce {
    | Some(bounce) => {
        let offset = frame - timeline->FrameTimeline.frameIndexAt(bounceAt(bounce))
        "FRAME " ++ (offset >= 0 ? "+" : "−") ++ Math.Int.abs(offset)->Int.toString
      }
    | None => "FRAME " ++ frame->Int.toString
    }
    let rateLabel = rate == 1. ? "1x" : rate == 0.5 ? "0.5x" : "0.25x"
    let fade = cx([
      "transition-opacity duration-200 ease-out",
      chrome ? "opacity-100" : "pointer-events-none opacity-0",
    ])

    // Drag the header down past 140 px (or flick it) to close.
    let pullDown = e =>
      if !onButton(e) {
        PinchZoom.capture(e)
        pullStart.current = Some((PinchZoom.clientY(e), Date.now()))
      }
    let pullMove = e =>
      switch pullStart.current {
      | Some((y0, _)) => setPull(_ => Math.max(0., PinchZoom.clientY(e) -. y0))
      | None => ()
      }
    let pullEnd = e =>
      switch pullStart.current {
      | Some((y0, t0)) => {
          pullStart.current = None
          let dy = PinchZoom.clientY(e) -. y0
          if dy > 140. || dy /. Math.max(Date.now() -. t0, 1.) > 0.6 {
            onDone()
          } else {
            setPull(_ => 0.)
          }
        }
      | None => ()
      }

    <div
      className={cx([
        "relative h-full overflow-hidden bg-black",
        pull == 0. ? "transition-transform duration-200 ease-out" : "",
      ])}
      style={ReactDOM.Style.make(~transform="translateY(" ++ pull->Float.toString ++ "px)", ())}>
      // The video fills the screen; the controls float over it.
      <div
        ref={ReactDOM.Ref.domRef(playerRef)}
        className="absolute inset-0 touch-none overflow-hidden bg-black"
        onPointerDown=pinchHandlers.onPointerDown
        onPointerMove=pinchHandlers.onPointerMove
        onPointerUp=pinchHandlers.onPointerUp
        onPointerCancel=pinchHandlers.onPointerCancel>
        <div
          className="absolute inset-0 origin-top-left will-change-transform"
          style={switch (PinchZoom.zoomed(pinch), zoomTransform) {
          | (true, _) => ReactDOM.Style.make(~transform=PinchZoom.transform(pinch), ())
          | (false, Some(transform)) => ReactDOM.Style.make(~transform, ())
          | (false, None) => ReactDOM.Style.make()
          }}>
          <video
            ref={ReactDOM.Ref.domRef(videoRef)}
            src=challenge.clip.url
            playsInline=true
            muted=true
            preload="auto"
            onLoadedMetadata=onLoaded
            onEnded
            onPlay={_ => setPlaying(_ => true)}
            onPause={_ => setPlaying(_ => false)}
            onSeeked
            className="absolute inset-0 h-full w-full object-contain"
          />
          {overlayOn && challenge.paths->Array.length > 0
            ? <svg
                className="pointer-events-none absolute inset-0 h-full w-full"
                viewBox={"0 0 " ++
                challenge.frameW->Int.toString ++
                " " ++
                challenge.frameH->Int.toString}
                preserveAspectRatio="xMidYMid meet">
                {
                  // Highlight the ball WITHOUT painting over it: the frame is
                  // dimmed slightly except for a soft spotlight on the ball, a
                  // hollow ring sits OUTSIDE it, and the trail is cut where it
                  // crosses it — the real ball pixels are never covered.
                  let fw = challenge.frameW->Int.toFloat
                  let fh = challenge.frameH->Int.toFloat
                  let unit = Math.max(1., fw /. 1280.) // stroke widths scale with the clip
                  let ringR = Math.max(12., fw *. 0.012) // clear of a ~74mm ball at any zoom
                  let spotR = ringR *. 3.
                  let ball = ballAt(challenge.paths, timeline->FrameTimeline.toAnalysis(now))
                  let fmt = Float.toString
                  let fullRect = fill => <rect x="0" y="0" width={fmt(fw)} height={fmt(fh)} fill />
                  <>
                    <defs>
                      <radialGradient id="kiosk-ball-spot-grad">
                        <stop offset="0%" stopColor="#000000" />
                        <stop offset="50%" stopColor="#000000" />
                        <stop offset="100%" stopColor="#ffffff" />
                      </radialGradient>
                      <mask
                        id="kiosk-ball-spot"
                        maskUnits="userSpaceOnUse"
                        x="0"
                        y="0"
                        width={fmt(fw)}
                        height={fmt(fh)}>
                        {fullRect("#ffffff")}
                        {switch ball {
                        | Some((x, y)) =>
                          <circle cx={fmt(x)} cy={fmt(y)} r={fmt(spotR)} fill="url(#kiosk-ball-spot-grad)" />
                        | None => React.null
                        }}
                      </mask>
                      <mask
                        id="kiosk-ball-clear"
                        maskUnits="userSpaceOnUse"
                        x="0"
                        y="0"
                        width={fmt(fw)}
                        height={fmt(fh)}>
                        {fullRect("#ffffff")}
                        {switch ball {
                        | Some((x, y)) => <circle cx={fmt(x)} cy={fmt(y)} r={fmt(ringR)} fill="#000000" />
                        | None => React.null
                        }}
                      </mask>
                    </defs>
                    // Spotlight: everything but the ball's neighbourhood dims a
                    // little while the ball is being tracked.
                    <rect
                      x="0"
                      y="0"
                      width={fmt(fw)}
                      height={fmt(fh)}
                      fill="#000000"
                      opacity={ball->Option.isSome ? "0.35" : "0"}
                      mask="url(#kiosk-ball-spot)"
                      className="transition-opacity duration-200"
                    />
                    <g mask="url(#kiosk-ball-clear)">
                      {challenge.paths
                      ->Array.mapWithIndex((path, index) =>
                        <polyline
                          key={index->Int.toString}
                          points={path
                          ->Array.map(pt => pt.x->Float.toString ++ "," ++ pt.y->Float.toString)
                          ->Array.join(" ")}
                          fill="none"
                          stroke="#bef264"
                          strokeWidth={fmt(3. *. unit)}
                          strokeOpacity="0.55"
                        />
                      )
                      ->React.array}
                    </g>
                    {challenge.bounces
                    ->Array.mapWithIndex((bounce, index) =>
                      toVideo(bounce.t) <= now
                        ? {
                            let x = bounce.pixel->Array.get(0)->Option.getOr(0.)
                            let y = bounce.pixel->Array.get(1)->Option.getOr(0.)
                            let colour = selected == Some(index) ? "#ffffff" : "#4ade80"
                            // Label BELOW the ground mark: at the moment of
                            // impact the ball sits right on the contact pixel,
                            // and a label above it would cover the ball.
                            let footBottom =
                              bounce.footprint->Array.reduce(y, (acc, pt) =>
                                Math.max(acc, pt->Array.get(1)->Option.getOr(y))
                              )
                            let labelY = Math.max(footBottom, y +. 10. *. unit) +. 26. *. unit
                            <g key={index->Int.toString}>
                              {// The perspective-correct marker: the server projects a ground
                              // disc at the contact, so the ring foreshortens with depth.
                              bounce.footprint->Array.length >= 3
                                ? <polygon
                                    points={bounce.footprint
                                    ->Array.map(p =>
                                      p->Array.get(0)->Option.getOr(x)->Float.toString ++
                                      "," ++
                                      p->Array.get(1)->Option.getOr(y)->Float.toString
                                    )
                                    ->Array.join(" ")}
                                    fill="none"
                                    stroke=colour
                                    strokeWidth={fmt(3. *. unit)}
                                    strokeLinejoin="round"
                                  />
                                : <ellipse
                                    cx={fmt(x)}
                                    cy={fmt(y)}
                                    rx={fmt(26. *. unit)}
                                    ry={fmt(10. *. unit)}
                                    fill="none"
                                    stroke=colour
                                    strokeWidth={fmt(3. *. unit)}
                                  />}
                              <text
                                x={fmt(x)}
                                y={fmt(labelY)}
                                textAnchor="middle"
                                fill=colour
                                stroke="#000000"
                                strokeWidth={fmt(4. *. unit)}
                                paintOrder="stroke"
                                fontSize={fmt(22. *. unit)}
                                fontWeight="800"
                                fontFamily="monospace">
                                {React.string("bounce " ++ (index + 1)->Int.toString)}
                              </text>
                            </g>
                          }
                        : React.null
                    )
                    ->React.array}
                    // Kitchen hits, once reached: a red mark at the striker's
                    // deepest touch and how far inside the zone it was.
                    {challenge.kitchen
                    ->Array.mapWithIndex((k, index) =>
                      toVideo(k.t) <= now
                        ? {
                            let x = k.pixel->Array.get(0)->Option.getOr(0.)
                            let y = k.pixel->Array.get(1)->Option.getOr(0.)
                            <g key={"kitchen-" ++ index->Int.toString}>
                              <circle
                                cx={fmt(x)}
                                cy={fmt(y)}
                                r={fmt(9. *. unit)}
                                fill="#ef4444"
                                stroke="#000000"
                                strokeWidth={fmt(3. *. unit)}
                              />
                              <text
                                x={fmt(x)}
                                y={fmt(y +. 34. *. unit)}
                                textAnchor="middle"
                                fill="#ef4444"
                                stroke="#000000"
                                strokeWidth={fmt(4. *. unit)}
                                paintOrder="stroke"
                                fontSize={fmt(20. *. unit)}
                                fontWeight="800"
                                fontFamily="monospace">
                                {React.string(
                                  "kitchen hit " ++ (-.k.margin *. 100.)->Float.toFixed(~digits=0) ++ " cm",
                                )}
                              </text>
                            </g>
                          }
                        : React.null
                    )
                    ->React.array}
                    // The ball ring: hollow and wider than the ball, with a dark
                    // halo so it reads on light court paint and bright walls.
                    {switch ball {
                    | Some((x, y)) =>
                      <g>
                        <circle
                          cx={fmt(x)}
                          cy={fmt(y)}
                          r={fmt(ringR)}
                          fill="none"
                          stroke="#000000"
                          strokeOpacity="0.55"
                          strokeWidth={fmt(5. *. unit)}
                        />
                        <circle
                          cx={fmt(x)}
                          cy={fmt(y)}
                          r={fmt(ringR)}
                          fill="none"
                          stroke="#fde047"
                          strokeWidth={fmt(2.5 *. unit)}
                        />
                      </g>
                    | None => React.null
                    }}
                  </>
                }
              </svg>
            : React.null}
        </div>
      </div>
      <span
        ariaHidden=true
        className={cx([
          "pointer-events-none absolute left-1/2 top-3 z-30 h-1.5 w-14 -translate-x-1/2 rounded-full bg-white/60",
          fade,
        ])}
      />
      <header
        onPointerDown=pullDown
        onPointerMove=pullMove
        onPointerUp=pullEnd
        onPointerCancel=pullEnd
        className={cx([
          "absolute inset-x-0 top-0 z-20 flex touch-none items-center justify-between gap-3 px-3 pt-8 sm:px-8",
          fade,
        ])}>
        <button
          type_="button"
          onClick={_ => onDone()}
          ariaLabel={Lingui.UtilString.t`Close check call`}
          className="flex size-14 shrink-0 items-center justify-center rounded-full bg-black/55 text-white backdrop-blur-md transition-transform duration-150 ease-out active:scale-95 sm:size-16">
          <Lucide.X \"aria-hidden"="true" size=26 />
        </button>
        <div className="min-w-0 rounded-full bg-black/55 px-4 py-2 text-center backdrop-blur-md sm:px-6">
          <h1 className="truncate text-base font-bold tabular-nums text-white sm:text-lg"> {React.string(title)} </h1>
          <p className="truncate text-xs font-semibold">
            <span className="text-kiosk-accent"> {t`Check call`} </span>
            <span className="text-white/70"> {React.string(" · " ++ rallyLine)} </span>
          </p>
        </div>
        <span
          className="shrink-0 whitespace-nowrap rounded-full bg-black/55 px-4 py-3 font-mono text-sm font-semibold tabular-nums text-white backdrop-blur-md">
          {React.string(frameLabel)}
        </span>
      </header>
      {switch challenge.error {
      | Some(message) =>
        <p
          className="absolute inset-x-4 top-28 z-10 rounded-2xl border-2 border-red-400/40 bg-black/85 px-4 py-3 text-sm font-semibold text-red-300 sm:inset-x-8 sm:top-32">
          {React.string(message)}
        </p>
      | None =>
        challenge.bounces->Array.length == 0
          ? <p
              className="absolute inset-x-4 top-28 z-10 rounded-2xl bg-black/85 px-4 py-3 text-sm text-kiosk-muted sm:inset-x-8 sm:top-32">
              {t`No ground bounces were detected in the buffered footage.`}
            </p>
          : React.null
      }}
      <div className={cx(["absolute inset-x-2 bottom-2 z-20 mx-auto max-w-5xl sm:inset-x-6 sm:bottom-6", fade])}>
        <div className="flex items-end justify-end gap-2 px-1 pb-3">
          <ViewToggle
            label={Lingui.UtilString.t`Zoom`}
            active=zoomed
            disabled={selectedBounce->Option.isNone}
            onClick=toggleZoom
            icon={zoomed
              ? <ZoomOut \"aria-hidden"="true" size=20 />
              : <Lucide.ZoomIn \"aria-hidden"="true" size=20 />}
          />
          <ViewToggle
            label={Lingui.UtilString.t`Overlay`}
            active=overlayOn
            onClick={() => setOverlayOn(on => !on)}
            icon={overlayOn
              ? <Lucide.Eye \"aria-hidden"="true" size=20 />
              : <Lucide.EyeOff \"aria-hidden"="true" size=20 />}
          />
        </div>
        <div className="flex flex-col gap-3 rounded-[32px] bg-black/60 p-2 backdrop-blur-xl sm:p-3">
          <div className="flex min-w-0 items-center gap-2">
            <RallyArrow later=false choice=earlier name=rallyName onPick />
            <Timeline
              label={Lingui.UtilString.t`Scrub ${rallyLine}`}
              bounces=challenge.bounces
              at=bounceAt
              kitchen=challenge.kitchen
              toVideo
              duration
              now
              selected
              loop
              onSeek=seekTo
              onStep=stepBy
              onSelect=selectBounce
            />
            <RallyArrow later=true choice=later name=rallyName onPick />
          </div>
          <div className="flex items-center justify-between gap-1.5 sm:gap-2">
            <div className="flex items-center gap-1.5 sm:gap-2">
              <ControlButton
                label={playing ? Lingui.UtilString.t`Pause` : Lingui.UtilString.t`Play`}
                active=playing
                compact=true
                onClick=togglePlay
                icon={playing
                  ? <Lucide.Pause \"aria-hidden"="true" className="fill-current" size=21 />
                  : <Lucide.Play \"aria-hidden"="true" className="fill-current" size=21 />}
              />
              <ControlButton
                label={Lingui.UtilString.t`Previous frame`}
                compact=true
                onClick={() => stepBy(-1)}
                icon={<Lucide.ChevronLeft \"aria-hidden"="true" size=24 />}
              />
              <ControlButton
                label={Lingui.UtilString.t`Next frame`}
                compact=true
                onClick={() => stepBy(1)}
                icon={<Lucide.ChevronRight \"aria-hidden"="true" size=24 />}
              />
              <ControlButton
                label=rateLabel onClick=cycleRate icon={<Lucide.Gauge \"aria-hidden"="true" size=19 />}
              />
            </div>
            <ControlButton
              label={`Loop ±6f`}
              active={looping && selectedBounce->Option.isSome}
              compactOnMobile=true
              disabled={selectedBounce->Option.isNone}
              onClick={() => setLooping(on => !on)}
              icon={<Lucide.Repeat2 \"aria-hidden"="true" size=19 />}
            />
          </div>
        </div>
      </div>
    </div>
  }
}

module DoneButton = {
  @react.component
  let make = (~onClick: unit => unit) => {
    <button
      type_="button"
      onClick={_ => onClick()}
      className="mt-5 flex min-h-20 w-full items-center justify-center gap-3 rounded-2xl border-2 border-kiosk-accent bg-kiosk-accent px-5 text-lg font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-accentDark">
      <Lucide.RotateCcw \"aria-hidden"="true" size=23 />
      {t`Start another session`}
    </button>
  }
}

module ResultShell = {
  @react.component
  let make = (
    ~title: React.element,
    ~subtitle: React.element,
    ~children: React.element,
  ) => {
    let eyebrow = t`ANALYSIS COMPLETE`
    <section
      ariaLive=#polite
      className="mx-auto w-full max-w-3xl border-2 border-kiosk-border bg-kiosk-surface p-5 sm:p-8">
      <p className="font-mono text-sm font-semibold text-kiosk-accent"> eyebrow </p>
      <h2 className="mt-2 text-3xl font-extrabold text-white sm:text-4xl"> title </h2>
      <p className="mt-2 text-base text-kiosk-muted"> subtitle </p>
      <div className="mt-6"> children </div>
    </section>
  }
}

@val @scope(("navigator", "clipboard"))
external writeText: string => promise<unit> = "writeText"

module LiveStreamShare = {
  // The viewer QR for the session's YouTube stream, over the live view's
  // right side; opened from the HUD's STREAM QR.
  @react.component
  let make = (~onClose: unit => unit) => {
    let (copied, setCopied) = React.useState(() => false)

    React.useEffect1(() => {
      if copied {
        let timer = setTimeout(() => setCopied(_ => false), 2000)
        Some(() => clearTimeout(timer))
      } else {
        None
      }
    }, [copied])

    let copyUrl = async () => {
      try {
        await writeText(liveStreamUrl)
        setCopied(_ => true)
      } catch {
      | _ => setCopied(_ => false)
      }
    }

    <aside
      ariaLabelledby="stream-share-title"
      className="absolute bottom-[4.5rem] right-4 top-14 z-40 flex w-[calc(100%-2rem)] max-w-sm flex-col overflow-y-auto border-2 border-kiosk-accent bg-black/95 p-5 shadow-2xl sm:right-6 sm:w-96">
      <div className="flex items-start justify-between gap-3">
        <div>
          <div className="flex items-center gap-2 text-red-400">
            <Lucide.Youtube \"aria-hidden"="true" size=20 />
            <span className="text-sm font-semibold"> {React.string("YouTube Live")} </span>
          </div>
          <h2 id="stream-share-title" className="mt-2 text-2xl font-extrabold text-white">
            {t`Scan to watch`}
          </h2>
        </div>
        <button
          type_="button"
          onClick={_ => onClose()}
          ariaLabel={Lingui.UtilString.t`Close stream QR`}
          className="flex h-14 w-14 shrink-0 items-center justify-center rounded-full border-2 border-kiosk-border bg-kiosk-raised text-white transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-border">
          <Lucide.X \"aria-hidden"="true" size=25 />
        </button>
      </div>
      <p className="mt-2 text-sm leading-5 text-kiosk-muted">
        {t`Point a phone camera at the code to open this court's live stream.`}
      </p>
      <div className="mx-auto my-5 border-4 border-white bg-white p-2">
        <QRCode value=liveStreamUrl size={Some(184)} />
      </div>
      <div className="mt-auto">
        <p className="text-xs font-medium text-kiosk-muted"> {t`VIEWING URL`} </p>
        <p className="mt-1 truncate font-mono text-xs text-white" title=liveStreamUrl>
          {React.string(liveStreamUrl)}
        </p>
        <div className="mt-4 grid grid-cols-2 gap-2">
          <button
            type_="button"
            onClick={_ => copyUrl()->ignore}
            className="flex min-h-16 items-center justify-center gap-2 whitespace-nowrap rounded-full border-2 border-kiosk-border bg-kiosk-raised px-3 text-sm font-bold text-white transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-border">
            {copied
              ? <Lucide.Check \"aria-hidden"="true" className="text-kiosk-accent" size=19 />
              : <Lucide.Copy \"aria-hidden"="true" size=19 />}
            {copied ? t`Copied` : t`Copy URL`}
          </button>
          <a
            href=liveStreamUrl
            target="_blank"
            rel="noreferrer"
            className="flex min-h-16 items-center justify-center gap-2 whitespace-nowrap rounded-full border-2 border-white bg-white px-3 text-sm font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-white/80">
            {t`Open`}
            <Lucide.ExternalLink \"aria-hidden"="true" size=18 />
          </a>
        </div>
      </div>
    </aside>
  }
}

module FelicaCardModal = {
  // The test pop-up for a scanned FeliCa card. Closes on tap, on Close, or
  // by itself after 15 s; a new scan replaces it.
  @react.component
  let make = (~scan: felicaScan, ~onClose: unit => unit) => {
    React.useEffect1(() => {
      let timer = setTimeout(() => onClose(), 15_000)
      Some(() => clearTimeout(timer))
    }, [scan])
    let system = scan.card.systemCode->Nullable.toOption
    <div
      className="fixed inset-0 z-[60] flex items-center justify-center bg-black/70 p-4 backdrop-blur-sm"
      onClick={_ => onClose()}>
      <div
        role="dialog"
        ariaModal=true
        ariaLabel="FeliCa card"
        className="w-full max-w-lg border-2 border-kiosk-accent bg-kiosk-surface p-6 text-center shadow-2xl"
        onClick={event => event->ReactEvent.Mouse.stopPropagation}>
        <p className="font-mono text-xs font-semibold text-kiosk-accent"> {t`FELICA CARD · TEST`} </p>
        <div className="mt-4 flex justify-center text-kiosk-accent">
          <Lucide.CreditCard \"aria-hidden"="true" className="h-12 w-12" />
        </div>
        <p className="mt-3 text-sm text-kiosk-muted"> {React.string(Felica.describeSystem(system))} </p>
        <p className="mt-5 font-mono text-xs font-semibold text-kiosk-muted"> {React.string("IDm")} </p>
        <p className="mt-1 select-all font-mono text-3xl font-extrabold tracking-wider text-white">
          {React.string(Felica.groupIdm(scan.card.idm))}
        </p>
        <p className="mt-4 font-mono text-xs text-kiosk-muted">
          {React.string(
            "PMm " ++
            Felica.groupIdm(scan.card.pmm) ++
            system->Option.mapOr("", code => " · system " ++ code) ++
            " · " ++
            scan.at,
          )}
        </p>
        <button
          type_="button"
          onClick={_ => onClose()}
          className="mt-6 flex min-h-12 w-full items-center justify-center border-2 border-kiosk-accent bg-kiosk-accent px-5 font-extrabold text-kiosk-bg active:bg-kiosk-accentDark">
          {t`Close`}
        </button>
      </div>
    </div>
  }
}

module KioskLock = {
  // Kiosk mode's lock on the operator's controls, for the whole tree: the
  // mode as the host last said (None: no kiosk mode here, or not yet asked),
  // `guard(action)` — an operator action, at once out of kiosk mode, after
  // the PIN in it — and `changed` (Settings turned it on or off).
  type t = {
    state: option<KioskHost.kioskState>,
    guard: (unit => unit) => unit,
    changed: KioskHost.kioskState => unit,
  }
  let context = React.createContext({state: None, guard: action => action(), changed: _ => ()})
  module Provider = {
    let make = React.Context.provider(context)
  }
  let use = () => React.useContext(context)
  let isOn = (lock: t) => lock.state->Option.mapOr(false, state => state.on)
}

module PinPad = {
  // Kiosk mode's PIN on the screen's own keypad (no keyboard), 4 digits or
  // more. `onSubmit` answers whether the PIN was taken; a refused one clears
  // for another try.
  @react.component
  let make = (
    ~title: string,
    ~detail: option<string>=?,
    ~onSubmit: string => promise<bool>,
    ~onCancel: unit => unit,
  ) => {
    let (digits, setDigits) = React.useState(() => "")
    let (refused, setRefused) = React.useState(() => false)
    let (busy, setBusy) = React.useState(() => false)
    let press = digit => {
      setRefused(_ => false)
      setDigits(previous => previous->String.length < 8 ? previous ++ digit : previous)
    }
    let submit = () =>
      if digits->String.length >= 4 && !busy {
        setBusy(_ => true)
        let run = async () => {
          let taken = await onSubmit(digits)
          setBusy(_ => false)
          if !taken {
            setRefused(_ => true)
            setDigits(_ => "")
          }
        }
        run()->ignore
      }
    let key = "flex h-16 items-center justify-center rounded-2xl bg-kiosk-raised text-2xl font-extrabold text-white transition-transform duration-100 ease-out active:scale-95 disabled:opacity-40"
    <div className="fixed inset-0 z-[70] flex items-center justify-center bg-black/80 p-4 backdrop-blur-sm">
      <section role="dialog" ariaModal=true ariaLabel=title className="w-full max-w-xs rounded-[28px] bg-kiosk-surface p-5 text-white">
        <div className="flex items-start justify-between gap-3">
          <div>
            <h2 className="text-xl font-extrabold"> {React.string(title)} </h2>
            {detail->Option.mapOr(React.null, detail =>
              <p className="mt-1 text-sm text-kiosk-muted"> {React.string(detail)} </p>
            )}
          </div>
          <button
            type_="button"
            onClick={_ => onCancel()}
            ariaLabel={Lingui.UtilString.t`Cancel`}
            className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-white/10 transition-transform duration-150 ease-out active:scale-95">
            <Lucide.X \"aria-hidden"="true" size=19 />
          </button>
        </div>
        <div ariaLive=#polite className="mt-5 flex h-6 items-center justify-center gap-3">
          {digits == ""
            ? <span className={cx(["text-sm font-semibold", refused ? "text-red-300" : "text-kiosk-muted"])}>
                {refused ? t`That PIN isn't right` : t`At least 4 digits`}
              </span>
            : Array.fromInitializer(~length=digits->String.length, index => index)
              ->Array.map(index => <span key={index->Int.toString} className="h-3.5 w-3.5 rounded-full bg-white" />)
              ->React.array}
        </div>
        <div className="mt-5 grid grid-cols-3 gap-2">
          {["1", "2", "3", "4", "5", "6", "7", "8", "9"]
          ->Array.map(digit =>
            <button key=digit type_="button" disabled=busy onClick={_ => press(digit)} className=key>
              {React.string(digit)}
            </button>
          )
          ->React.array}
          <button
            type_="button"
            disabled={busy || digits == ""}
            onClick={_ => setDigits(previous => previous->String.slice(~start=0, ~end=previous->String.length - 1))}
            ariaLabel={Lingui.UtilString.t`Delete a digit`}
            className=key>
            <Icons.Delete \"aria-hidden"="true" size=24 />
          </button>
          <button type_="button" disabled=busy onClick={_ => press("0")} className=key> {React.string("0")} </button>
          <button
            type_="button"
            disabled={busy || digits->String.length < 4}
            onClick={_ => submit()}
            className={cx([key, "bg-kiosk-accent text-kiosk-bg"])}>
            {t`OK`}
          </button>
        </div>
      </section>
    </div>
  }
}

module ClipQr = {
  // A kept clip's QR download in kiosk mode: the code once the clip is up —
  // asked for, it goes up next — and how far along it is until then.
  @react.component
  let make = (~kiosk: KioskHost.kiosk, ~clip: clipState) => {
    let (link, setLink) = React.useState(() => (None: option<KioskHost.clipLink>))
    React.useEffect1(() => {
      let cancelled = ref(false)
      let timer = ref(None)
      let rec poll = () => {
        let run = async () => {
          let found = await kiosk.link(clip)
          if !cancelled.contents {
            setLink(_ => Some(found))
            switch found {
            | Shared(_) | NotShared => ()
            | Uploading(_) | Waiting(_) => timer := Some(setTimeout(poll, 1000))
            }
          }
        }
        run()->ignore
      }
      poll()
      Some(
        () => {
          cancelled := true
          timer.contents->Option.forEach(clearTimeout)
        },
      )
    }, [clip.url])
    let card = (children: React.element) =>
      <div className="w-48 rounded-[24px] bg-white p-3 text-center text-[#061b37] shadow-xl"> children </div>
    switch link {
    | Some(NotShared) => React.null
    | Some(Shared({page, expiresAt})) =>
      card(
        <>
          <QRCode value=page size={Some(168)} />
          <p className="mt-2 text-sm font-extrabold"> {t`Scan to get this clip`} </p>
          <p className="text-xs text-slate-600">
            {t`Works until ${Date.fromTime(expiresAt)->localeDate(Nullable.undefined, {"month": "short", "day": "numeric"})}`}
          </p>
        </>,
      )
    | Some(Uploading({rendering, progress})) =>
      card(
        <div ariaLive=#polite className="py-2">
          <Lucide.QrCode \"aria-hidden"="true" className="mx-auto text-slate-400" size=40 />
          <p className="mt-2 text-sm font-extrabold">
            {rendering ? t`Getting your clip ready…` : t`Uploading your clip…`}
          </p>
          <div className="mt-2 h-2 overflow-hidden rounded-full bg-slate-200">
            <div
              className="h-full rounded-full bg-[#9bd414] transition-[width] duration-200 ease-linear"
              style={ReactDOM.Style.make(~width=(progress *. 100.)->Float.toFixed(~digits=1) ++ "%", ())}
            />
          </div>
        </div>,
      )
    | Some(Waiting({error})) =>
      card(
        <div ariaLive=#polite className="py-2">
          <Lucide.QrCode \"aria-hidden"="true" className="mx-auto text-slate-400" size=40 />
          <p className="mt-2 text-sm font-extrabold"> {t`Your clip's QR code is coming`} </p>
          <p className="mt-1 text-xs text-slate-600">
            {error->Option.isSome ? t`Can't upload right now: trying again.` : t`Waiting to upload…`}
          </p>
        </div>,
      )
    | None => React.null
    }
  }
}

module KioskModeSettings = {
  // Kiosk mode (a host that has it): on with a new PIN, entered twice; off
  // with the PIN. Shown with whether Guided Access holds the device in the app
  // and whether the tracker can give players their clips by QR code.
  type pin = Idle | Choose | Confirm(string) | TurnOff

  @react.component
  let make = (~kiosk: KioskHost.kiosk) => {
    let lock = KioskLock.use()
    let (pin, setPin) = React.useState(() => Idle)
    let on = lock->KioskLock.isOn
    let turnOn = async (chosen: string) =>
      switch await kiosk.set(~on=true, ~pin=chosen) {
      | Ok(state) => {
          lock.changed(state)
          setPin(_ => Idle)
          true
        }
      | Error(_) => false
      }
    let turnOff = async (entered: string) =>
      switch await kiosk.set(~on=false, ~pin=entered) {
      | Ok(state) => {
          lock.changed(state)
          setPin(_ => Idle)
          true
        }
      | Error(_) => false
      }
    let line = (good: bool, text: React.element) =>
      <li className="flex items-start gap-2">
        {good
          ? <Lucide.CheckCircle2 \"aria-hidden"="true" className="mt-0.5 shrink-0 text-kiosk-accent" size=17 />
          : <Lucide.AlertTriangle className="mt-0.5 size-[17px] shrink-0 text-amber-400" />}
        <span> text </span>
      </li>
    <section className="mt-6">
      <p className="font-mono text-sm font-semibold text-kiosk-muted"> {t`KIOSK MODE`} </p>
      <button
        type_="button"
        role="switch"
        ariaChecked={on ? #"true" : #"false"}
        onClick={_ => setPin(_ => on ? TurnOff : Choose)}
        className="mt-3 flex min-h-20 w-full items-center gap-4 border-2 border-kiosk-border bg-kiosk-raised px-4 text-left text-white transition-transform duration-150 ease-out active:translate-y-1">
        <Lucide.Lock \"aria-hidden"="true" className={on ? "shrink-0 text-kiosk-accent" : "shrink-0 text-kiosk-muted"} size=24 />
        <span className="flex-1">
          <span className="block text-lg font-extrabold"> {t`Kiosk mode`} </span>
          <span className="block text-sm text-kiosk-muted">
            {t`Players get their clips by QR code. Settings, ending a session and deleting clips need the PIN.`}
          </span>
        </span>
        <span
          className={cx([
            "shrink-0 border-2 px-4 py-2 font-mono text-sm font-bold",
            on ? "border-kiosk-accent bg-kiosk-accent text-kiosk-bg" : "border-kiosk-muted text-kiosk-muted",
          ])}>
          {on ? t`ON` : t`OFF`}
        </span>
      </button>
      {switch lock.state {
      | Some(state) if state.on =>
        <ul className="mt-3 grid gap-2 text-sm text-white">
          {line(
            state.guidedAccess,
            state.guidedAccess
              ? t`Guided Access is on: the device stays in this app.`
              : t`To keep the device in this app, turn on Settings → Accessibility → Guided Access, then triple-click the side or top button here.`,
          )}
          {switch state.clips {
          | Some(true) => line(true, t`QR downloads are on: each clip goes up as it's made, for 7 days.`)
          | Some(false) =>
            line(false, t`This tracker isn't set up for QR downloads yet: clips stay on the device.`)
          | None => line(false, t`The tracker can't be reached to check QR downloads.`)
          }}
        </ul>
      | _ => React.null
      }}
      {switch pin {
      | Idle => React.null
      | Choose =>
        <PinPad
          key="choose"
          title={Lingui.UtilString.t`Choose a PIN`}
          detail={Lingui.UtilString.t`You'll need it to change settings, end a session or delete clips.`}
          onSubmit={async chosen => {
            setPin(_ => Confirm(chosen))
            true
          }}
          onCancel={() => setPin(_ => Idle)}
        />
      | Confirm(chosen) =>
        <PinPad
          key="confirm"
          title={Lingui.UtilString.t`Enter the PIN again`}
          onSubmit={async again => again == chosen ? await turnOn(chosen) : false}
          onCancel={() => setPin(_ => Idle)}
        />
      | TurnOff =>
        <PinPad
          key="off"
          title={Lingui.UtilString.t`Turn kiosk mode off`}
          detail={Lingui.UtilString.t`Enter the PIN.`}
          onSubmit=turnOff
          onCancel={() => setPin(_ => Idle)}
        />
      }}
    </section>
  }
}

module TrackerSettings = {
  // The tracker server, where the host lets the user choose it (the apps: a
  // phone reaches the dev tracker on a Mac by its LAN name, not localhost).
  type status = Idle | Saving | Saved | Failed(string)
  @react.component
  let make = (~tracker: KioskHost.trackerSettings) => {
    let (config, setConfig) = React.useState(() => (None: option<KioskHost.trackerConfig>))
    let (draft, setDraft) = React.useState(() => "")
    let (status, setStatus) = React.useState(() => Idle)
    React.useEffect0(() => {
      let run = async () =>
        switch await tracker.get() {
        | Ok(found) => {
            setConfig(_ => Some(found))
            setDraft(_ => found.serverUrl)
          }
        | Error(message) => setStatus(_ => Failed(message))
        }
      run()->ignore
      None
    })
    let save = () => {
      setStatus(_ => Saving)
      let run = async () =>
        switch await tracker.set(draft) {
        | Ok(saved) => {
            setConfig(_ => Some(saved))
            setDraft(_ => saved.serverUrl)
            setStatus(_ => Saved)
          }
        | Error(message) => setStatus(_ => Failed(message))
        }
      run()->ignore
    }
    let changed = config->Option.mapOr(false, c => c.serverUrl != draft)
    <section className="mt-6">
      <p className="font-mono text-sm font-semibold text-kiosk-muted"> {t`TRACKER`} </p>
      <p className="mt-1 text-sm text-kiosk-muted">
        {t`The server this kiosk sends detections to and solves courts with.`}
      </p>
      <form
        className="mt-3 flex gap-2"
        onSubmit={event => {
          ReactEvent.Form.preventDefault(event)
          save()
        }}>
        <input
          type_="url"
          value=draft
          onChange={event => {
            let value = ReactEvent.Form.target(event)["value"]
            setDraft(_ => value)
            setStatus(_ => Idle)
          }}
          ariaLabel={Lingui.UtilString.t`Tracker server URL`}
          autoCapitalize="off"
          autoComplete="off"
          spellCheck=false
          placeholder="http://my-mac.local:3004"
          className="min-h-14 min-w-0 flex-1 border-2 border-kiosk-border bg-kiosk-raised px-4 font-mono text-sm text-white placeholder:text-kiosk-muted focus:border-kiosk-accent focus:outline-none"
        />
        <button
          type_="submit"
          disabled={!changed || status == Saving}
          className="flex min-h-14 shrink-0 items-center justify-center rounded-full border-2 border-kiosk-accent bg-kiosk-accent px-5 font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-1 disabled:opacity-40 disabled:active:translate-y-0">
          {status == Saving ? t`Saving…` : t`Save`}
        </button>
      </form>
      {switch status {
      | Saved => <p role="status" className="mt-2 text-sm font-semibold text-kiosk-accent"> {t`Saved`} </p>
      | Failed(message) =>
        <p role="alert" className="mt-2 text-sm font-semibold text-red-300"> {React.string(message)} </p>
      | Idle | Saving => React.null
      }}
      {config->Option.mapOr(false, c => c.devAttest)
        ? <p className="mt-2 font-mono text-xs text-kiosk-muted">
            {t`Dev attestation (debug build): the tracker must run with --dev-attest.`}
          </p>
        : React.null}
    </section>
  }
}

module CameraPanel = {
  // The running camera's controls (the live camera sheet, and Settings during
  // a session): lens, resolution and frame rate, zoom within the lens, and the
  // focus/exposure lock. A lens, mode or zoom is another view of the court
  // (each keeps its own); the lock is not.
  let modeLabel = (m: KioskHost.cameraMode) =>
    (m.height == 2160 ? "4K" : m.height->Int.toString ++ "p") ++ " · " ++ m.fps->Int.toString ++ " fps"

  let zoomLabel = z => (Math.round(z *. 100.) /. 100.)->Float.toString ++ "×"

  // Zoom stops within the lens's range: its widest, then the usual factors.
  let zoomStops = ((lo, hi): (float, float)) =>
    [lo]->Array.concat(
      [1., 1.25, 1.5, 2., 3., 4., 6., 10.]->Array.filter(z => z > lo +. 0.01 && z <= hi +. 0.01),
    )

  module Chip = {
    @react.component
    let make = (~selected: bool, ~disabled: bool=false, ~onClick: unit => unit, ~children: React.element) =>
      <button
        type_="button"
        ariaPressed={selected ? #"true" : #"false"}
        disabled
        onClick={_ => onClick()}
        className={cx([
          "flex min-h-14 items-center justify-center gap-2 border-2 px-4 font-mono text-sm font-semibold transition-[background-color,border-color,transform] duration-150 ease-out active:translate-y-0.5 disabled:opacity-40",
          selected
            ? "border-kiosk-accent bg-kiosk-accent text-kiosk-bg"
            : "border-kiosk-border bg-kiosk-raised text-white active:bg-kiosk-border",
        ])}>
        children
      </button>
  }

  module Section = {
    @react.component
    let make = (~label: React.element, ~children: React.element) =>
      <div className="mt-6">
        <p className="font-mono text-sm font-semibold text-kiosk-muted"> label </p>
        <div className="mt-3 flex flex-wrap gap-2"> children </div>
      </div>
  }

  @react.component
  let make = (
    ~camera: KioskHost.camera,
    ~controls: KioskHost.cameraControls,
    ~showLenses: bool,
    ~busy: bool,
    ~onLens: string => unit,
    ~onMode: KioskHost.cameraMode => unit,
    ~onZoom: float => unit,
    ~onLock: bool => unit,
  ) =>
    <>
      {showLenses && controls.lenses->Array.length > 1
        ? <Section label={t`LENS`}>
            {controls.lenses
            ->Array.map(lens =>
              <Chip key=lens.id selected={lens.id == camera.lens} disabled=busy onClick={() => onLens(lens.id)}>
                {React.string(lens.label)}
              </Chip>
            )
            ->React.array}
          </Section>
        : React.null}
      {controls.modes->Array.length > 1
        ? <Section label={t`RESOLUTION · FRAME RATE`}>
            {controls.modes
            ->Array.map(mode =>
              <Chip key={modeKey(mode)} selected={mode == camera.mode} disabled=busy onClick={() => onMode(mode)}>
                {React.string(modeLabel(mode))}
              </Chip>
            )
            ->React.array}
          </Section>
        : React.null}
      {switch controls.zoom {
      | Some(range) =>
        <Section label={t`ZOOM`}>
          {zoomStops(range)
          ->Array.map(z =>
            <Chip
              key={z->Float.toString}
              selected={Math.abs(z -. camera.zoom) < 0.01}
              disabled=busy
              onClick={() => onZoom(z)}>
              {React.string(zoomLabel(z))}
            </Chip>
          )
          ->React.array}
        </Section>
      | None => React.null
      }}
      {controls.lock
        ? <Section label={t`FOCUS · EXPOSURE`}>
            <Chip selected=camera.locked disabled=busy onClick={() => onLock(!camera.locked)}>
              <Lucide.Lock \"aria-hidden"="true" size=18 />
              {camera.locked ? t`Locked on the court` : t`Lock on the court`}
            </Chip>
          </Section>
        : React.null}
      <p className="mt-6 text-sm text-kiosk-muted">
        {t`${modeLabel(camera.mode)} · ${zoomLabel(camera.zoom)}. A new lens, resolution or zoom restarts the buffer and uses its own court.`}
      </p>
    </>
}

module AutoRalliesSettings = {
  // What Auto-Rallies keeps — every rally, or only the hot ones — and the heat
  // that makes a rally hot (the history marks hot clips by it). Changes apply
  // at once. (Joining clips into one video is the review screen's.)
  @react.component
  let make = (~rules: KioskHost.autoRallies, ~onRules: KioskHost.autoRallies => unit) => {
    let pct = v => (v *. 100.)->Float.toFixed(~digits=0)
    let levels = [
      (KioskHost.EveryRally, Lingui.UtilString.t`Every rally`),
      (KioskHost.HotRallies, Lingui.UtilString.t`Hot rallies`),
    ]
    <div className="grid gap-4">
      <div
        role="radiogroup"
        ariaLabel={Lingui.UtilString.t`Rallies to keep`}
        className="grid grid-cols-2 gap-1.5 rounded-2xl bg-white/10 p-1.5">
        {levels
        ->Array.map(((level, label)) => {
          let selected = rules.level == level
          <button
            key=label
            type_="button"
            role="radio"
            ariaChecked={selected ? #"true" : #"false"}
            onClick={_ => onRules({...rules, level})}
            className={cx([
              "min-h-14 whitespace-nowrap rounded-xl px-3 font-extrabold transition-[background-color,color] duration-150 ease-out",
              selected ? "bg-kiosk-accent text-kiosk-bg" : "text-white active:bg-white/10",
            ])}>
            {React.string(label)}
          </button>
        })
        ->React.array}
      </div>
      <p className="px-1 text-sm text-kiosk-muted">
        {rules.level == KioskHost.EveryRally
          ? t`Every rally the camera detects is kept; the hot ones are marked.`
          : t`Only rallies at or above this heat are kept.`}
      </p>
      <div className="px-1">
        <div className="flex items-baseline justify-between">
          <label htmlFor="kiosk-min-heat" className="text-sm font-semibold text-white">
            {rules.level == KioskHost.EveryRally ? t`Hot from heat` : t`Minimum heat`}
          </label>
          <span className="font-mono text-2xl font-bold text-kiosk-accent"> {React.string(pct(rules.minHeat))} </span>
        </div>
        <input
          id="kiosk-min-heat"
          type_="range"
          min={pct(minHeatLow)}
          max={pct(minHeatHigh)}
          step=5.
          value={pct(rules.minHeat)}
          onChange={event =>
            (event->ReactEvent.Form.target)["value"]
            ->Float.fromString
            ->Option.forEach(v => onRules({...rules, minHeat: clampMinHeat(v /. 100.)}))}
          className="mt-3 h-10 w-full cursor-pointer accent-kiosk-accent"
        />
        <div className="mt-1 flex justify-between text-xs font-medium text-kiosk-muted">
          <span> {t`More clips`} </span>
          <span> {t`Only the wildest points`} </span>
        </div>
      </div>
    </div>
  }
}

module KitchenSwitch = {
  // Kitchen contacts on or off (where the host's people model can tell): each
  // player's disc over the live picture turns red on a kitchen's line or inside
  // it, and Check call marks when shoes touched a kitchen.
  @react.component
  let make = (~on: bool, ~onToggle: unit => unit) =>
    <button
      type_="button"
      role="switch"
      ariaChecked={on ? #"true" : #"false"}
      onClick={_ => onToggle()}
      className={cx([
        "flex min-h-24 w-full items-center justify-between gap-4 rounded-2xl border-2 p-4 text-left transition-[background-color,border-color,transform] duration-150 ease-out active:translate-y-1",
        on ? "border-kiosk-accent bg-kiosk-accent/10 text-white" : "border-kiosk-border bg-kiosk-raised text-white",
      ])}>
      <span className="flex min-w-0 items-center gap-4">
        <span
          className={cx([
            "flex h-14 w-14 shrink-0 items-center justify-center border-2",
            on ? "border-kiosk-accent text-kiosk-accent" : "border-kiosk-border text-kiosk-muted",
          ])}>
          <Lucide.Footprints \"aria-hidden"="true" size=25 />
        </span>
        <span>
          <span className="block text-lg font-extrabold"> {t`Kitchen contacts`} </span>
          <span className="mt-1 block text-sm text-kiosk-muted">
            {t`Mark players red on the kitchen line or inside it, sound an alarm when one hits the ball from there, and mark those hits in Check call`}
          </span>
        </span>
      </span>
      <span
        className={cx([
          "shrink-0 border-2 px-4 py-2 font-mono text-sm font-bold",
          on ? "border-kiosk-accent bg-kiosk-accent text-kiosk-bg" : "border-kiosk-muted text-kiosk-muted",
        ])}>
        {on ? t`ON` : t`OFF`}
      </span>
    </button>
}

// The pages the apps link to on pkuru.com (App Store listing, Settings).
let privacyPolicyUrl = "https://www.pkuru.com/privacy"
let licencesUrl = "https://www.pkuru.com/licences"

module ExternalLink = {
  // A web page outside the kiosk: the system browser in the apps (a link that
  // leaves the page goes nowhere in their web view), a new tab in a browser.
  @react.component
  let make = (~href: string, ~className: string, ~children: React.element) =>
    switch KioskHostContext.use().app {
    | Some(app) => <button type_="button" onClick={_ => app.openUrl(href)} className> children </button>
    | None => <a href target="_blank" rel="noreferrer" className> children </a>
    }
}

module ConsentScreen = {
  // The apps' question at first launch: may label data leave the device — the
  // still of a court the user corrects, the crops around each Challenge
  // contact? Nothing is sent until it is answered, and an answer the host
  // could not store counts as a decline (the engine's default sends nothing).
  @react.component
  let make = (~privacy: KioskHost.privacy, ~onAnswered: KioskHost.dataConsent => unit) => {
    let (busy, setBusy) = React.useState(() => false)
    let answer = allow => {
      setBusy(_ => true)
      let run = async () =>
        switch await privacy.setConsent(allow) {
        | Ok(consent) => onAnswered(consent)
        | Error(message) => {
            Js.Console.error2("[kiosk] set_data_consent failed:", message)
            onAnswered(KioskHost.Declined)
          }
        }
      run()->ignore
    }
    let point = (text: React.element) =>
      <li className="flex items-start gap-3">
        <Lucide.Check \"aria-hidden"="true" className="mt-1 shrink-0 text-kiosk-accent" size=20 />
        <span> text </span>
      </li>
    <div
      role="dialog"
      ariaModal=true
      ariaLabel={Lingui.UtilString.t`Help improve ball tracking?`}
      className="fixed inset-0 z-[80] overflow-y-auto bg-gradient-to-b from-[#141414] to-[#050505] text-white">
      <div className="mx-auto flex min-h-full w-full max-w-2xl flex-col justify-center px-6 py-8 sm:px-10">
        <p className="text-sm font-extrabold tracking-[0.3em] text-kiosk-accent"> {React.string("PICKLE TAILS")} </p>
        <h1 className="mt-2 text-3xl font-bold sm:text-4xl"> {t`Help improve ball tracking?`} </h1>
        <p className="mt-4 text-base text-kiosk-muted">
          {t`With your permission, this app sends a few still images to Pickle Tails to train its court and ball detectors. Never video. You can change this any time in Settings → Privacy.`}
        </p>
        <ul className="mt-6 grid gap-3 text-base">
          {point(
            t`A full-size photo from the camera when you correct the court lines, with the points you placed. People on the court may be in it.`,
          )}
          {point(
            t`After a Check call, up to 9 small crops (256 px) around each ball contact, plus one copy of the whole frame scaled down to 640 px wide.`,
          )}
          {point(
            t`The images are used to train and check the detectors and are kept on Pickle Tails servers. Your clips and settings stay on this device.`,
          )}
        </ul>
        <div className="mt-8 flex flex-col gap-3 sm:flex-row">
          <button
            type_="button"
            disabled=busy
            onClick={_ => answer(true)}
            className="flex min-h-16 items-center justify-center rounded-full border-2 border-kiosk-accent bg-kiosk-accent px-10 text-xl font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-accentDark disabled:opacity-60">
            {busy ? t`Saving…` : t`Allow`}
          </button>
          <button
            type_="button"
            disabled=busy
            onClick={_ => answer(false)}
            className="flex min-h-16 items-center justify-center rounded-full border-2 border-white/30 bg-white/5 px-10 text-xl font-bold text-white transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-white/10 disabled:opacity-60">
            {t`Not now`}
          </button>
        </div>
        <ExternalLink
          href=privacyPolicyUrl
          className="mt-6 self-start text-sm text-kiosk-muted underline underline-offset-4">
          {t`Privacy policy`}
        </ExternalLink>
      </div>
    </div>
  }
}

module PrivacySettings = {
  // Privacy (a host whose label data can leave the device): the consent
  // screen's answer, changed here. Turning it off drops what still waits.
  @react.component
  let make = (
    ~privacy: KioskHost.privacy,
    ~consent: option<KioskHost.dataConsent>,
    ~onConsent: KioskHost.dataConsent => unit,
  ) => {
    let (busy, setBusy) = React.useState(() => false)
    let on = consent == Some(KioskHost.Granted)
    let toggle = () => {
      setBusy(_ => true)
      let run = async () => {
        switch await privacy.setConsent(!on) {
        | Ok(next) => onConsent(next)
        | Error(message) => Js.Console.error2("[kiosk] set_data_consent failed:", message)
        }
        setBusy(_ => false)
      }
      run()->ignore
    }
    <section className="mt-6">
      <p className="font-mono text-sm font-semibold text-kiosk-muted"> {t`PRIVACY`} </p>
      <button
        type_="button"
        role="switch"
        ariaChecked={on ? #"true" : #"false"}
        disabled=busy
        onClick={_ => toggle()}
        className="mt-3 flex min-h-20 w-full items-center gap-4 border-2 border-kiosk-border bg-kiosk-raised px-4 text-left text-white transition-transform duration-150 ease-out active:translate-y-1 disabled:opacity-60">
        <Lucide.ShieldCheck
          \"aria-hidden"="true"
          className={cx(["size-6 shrink-0", on ? "text-kiosk-accent" : "text-kiosk-muted"])}
        />
        <span className="flex-1">
          <span className="block text-lg font-extrabold"> {t`Send training images`} </span>
          <span className="block text-sm text-kiosk-muted">
            {t`A full-size court photo when you correct the lines, and small crops around each ball contact after a Check call. Never video.`}
          </span>
        </span>
        <span
          className={cx([
            "shrink-0 border-2 px-4 py-2 font-mono text-sm font-bold",
            on ? "border-kiosk-accent bg-kiosk-accent text-kiosk-bg" : "border-kiosk-muted text-kiosk-muted",
          ])}>
          {on ? t`ON` : t`OFF`}
        </span>
      </button>
      <p className="mt-3 text-sm text-kiosk-muted">
        {t`Turning this off also deletes any images still waiting to be sent.`}
      </p>
      <ExternalLink href=privacyPolicyUrl className="mt-2 text-sm text-white underline underline-offset-4">
        {t`Privacy policy`}
      </ExternalLink>
    </section>
  }
}

module AboutSettings = {
  // The app around the page (a host that is one): its version and build, and
  // its licences and privacy policy on pkuru.com.
  @react.component
  let make = (~app: KioskHost.app) => {
    let (info, setInfo) = React.useState(() => (None: option<option<KioskHost.appInfo>>))
    React.useEffect0(() => {
      let cancelled = ref(false)
      let run = async () => {
        let got = await app.info()
        if !cancelled.contents {
          setInfo(_ => Some(got))
        }
      }
      run()->ignore
      Some(() => cancelled := true)
    })
    let link = "text-white underline underline-offset-4"
    <section className="mt-8">
      <p className="font-mono text-sm font-semibold text-kiosk-muted"> {t`ABOUT`} </p>
      <p className="mt-3 text-lg font-extrabold text-white"> {React.string("Pickle Tails")} </p>
      {switch info {
      | Some(Some(found)) => {
          let appVersion = found.version
          let appBuild = found.build
          <p className="text-sm text-kiosk-muted"> {t`Version ${appVersion} (${appBuild})`} </p>
        }
      | Some(None) => <p className="text-sm text-kiosk-muted"> {t`Version unknown`} </p>
      | None => React.null
      }}
      <div className="mt-3 flex flex-wrap gap-x-6 gap-y-2 text-sm">
        <ExternalLink href=licencesUrl className=link> {t`Licences`} </ExternalLink>
        <ExternalLink href=privacyPolicyUrl className=link> {t`Privacy policy`} </ExternalLink>
      </div>
    </section>
  }
}

module SettingsPanel = {
  @react.component
  let make = (
    ~cameras: array<UserMedia.deviceInfo>,
    ~selectedCameraId: option<string>,
    ~onSelect: option<string> => unit,
    ~captureMode: CaptureSession.mode,
    ~onSelectMode: CaptureSession.mode => unit,
    ~testMode: bool,
    ~onToggleTestMode: unit => unit,
    ~felicaStatus: felicaStatus,
    ~onConnectFelica: unit => unit,
    ~onDisconnectFelica: unit => unit,
    ~autoRallies: KioskHost.autoRallies,
    ~onAutoRallies: KioskHost.autoRallies => unit,
    ~kitchen: bool,
    ~onKitchen: bool => unit,
    // The running camera (its own controls), else the mode the next one opens with.
    ~liveCamera: option<(KioskHost.camera, KioskHost.cameraControls)>,
    ~cameraMode: option<KioskHost.cameraMode>,
    ~cameraBusy: bool,
    ~onCameraMode: KioskHost.cameraMode => unit,
    ~onCameraZoom: float => unit,
    ~onCameraLock: bool => unit,
    // Privacy (a host that asks): the user's answer, None until the host has said.
    ~consent: option<KioskHost.dataConsent>,
    ~onConsent: KioskHost.dataConsent => unit,
    ~onClose: unit => unit,
  ) => {
    let host = KioskHostContext.use()
    let {cameraChoice, captureModes, testMode: offersTestMode, felica} = host.capabilities
    let optionClass = selected =>
      cx([
        "flex min-h-20 w-full items-center gap-4 border-2 px-5 text-left transition-[background-color,border-color,transform] duration-150 ease-out active:translate-y-1",
        selected
          ? "border-kiosk-accent bg-kiosk-accent text-kiosk-bg"
          : "border-kiosk-border bg-kiosk-raised text-white active:bg-kiosk-border",
      ])
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-kiosk-bg/80 p-4 backdrop-blur-sm"
      onClick={_ => onClose()}>
      <div
        role="dialog"
        className="max-h-full w-full max-w-lg overflow-y-auto border-2 border-kiosk-border bg-kiosk-surface p-5 sm:p-6"
        onClick={event => event->ReactEvent.Mouse.stopPropagation}>
        <div className="flex items-start justify-between gap-4">
          <div>
            <p className="font-mono text-sm font-semibold text-kiosk-muted"> {t`KIOSK SETTINGS`} </p>
            <h2 className="mt-1 text-2xl font-extrabold text-white">
              {cameraChoice ? t`Camera source` : t`Settings`}
            </h2>
          </div>
          <button
            type_="button"
            ariaLabel={Lingui.UtilString.t`Close settings`}
            onClick={_ => onClose()}
            className="flex h-14 w-14 shrink-0 items-center justify-center border-2 border-kiosk-border bg-kiosk-raised text-kiosk-muted transition-[background-color,color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-border active:text-white">
            <Lucide.X \"aria-hidden"="true" size=24 />
          </button>
        </div>
        {switch host.tracker {
        | Some(tracker) => <TrackerSettings tracker />
        | None => React.null
        }}
        {switch host.kiosk {
        | Some(kiosk) => <KioskModeSettings kiosk />
        | None => React.null
        }}
        {switch host.privacy {
        | Some(privacy) => <PrivacySettings privacy consent onConsent />
        | None => React.null
        }}
        {cameraChoice
          ? <>
        <p className="mt-2 text-sm text-kiosk-muted">
          {t`Choose which connected camera the kiosk uses. The change applies immediately, including to a running session.`}
        </p>
        <div className="mt-5 grid gap-3">
          <button
            type_="button"
            ariaPressed={selectedCameraId == None ? #"true" : #"false"}
            onClick={_ => onSelect(None)}
            className={optionClass(selectedCameraId == None)}>
            <span
              className={cx([
                "flex h-12 w-12 shrink-0 items-center justify-center border-2",
                selectedCameraId == None ? "border-kiosk-bg/30" : "border-kiosk-border",
              ])}>
              <Lucide.RefreshCw \"aria-hidden"="true" size=22 />
            </span>
            <span className="min-w-0 flex-1">
              <span className="block font-extrabold leading-tight"> {t`System default camera`} </span>
              <span className={selectedCameraId == None ? "mt-1 block text-sm text-kiosk-bg/70" : "mt-1 block text-sm text-kiosk-muted"}>
                {t`Let the browser pick the default device`}
              </span>
            </span>
            {selectedCameraId == None
              ? <Lucide.Check \"aria-hidden"="true" className="shrink-0" size=24 />
              : React.null}
          </button>
          {cameras
          ->Array.mapWithIndex((device, index) => {
            let selected = selectedCameraId == Some(device.deviceId)
            <button
              key=device.deviceId
              type_="button"
              ariaPressed={selected ? #"true" : #"false"}
              onClick={_ => onSelect(Some(device.deviceId))}
              className={optionClass(selected)}>
              <span
                className={cx([
                  "flex h-12 w-12 shrink-0 items-center justify-center border-2",
                  selected ? "border-kiosk-bg/30" : "border-kiosk-border",
                ])}>
                <Lucide.Camera \"aria-hidden"="true" size=22 />
              </span>
              <span className="min-w-0 flex-1">
                <span className="block truncate font-extrabold leading-tight">
                  {device.label == ""
                    ? t`Camera ${(index + 1)->Int.toString}`
                    : React.string(device.label)}
                </span>
              </span>
              {selected
                ? <Lucide.Check \"aria-hidden"="true" className="shrink-0" size=24 />
                : React.null}
            </button>
          })
          ->React.array}
        </div>
        {cameras->Array.length == 0
          ? <p className="mt-4 border-l-4 border-kiosk-accent bg-kiosk-accent/10 p-4 text-sm text-kiosk-muted">
              {t`No cameras detected. Connect a camera or allow camera access, then reopen settings.`}
            </p>
          : React.null}
            </>
          : React.null}
        {host.capabilities.cameraControls
          ? switch liveCamera {
            | Some((camera, controls)) =>
              <CameraPanel
                camera
                controls
                showLenses=false
                busy=cameraBusy
                onLens={_ => ()}
                onMode=onCameraMode
                onZoom=onCameraZoom
                onLock=onCameraLock
              />
            | None =>
              <CameraPanel.Section label={t`RESOLUTION · FRAME RATE`}>
                {commonModes
                ->Array.map(mode =>
                  <CameraPanel.Chip
                    key={modeKey(mode)}
                    selected={mode == cameraMode->Option.getOr({width: 1920, height: 1080, fps: 30})}
                    onClick={() => onCameraMode(mode)}>
                    {React.string(CameraPanel.modeLabel(mode))}
                  </CameraPanel.Chip>
                )
                ->React.array}
              </CameraPanel.Section>
            }
          : React.null}
        <div className="mt-8">
          <p className="font-mono text-sm font-semibold text-kiosk-muted"> {t`AUTO-RALLIES`} </p>
          <p className="mt-2 text-sm text-kiosk-muted">
            {t`While Auto-Rallies is on, the rallies the tracker ends are kept as clips.`}
          </p>
          <div className="mt-3">
            <AutoRalliesSettings rules=autoRallies onRules=onAutoRallies />
          </div>
        </div>
        {host.capabilities.kitchen
          ? <div className="mt-8">
              <p className="font-mono text-sm font-semibold text-kiosk-muted"> {t`KITCHEN`} </p>
              <p className="mt-2 text-sm text-kiosk-muted">
                {t`Reads the players' shoes against the kitchens. Needs on-device tracking.`}
              </p>
              <div className="mt-3">
                <KitchenSwitch on=kitchen onToggle={() => onKitchen(!kitchen)} />
              </div>
            </div>
          : React.null}
        {captureModes || offersTestMode
          ? <div className="mt-8">
          <p className="font-mono text-sm font-semibold text-kiosk-muted"> {t`PROCESSING MODE`} </p>
          <div className="mt-3 grid gap-3">
            {captureModes
              ? <>
            <button
              type_="button"
              ariaPressed={captureMode == CaptureSession.LocalRing ? #"true" : #"false"}
              onClick={_ => onSelectMode(CaptureSession.LocalRing)}
              className={optionClass(captureMode == CaptureSession.LocalRing)}>
              <span
                className={cx([
                  "flex h-12 w-12 shrink-0 items-center justify-center border-2",
                  captureMode == CaptureSession.LocalRing ? "border-kiosk-bg/30" : "border-kiosk-border",
                ])}>
                <Lucide.History \"aria-hidden"="true" size=22 />
              </span>
              <span className="min-w-0 flex-1">
                <span className="block font-extrabold leading-tight"> {t`Local`} </span>
                <span
                  className={captureMode == CaptureSession.LocalRing
                    ? "mt-1 block text-sm text-kiosk-bg/70"
                    : "mt-1 block text-sm text-kiosk-muted"}>
                  {t`On-device rolling buffer and clip processing`}
                </span>
              </span>
              {captureMode == CaptureSession.LocalRing
                ? <Lucide.Check \"aria-hidden"="true" className="shrink-0" size=24 />
                : React.null}
            </button>
            // TODO(kiosk): enable once ThinClientCapture is implemented.
            <button
              type_="button"
              disabled=true
              className={cx([optionClass(false), "cursor-not-allowed opacity-40 active:translate-y-0"])}>
              <span className="flex h-12 w-12 shrink-0 items-center justify-center border-2 border-kiosk-border">
                <Lucide.Wifi \"aria-hidden"="true" size=22 />
              </span>
              <span className="min-w-0 flex-1">
                <span className="block font-extrabold leading-tight">
                  {t`Thin client`}
                  <span className="ml-2 border border-current px-2 py-0.5 align-middle font-mono text-[10px] font-bold">
                    {t`COMING SOON`}
                  </span>
                </span>
                <span className="mt-1 block text-sm text-kiosk-muted">
                  {t`Stream to the server for processing`}
                </span>
              </span>
            </button>
                </>
              : React.null}
            {offersTestMode
              ? <button
              type_="button"
              ariaPressed={testMode ? #"true" : #"false"}
              onClick={_ => onToggleTestMode()}
              className={optionClass(testMode)}>
              <span
                className={cx([
                  "flex h-12 w-12 shrink-0 items-center justify-center border-2",
                  testMode ? "border-kiosk-bg/30" : "border-kiosk-border",
                ])}>
                <Lucide.Dices \"aria-hidden"="true" size=22 />
              </span>
              <span className="min-w-0 flex-1">
                <span className="block font-extrabold leading-tight"> {t`Test mode`} </span>
                <span
                  className={cx([
                    "mt-1 block text-sm",
                    testMode ? "text-kiosk-bg/70" : "text-kiosk-muted",
                  ])}>
                  {t`No camera: Challenge runs on the server's fixed test clip.`}
                </span>
              </span>
            </button>
              : React.null}
          </div>
        </div>
          : React.null}
        {felica
          ? <div className="mt-8">
          <p className="font-mono text-sm font-semibold text-kiosk-muted">
            {t`FELICA READER (TEST)`}
          </p>
          <p className="mt-1 text-sm text-kiosk-muted">
            {t`Sony RC-S300 over USB. Tapping a transit IC card (Suica, PASMO, ICOCA, …) or a phone with one set as its Express Transit card pops up the card ID.`}
          </p>
          {if !Felica.isSupported() {
            <p className="mt-3 text-sm font-semibold text-amber-300">
              {t`This browser has no WebUSB — use Chrome or Edge on this computer.`}
            </p>
          } else {
            let button = (label, onClick, primary) =>
              <button
                type_="button"
                onClick={_ => onClick()}
                className={cx([
                  "flex min-h-12 shrink-0 items-center gap-2 border-2 px-4 font-extrabold transition-[background-color,transform] duration-150 ease-out active:translate-y-1",
                  primary
                    ? "border-kiosk-accent bg-kiosk-accent text-kiosk-bg"
                    : "border-kiosk-border bg-kiosk-raised text-white active:bg-kiosk-border",
                ])}>
                <Lucide.CreditCard \"aria-hidden"="true" />
                label
              </button>
            <div className="mt-3 flex flex-wrap items-center gap-3">
              {switch felicaStatus {
              | FelicaOff => button(t`Connect reader`, onConnectFelica, true)
              | FelicaConnecting =>
                <p className="font-mono text-sm font-semibold text-kiosk-muted"> {t`Connecting…`} </p>
              | FelicaListening(name) =>
                <>
                  <p className="min-w-0 flex-1 font-mono text-sm font-semibold text-kiosk-accent">
                    {React.string("● " ++ name ++ " · ")}
                    {t`waiting for a card`}
                  </p>
                  {button(t`Turn off`, onDisconnectFelica, false)}
                </>
              | FelicaFailed(message) =>
                <>
                  <p className="min-w-0 flex-1 text-sm font-semibold text-red-300">
                    {React.string(message)}
                  </p>
                  {button(t`Retry`, onConnectFelica, true)}
                  {button(t`Turn off`, onDisconnectFelica, false)}
                </>
              }}
            </div>
          }}
        </div>
          : React.null}
        {switch host.app {
        | Some(app) => <AboutSettings app />
        | None => React.null
        }}
      </div>
    </div>
  }
}

module CameraSheet = {
  // The live view's camera controls, over the game (capture continues).
  @react.component
  let make = (
    ~camera: KioskHost.camera,
    ~controls: KioskHost.cameraControls,
    ~busy: bool,
    ~onLens: string => unit,
    ~onMode: KioskHost.cameraMode => unit,
    ~onZoom: float => unit,
    ~onLock: bool => unit,
    ~onClose: unit => unit,
  ) =>
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-kiosk-bg/80 p-4 backdrop-blur-sm"
      onClick={_ => onClose()}>
      <div
        role="dialog"
        ariaLabel={Lingui.UtilString.t`Camera`}
        className="max-h-full w-full max-w-lg overflow-y-auto border-2 border-kiosk-border bg-kiosk-surface p-5 sm:p-6"
        onClick={event => event->ReactEvent.Mouse.stopPropagation}>
        <div className="flex items-start justify-between gap-4">
          <div>
            <p className="font-mono text-sm font-semibold text-kiosk-muted"> {t`LIVE CAMERA`} </p>
            <h2 className="mt-1 text-2xl font-extrabold text-white"> {t`Camera`} </h2>
          </div>
          <button
            type_="button"
            ariaLabel={Lingui.UtilString.t`Close camera controls`}
            onClick={_ => onClose()}
            className="flex h-14 w-14 shrink-0 items-center justify-center border-2 border-kiosk-border bg-kiosk-raised text-kiosk-muted transition-[background-color,color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-border active:text-white">
            <Lucide.X \"aria-hidden"="true" size=24 />
          </button>
        </div>
        <CameraPanel camera controls showLenses=true busy onLens onMode onZoom onLock />
      </div>
    </div>
}

module LiveHud = {
  // The live view's top bar (the native apps' HUD): the rolling buffer, the
  // auto-clip tracker and its heat, court setup, and — streaming — the viewer
  // QR and the live timer.
  @react.component
  let make = (
    ~bufferStatus: option<CaptureSession.status>,
    // The tracker streams through a live game; its heat bar shows with Auto-Rallies,
    // and how many rallies it has kept.
    ~tracking: bool,
    ~autoRallies: bool,
    ~kept: int,
    ~heat: option<Tails.streamReply>,
    ~streamError: option<string>,
    ~streamingEnabled: bool,
    ~elapsed: int,
    ~onOpenStream: unit => unit,
    ~onCourtSetup: unit => unit,
    ~onOpenSettings: unit => unit,
    // The camera controls (a running camera on a host that offers them).
    ~onOpenCamera: option<unit => unit>,
    // A saved video's name (None: the camera), and whether it has played out.
    ~video: option<string>,
    ~videoEnded: bool,
  ) => {
    let {courtSetup} = KioskHostContext.use().capabilities
    let minutes = (elapsed / 60)->Int.toString->String.padStart(2, "0")
    let seconds = (elapsed->mod(60))->Int.toString->String.padStart(2, "0")
    let pct = v => (Math.min(1., Math.max(0., v)) *. 100.)->Float.toFixed(~digits=0)
    <div
      className="absolute inset-x-0 top-0 z-10 flex h-9 items-center justify-between gap-4 border-b border-white/10 bg-black/85 px-3 backdrop-blur-sm sm:h-10 sm:px-5 lg:px-6">
      <div
        className="flex min-w-0 items-center gap-4 font-mono text-[10px] font-semibold tracking-wide sm:gap-6 sm:text-[11px] lg:text-xs">
        <span
          className={cx([
            "min-w-0 truncate",
            bufferStatus->Option.isSome ? "text-kiosk-accent" : "text-kiosk-muted",
          ])}>
          {switch bufferStatus {
          | None => t`CLIPPING UNAVAILABLE`
          | Some(status) =>
            status.bufferedSeconds >= status.targetSeconds
              ? t`BUFFER READY`
              : t`BUFFER ${status.bufferedSeconds->Float.toFixed(~digits=0)}s / ${status.targetSeconds
                  ->Float.toFixed(~digits=0)}s`
          }}
        </span>
        {switch video {
        | Some(name) =>
          <span
            className={cx([
              "flex min-w-0 items-center gap-2",
              videoEnded ? "text-amber-300" : "text-white",
            ])}
            title=name>
            <Lucide.Images \"aria-hidden"="true" className="shrink-0" size=13 />
            <span className="truncate"> {videoEnded ? t`VIDEO ENDED` : React.string(name)} </span>
          </span>
        | None => React.null
        }}
        {tracking
          ? switch (streamError, heat) {
            | (Some(message), _) =>
              <span className="min-w-0 truncate text-red-300" title=message>
                {React.string("TRACKER · " ++ message)}
              </span>
            | (None, None) =>
              <span className="whitespace-nowrap text-kiosk-muted"> {t`TRACKER · STARTING…`} </span>
            | (None, Some(_)) if autoRallies => {
                <span className="whitespace-nowrap text-white" ariaLabel="Auto-Rallies">
                  <span className="text-kiosk-accent"> {React.string("AUTO-RALLIES")} </span>
                  {React.string(" · ")}
                  {kept == 1 ? t`1 RALLY` : t`${kept->Int.toString} RALLIES`}
                </span>
              }
            | (None, Some(_)) =>
              <span className="whitespace-nowrap text-kiosk-accent"> {t`TRACKER`} </span>
            }
          : React.null}
      </div>
      <div className="flex shrink-0 items-center gap-3 sm:gap-5">
        {switch (autoRallies, heat) {
        | (true, Some(reading)) => {
            let hot = reading.phase == "hot"
            <div
              className="flex items-center gap-2 font-mono text-[10px] font-semibold tracking-wide sm:text-[11px] lg:text-xs"
              ariaLabel={"Rally heat " ++ pct(reading.avg) ++ "%" ++ (hot ? ", hot" : "")}>
              <span className="hidden text-kiosk-muted sm:inline"> {t`HEAT`} </span>
              <span className="relative h-1.5 w-14 overflow-visible rounded-full bg-white/15 sm:w-20 lg:w-28">
                <span
                  className={cx([
                    "absolute inset-y-0 left-0 rounded-full",
                    hot ? "bg-kiosk-accent" : "bg-white/60",
                  ])}
                  style={ReactDOM.Style.make(~width=pct(reading.avg) ++ "%", ())}
                />
                <span
                  className="absolute -bottom-0.5 -top-0.5 w-0.5 bg-white"
                  style={ReactDOM.Style.make(~left=pct(reading.threshold) ++ "%", ())}
                />
              </span>
              <span className={hot ? "text-kiosk-accent" : "text-white"}>
                {hot ? t`HOT` : React.string(pct(reading.avg) ++ "%")}
              </span>
            </div>
          }
        | _ => React.null
        }}
        {switch onOpenCamera {
        | Some(open_) =>
          <button
            type_="button"
            onClick={_ => open_()}
            ariaLabel={Lingui.UtilString.t`Camera controls`}
            className="flex h-9 items-center gap-1.5 px-1 font-mono text-[10px] font-semibold text-kiosk-muted transition-[color,transform] duration-150 ease-out active:translate-y-0.5 active:text-white sm:h-10 sm:text-[11px] lg:text-xs">
            <Lucide.Camera \"aria-hidden"="true" size=15 />
            <span className="hidden lg:inline"> {t`CAMERA`} </span>
          </button>
        | None => React.null
        }}
        // Settings stay reachable mid-game (switching the camera restarts the
        // buffer on the new one); the kiosk header is hidden here.
        <button
          type_="button"
          onClick={_ => onOpenSettings()}
          ariaLabel={Lingui.UtilString.t`Open kiosk settings`}
          className="flex h-9 items-center px-1 text-kiosk-muted transition-[color,transform] duration-150 ease-out active:translate-y-0.5 active:text-white sm:h-10">
          <Lucide.Settings \"aria-hidden"="true" size=15 />
        </button>
        {courtSetup
          ? <button
              type_="button"
              onClick={_ => onCourtSetup()}
              ariaLabel={Lingui.UtilString.t`Court setup`}
              className="flex h-9 items-center gap-1.5 px-1 font-mono text-[10px] font-semibold text-kiosk-muted transition-[color,transform] duration-150 ease-out active:translate-y-0.5 active:text-white sm:h-10 sm:text-[11px] lg:text-xs">
              <Lucide.Crosshair \"aria-hidden"="true" size=15 />
              <span className="hidden lg:inline"> {t`COURT`} </span>
            </button>
          : React.null}
        {streamingEnabled
          ? <>
              <button
                type_="button"
                onClick={_ => onOpenStream()}
                ariaLabel={Lingui.UtilString.t`Show stream QR code`}
                className="flex h-9 items-center gap-1.5 px-1 font-mono text-[10px] font-semibold text-kiosk-muted transition-[color,transform] duration-150 ease-out active:translate-y-0.5 active:text-white sm:h-10 sm:text-[11px] lg:text-xs">
                <Lucide.QrCode \"aria-hidden"="true" size=15 />
                <span className="hidden lg:inline"> {t`STREAM QR`} </span>
              </button>
              <div
                className="flex items-center gap-2 whitespace-nowrap font-mono text-[10px] font-semibold tracking-wide text-red-400 sm:text-[11px] lg:text-xs">
                <span className="h-1.5 w-1.5 bg-red-500" />
                {React.string("LIVE")}
                <span className="hidden sm:inline"> {React.string("· " ++ minutes ++ ":" ++ seconds)} </span>
              </div>
            </>
          : React.null}
      </div>
    </div>
  }
}

module ClipButton = {
  // One clip in a list: its length; a rally clip in the accent, a hot one red.
  @react.component
  let make = (~clip: clipState, ~rally: bool, ~hot: bool, ~selected: bool, ~onSelect: unit => unit) => {
    let seconds = clip.durationSeconds->Float.toFixed(~digits=0)
    <button
      type_="button"
      onClick={_ => onSelect()}
      ariaPressed={selected ? #"true" : #"false"}
      ariaLabel={(hot ? "Hot rally" : rally ? "Rally" : "Manual") ++ " clip, " ++ seconds ++ " seconds"}
      className={cx([
        "flex min-h-10 min-w-16 items-center justify-center gap-1.5 whitespace-nowrap rounded-full border px-3 font-mono text-sm font-semibold transition-[background-color,border-color,transform] duration-150 ease-out active:translate-y-0.5 lg:min-h-12 lg:min-w-20 lg:text-base",
        hot
          ? "border-red-500 bg-red-500 text-white"
          : rally
          ? "border-kiosk-accent/50 bg-white/5 text-kiosk-accent"
          : "border-white/40 bg-white/5 text-white",
        selected ? "ring-2 ring-white ring-offset-2 ring-offset-black" : "",
      ])}>
      {hot
        ? <Lucide.Flame \"aria-hidden"="true" className="fill-current" size=17 />
        : <Lucide.Film \"aria-hidden"="true" size=17 />}
      {React.string(seconds ++ "s")}
    </button>
  }
}

// Whether a rally clip is hot by the current bar.
let isHotClip = (rules: KioskHost.autoRallies, clip: clipState) =>
  clip.heat->Option.mapOr(false, heat => rules->KioskHost.isHot(heat))

module ClipList = {
  // Over the live view's bottom-left: one counter for every clip of the
  // session — hand-made and Auto-Rallies' — and how many are hot; it opens
  // their list.
  @react.component
  let make = (~clips: array<clipState>, ~rules: KioskHost.autoRallies, ~onOpen: unit => unit) => {
    let count = clips->Array.length
    let hotCount = clips->Array.filter(isHotClip(rules, _))->Array.length
    count == 0
      ? React.null
      : <aside
          ariaLabel="Captured clips"
          className="absolute bottom-[4.25rem] left-3 z-10 sm:bottom-[4.75rem] sm:left-5 lg:bottom-[5.75rem] lg:left-6">
          <button
            type_="button"
            onClick={_ => onOpen()}
            ariaLabel={"Clips: " ++
            count->Int.toString ++
            (hotCount > 0 ? ", " ++ hotCount->Int.toString ++ " hot" : "") ++ ". Open list"}
            className="flex h-11 shrink-0 items-center gap-2 rounded-full border border-white/15 bg-black/80 py-1 pl-3.5 pr-1 text-sm backdrop-blur-sm transition-transform duration-150 ease-out active:translate-y-0.5 sm:h-12 lg:h-14 lg:gap-3 lg:pl-4 lg:pr-1.5 lg:text-base">
            <Lucide.Film \"aria-hidden"="true" className="size-4 text-white lg:size-5" />
            <span className="whitespace-nowrap font-bold text-white"> {t`Clips`} </span>
            <span
              className="flex h-9 min-w-9 items-center justify-center rounded-full bg-white px-2.5 font-mono font-bold text-kiosk-bg sm:h-10 sm:min-w-10 lg:h-11 lg:min-w-11 lg:text-lg">
              {React.int(count)}
            </span>
            {hotCount > 0
              ? <span
                  className="flex h-9 items-center gap-1 rounded-full bg-red-500 px-2.5 font-mono font-bold text-white sm:h-10 lg:h-11 lg:text-lg">
                  <Lucide.Flame \"aria-hidden"="true" className="size-3.5 fill-current lg:size-4" />
                  {React.int(hotCount)}
                </span>
              : React.null}
          </button>
        </aside>
  }
}

module ClipsSheet = {
  // Every clip of the session (newest first), hand-made and Auto-Rallies',
  // all or only the hot ones, from the counter over the video — a quick look:
  // a clip opens over it; Review Clips goes on to the review screen (where
  // clips are deleted and exported).
  @react.component
  let make = (
    ~clips: array<clipState>,
    ~rules: KioskHost.autoRallies,
    ~onSelect: clipState => unit,
    ~onReview: unit => unit,
    ~onClose: unit => unit,
  ) => {
    let (hotOnly, setHotOnly) = React.useState(() => false)
    let hot = clips->Array.filter(isHotClip(rules, _))
    let shown = hotOnly ? hot : clips
    let manual = clips->Array.filter(clip => clip.heat->Option.isNone)->Array.length
    let auto = clips->Array.length - manual
    let filter = selected =>
      cx([
        "flex min-h-11 items-center justify-center gap-1.5 whitespace-nowrap rounded-full px-4 text-sm font-bold transition-[background-color,color] duration-150 ease-out",
        selected,
      ])
    <div className="absolute inset-0 z-40">
      <button
        type_="button"
        ariaLabel={Lingui.UtilString.t`Close clips`}
        onClick={_ => onClose()}
        className="absolute inset-0 bg-black/60"
      />
      <section
        role="dialog"
        ariaModal=true
        ariaLabelledby="auto-clips-heading"
        className="absolute bottom-0 left-1/2 flex max-h-[75%] w-full max-w-2xl -translate-x-1/2 flex-col rounded-t-[28px] bg-kiosk-surface px-6 pb-6 pt-3">
        <span ariaHidden=true className="mx-auto block h-1.5 w-12 rounded-full bg-white/30" />
        <div className="mt-4 flex items-start justify-between gap-4">
          <div>
            <h2 id="auto-clips-heading" className="text-2xl font-extrabold text-white"> {t`Clips`} </h2>
            <p className="mt-1 text-sm text-kiosk-muted">
              {React.string(clipsCount(clips->Array.length))}
              {manual > 0 && auto > 0
                ? React.string(" · " ++ Lingui.UtilString.t`${manual->Int.toString} manual, ${auto->Int.toString} auto`)
                : React.null}
              {hot->Array.length > 0
                ? <>
                    {React.string(" · ")}
                    <span className="font-semibold text-red-400">
                      {t`${hot->Array.length->Int.toString} hot`}
                    </span>
                  </>
                : React.null}
            </p>
          </div>
          <button
            type_="button"
            onClick={_ => onClose()}
            ariaLabel={Lingui.UtilString.t`Close`}
            className="flex h-12 w-12 shrink-0 items-center justify-center rounded-full bg-white/10 text-white transition-transform duration-150 ease-out active:scale-95">
            <Lucide.X \"aria-hidden"="true" size=20 />
          </button>
        </div>
        {hot->Array.length > 0
          ? <div
              role="radiogroup"
              ariaLabel={Lingui.UtilString.t`Filter clips`}
              className="mt-5 grid w-full max-w-xs grid-cols-2 gap-1 rounded-full bg-white/10 p-1">
              <button
                type_="button"
                role="radio"
                ariaChecked={hotOnly ? #"false" : #"true"}
                onClick={_ => setHotOnly(_ => false)}
                className={filter(hotOnly ? "text-white" : "bg-white text-kiosk-bg")}>
                {t`All`}
              </button>
              <button
                type_="button"
                role="radio"
                ariaChecked={hotOnly ? #"true" : #"false"}
                onClick={_ => setHotOnly(_ => true)}
                className={filter(hotOnly ? "bg-red-500 text-white" : "text-white")}>
                <Lucide.Flame \"aria-hidden"="true" className="fill-current" size=15 />
                {t`Hot`}
              </button>
            </div>
          : React.null}
        <div className="mt-5 min-h-0 flex-1 overflow-y-auto">
          <div className="flex flex-wrap gap-2">
            {shown
            ->Array.map(clip =>
              <ClipButton
                key=clip.url
                clip
                rally={clip.heat->Option.isSome}
                hot={isHotClip(rules, clip)}
                selected=false
                onSelect={() => onSelect(clip)}
              />
            )
            ->React.array}
          </div>
        </div>
        <button
          type_="button"
          onClick={_ => onReview()}
          className="mt-6 flex min-h-16 w-full shrink-0 items-center justify-center gap-3 rounded-2xl bg-kiosk-accent text-lg font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-0.5 active:bg-kiosk-accentDark">
          <Icons.LayoutGrid \"aria-hidden"="true" size=22 />
          {t`Review Clips`}
        </button>
      </section>
    </div>
  }
}

module RallyTuner = {
  // Auto-Rallies' settings over the live view (from the switch's level button).
  @react.component
  let make = (
    ~rules: KioskHost.autoRallies,
    ~onRules: KioskHost.autoRallies => unit,
    ~onClose: unit => unit,
  ) =>
    <div
      role="dialog"
      ariaLabel="Auto-Rallies"
      className="absolute bottom-[4.25rem] right-3 z-30 w-[min(400px,calc(100%-1.5rem))] rounded-[24px] border border-white/15 bg-black/90 p-4 backdrop-blur-xl sm:bottom-[4.75rem] sm:right-5 lg:bottom-[5.75rem] lg:right-6">
      <div className="mb-4 flex items-start justify-between gap-4 px-1">
        <div>
          <h2 className="text-lg font-extrabold text-white"> {React.string("Auto-Rallies")} </h2>
          <p className="mt-0.5 text-sm text-kiosk-muted"> {t`What gets kept of each rally.`} </p>
        </div>
        <button
          type_="button"
          onClick={_ => onClose()}
          ariaLabel={Lingui.UtilString.t`Close`}
          className="flex h-12 w-12 shrink-0 items-center justify-center rounded-full bg-white/10 text-white transition-transform duration-150 ease-out active:scale-95">
          <Lucide.X \"aria-hidden"="true" size=20 />
        </button>
      </div>
      <AutoRalliesSettings rules onRules />
    </div>
}

module LiveControls = {
  // The live view's bottom bar: end the session, auto-clip on/off, clip the
  // last rally, and Check call (the Challenge). On a phone the first three
  // are icons alone (named for screen readers): labelled, the four need
  // ~440 px.
  @react.component
  let make = (
    ~onAction: liveAction => unit,
    ~onEnd: unit => unit,
    ~clipEnabled: bool,
    ~clipping: bool,
    ~testMode: bool,
    ~autoRallies: KioskHost.autoRallies,
    ~onToggleAutoRallies: unit => unit,
    ~tunerOpen: bool,
    ~onToggleTuner: unit => unit,
    // A rally's review to open, and whether a rally is in play (Check call
    // reviews it); with neither, Check call reviews the last seconds.
    ~rallyReady: bool,
    ~rallyInPlay: bool,
  ) => {
    let clipDisabled = !clipEnabled || clipping
    // Test mode swaps the buffer for the server's fixed clip.
    let checkDisabled = (!clipEnabled && !testMode && !rallyReady) || clipping
    // 44 → 48 → 56 px with the screen: touchable without eating the video.
    let pill = "flex h-11 items-center justify-center gap-2 whitespace-nowrap rounded-full border text-sm font-bold backdrop-blur-sm transition-[background-color,border-color,color,transform] duration-150 ease-out active:translate-y-0.5 disabled:cursor-not-allowed disabled:opacity-40 disabled:active:translate-y-0 sm:h-12 lg:h-14 lg:text-base"
    <nav
      ariaLabel="Live session controls"
      className="absolute inset-x-0 bottom-0 z-20 px-3 pb-3 sm:px-5 sm:pb-4 lg:px-6 lg:pb-5">
      <div className="mx-auto flex w-full max-w-[1800px] items-end justify-between gap-2 lg:gap-3">
        <button
          type_="button"
          onClick={_ => onEnd()}
          ariaLabel={Lingui.UtilString.t`End session`}
          className={cx([pill, "shrink-0 border-white/40 bg-black/80 px-3.5 text-white active:bg-black sm:px-4 lg:px-5"])}>
          <Lucide.Square \"aria-hidden"="true" className="size-3.5 fill-current lg:size-4" />
          <span className="hidden sm:inline"> {t`End session`} </span>
          <span className="sm:hidden"> {t`End`} </span>
        </button>
        <div className="flex flex-1 items-stretch justify-end gap-2 sm:flex-none lg:gap-3">
          <div
            className={cx([
              "flex h-11 flex-1 items-stretch overflow-hidden rounded-full border backdrop-blur-sm transition-[border-color] duration-150 ease-out sm:h-12 sm:flex-none lg:h-14",
              autoRallies.on ? "border-kiosk-accent" : "border-white/40",
            ])}>
            <button
              type_="button"
              role="switch"
              ariaChecked={autoRallies.on ? #"true" : #"false"}
              ariaLabel="Auto-Rallies"
              onClick={_ => onToggleAutoRallies()}
              className={cx([
                "flex flex-1 items-center justify-center gap-2 whitespace-nowrap px-3 text-sm font-bold transition-[background-color,color] duration-150 ease-out sm:px-4 lg:text-base",
                autoRallies.on ? "bg-kiosk-accent/90 text-kiosk-bg" : "bg-black/80 text-white",
              ])}>
              <Lucide.Sparkles \"aria-hidden"="true" className="size-4 lg:size-5" />
              <span className="hidden md:inline"> {React.string("Auto-Rallies")} </span>
              <span
                className={cx([
                  "border px-1.5 py-0.5 font-mono text-[10px] lg:text-xs",
                  autoRallies.on ? "border-kiosk-bg/40" : "border-white/30 text-kiosk-muted",
                ])}>
                {autoRallies.on ? t`ON` : t`OFF`}
              </span>
            </button>
            {autoRallies.on
              ? <button
                  type_="button"
                  onClick={_ => onToggleTuner()}
                  ariaExpanded=tunerOpen
                  ariaLabel={Lingui.UtilString.t`Auto-Rallies settings`}
                  className={cx([
                    "flex items-center gap-1.5 whitespace-nowrap border-l border-kiosk-bg/30 px-3 text-sm font-bold transition-[background-color] duration-150 ease-out lg:px-4 lg:text-base",
                    tunerOpen ? "bg-kiosk-accentDark text-kiosk-bg" : "bg-kiosk-accent/90 text-kiosk-bg active:bg-kiosk-accentDark",
                  ])}>
                  <span className="hidden lg:inline">
                    {switch autoRallies.level {
                    | KioskHost.EveryRally => t`Every rally`
                    | KioskHost.HotRallies =>
                      t`Hot · ${(autoRallies.minHeat *. 100.)->Float.toFixed(~digits=0)}`
                    }}
                  </span>
                  <span className="lg:hidden"> {t`Level`} </span>
                  <Lucide.ChevronUp
                    \"aria-hidden"="true"
                    className={cx(["size-4 transition-transform duration-150 ease-out", tunerOpen ? "rotate-180" : ""])}
                  />
                </button>
              : React.null}
          </div>
          <button
            type_="button"
            disabled=clipDisabled
            ariaLabel={Lingui.UtilString.t`Clip rally`}
            onClick={_ => onAction(RallyClip)}
            className={cx([
              pill,
              "flex-1 border-white/40 bg-black/80 px-3 text-white active:bg-black sm:flex-none sm:px-4 lg:px-5",
            ])}>
            <Lucide.Film \"aria-hidden"="true" className="size-4 lg:size-5" />
            <span className="hidden sm:inline"> {clipping ? t`Clipping…` : t`Clip rally`} </span>
            <span className="sm:hidden"> {t`Clip`} </span>
          </button>
          <button
            type_="button"
            disabled=checkDisabled
            ariaLabel={Lingui.UtilString.t`Check call`}
            title={rallyInPlay
              ? Lingui.UtilString.t`Reviews the rally in play`
              : rallyReady
              ? Lingui.UtilString.t`Opens the last rally`
              : Lingui.UtilString.t`Reviews the last seconds of play`}
            onClick={_ => onAction(Challenge)}
            className={cx([
              pill,
              "flex-1 border-kiosk-accent bg-kiosk-accent px-4 font-extrabold text-kiosk-bg backdrop-blur-none active:bg-kiosk-accentDark sm:flex-none sm:px-5 lg:min-w-40 lg:px-6",
            ])}>
            <Lucide.ScanLine \"aria-hidden"="true" className="size-4 lg:size-5" />
            <span className="hidden sm:inline"> {t`Check call`} </span>
            <span className="sm:hidden"> {t`Check`} </span>
          </button>
        </div>
      </div>
    </nav>
  }
}

// Saving a clip keeps its court calibration beside it as `<name>.court.pkl` —
// the confirmed kiosk anchors solved for the clip's own frame
// (Tails.kioskCourtFile) — so offline tools (tools/ball_trails.py,
// shotfinder.py) find the calibration next to the video. The calibration is
// prepared when playback opens: a download started after an await falls
// outside the tap, and Safari blocks it.
module ClipSave = {
  type sidecar = Preparing | Ready(string) | NotSaved(string)

  let blobUrlOfBase64: string => string = %raw(`(b64) => {
    const bin = atob(b64);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    return URL.createObjectURL(new Blob([bytes], { type: "application/octet-stream" }));
  }`)
  // Revoked late: revoking right after a.click() can cancel the download.
  let revokeLater: string => unit = %raw(`(url) => { setTimeout(() => URL.revokeObjectURL(url), 60000); }`)
  let downloadUrl: (string, string) => unit = %raw(`(url, filename) => {
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
  }`)

  let prepare = async (host: KioskHost.t, clip: clipState): sidecar => {
    let (width, height) = await Tails.urlVideoSize(clip.url)
    if width <= 0 || height <= 0 {
      NotSaved("the clip's frame size is unreadable")
    } else {
      switch KioskCourtCalib.loadStoredPlaced(~view=clip.view, ~width, ~height) {
      | None =>
        NotSaved(
          "no confirmed court for " ++
          width->Int.toString ++
          "x" ++
          height->Int.toString ++ " frames — confirm the court first",
        )
      | Some(placed) =>
        // The states as CONFIRMED (stored at confirm time): the saved clip's pkl
        // records which corners were placed, hidden or restored-unchecked.
        let corners =
          placed->Array.map((a): Tails.courtCorner => {name: a.name, x: a.x, y: a.y, state: ?a.state})
        switch await host.court.file(~width, ~height, ~corners) {
        | Ok({ok: true, pklBase64}) =>
          switch pklBase64->Nullable.toOption {
          | Some(b64) => Ready(blobUrlOfBase64(b64))
          | None => NotSaved("the analysis server sent no file")
          }
        | Ok(result) => NotSaved(result.message)
        | Error(message) =>
          NotSaved(
            String.includes(message, "Cannot query field")
              ? "restart the analysis server to enable it"
              : message,
          )
        }
      }
    }
  }

  // The clip's court file, prepared while its playback is open.
  let useSidecar = (host: KioskHost.t, clip: clipState): sidecar => {
    let (sidecar, setSidecar) = React.useState(() => Preparing)
    React.useEffect1(() => {
      let cancelled = ref(false)
      let made = ref(None)
      setSidecar(_ => Preparing)
      let run = async () => {
        let outcome = await prepare(host, clip)
        switch outcome {
        | Ready(url) => made := Some(url)
        | _ => ()
        }
        if cancelled.contents {
          made.contents->Option.forEach(revokeLater)
        } else {
          setSidecar(_ => outcome)
        }
      }
      run()->ignore
      Some(
        () => {
          cancelled := true
          made.contents->Option.forEach(revokeLater)
        },
      )
    }, [clip.url])
    sidecar
  }

  // What Save reports once the files are on their way.
  let savedMessage = (sidecar: sidecar) =>
    switch sidecar {
    | Ready(_) => Lingui.UtilString.t`Clip saved with its court calibration`
    | Preparing => Lingui.UtilString.t`Clip saved — the court calibration was still being prepared`
    | NotSaved(reason) => Lingui.UtilString.t`Clip saved — court calibration not saved: ${reason}`
    }
}

module ExportProgress = {
  // An export rendering on the device: what it is doing and how far along.
  @react.component
  let make = (~label: string, ~fraction: float) =>
    <>
      <div className="flex justify-between gap-4 text-sm font-semibold">
        <span> {React.string(label)} </span>
        <span className="font-mono"> {React.string((fraction *. 100.)->Float.toFixed(~digits=0) ++ "%")} </span>
      </div>
      <div className="mt-2 h-3 overflow-hidden rounded-full bg-white/10">
        <div
          className="h-full rounded-full bg-kiosk-accent transition-[width] duration-100 ease-linear"
          style={ReactDOM.Style.make(~width=(fraction *. 100.)->Float.toFixed(~digits=1) ++ "%", ())}
        />
      </div>
    </>
}

module ExportChoice = {
  // Save or Share, for a clip the host can draw the ball's trail over: the
  // clip as it is, or with the trail and the bounce pulses — rendered on the
  // device first either way (the export carries the pkuru.com mark), which
  // takes a moment.
  type phase = Choose | Rendering(bool, float) | Failed(string)

  @react.component
  let make = (
    ~title: string,
    // The export, with the trail or without, told its progress.
    ~onExport: (~trails: bool, float => unit) => promise<result<unit, string>>,
    ~onClose: unit => unit,
  ) => {
    let (phase, setPhase) = React.useState(() => Choose)
    let run = (~trails) => {
      setPhase(_ => Rendering(trails, 0.))
      let go = async () =>
        switch await onExport(~trails, fraction => setPhase(_ => Rendering(trails, fraction))) {
        | Ok() => onClose()
        | Error(message) => setPhase(_ => Failed(message))
        }
      go()->ignore
    }
    let option = "flex min-h-16 w-full items-center gap-4 rounded-2xl border-2 px-4 text-left transition-[background-color,transform] duration-150 ease-out active:translate-y-0.5"
    <div role="dialog" ariaLabel=title className="rounded-[28px] bg-black/85 p-4 text-white backdrop-blur-xl">
      <div className="mb-3 flex items-center justify-between gap-4 px-1">
        <h2 className="text-lg font-extrabold"> {React.string(title)} </h2>
        {switch phase {
        | Rendering(_) => React.null
        | _ =>
          <button
            type_="button"
            onClick={_ => onClose()}
            ariaLabel={Lingui.UtilString.t`Close`}
            className="flex h-11 w-11 items-center justify-center rounded-full bg-white/10 transition-transform duration-150 ease-out active:scale-95">
            <Lucide.X \"aria-hidden"="true" size=19 />
          </button>
        }}
      </div>
      {switch phase {
      | Rendering(trails, fraction) =>
        <div ariaLive=#polite className="px-1 pb-1">
          <ExportProgress label={trails ? Lingui.UtilString.t`Adding ball trails…` : Lingui.UtilString.t`Preparing video…`} fraction />
        </div>
      | Choose | Failed(_) =>
        <div className="grid gap-2">
          <button
            type_="button"
            onClick={_ => run(~trails=false)}
            className={cx([option, "border-white/15 bg-white/5"])}>
            <Lucide.Film \"aria-hidden"="true" className="shrink-0 text-kiosk-muted" size=22 />
            <span className="font-extrabold"> {t`Original`} </span>
          </button>
          <button
            type_="button"
            onClick={_ => run(~trails=true)}
            className={cx([option, "border-kiosk-accent bg-kiosk-accent/10"])}>
            <Lucide.Sparkles \"aria-hidden"="true" className="shrink-0 text-kiosk-accent" size=22 />
            <span>
              <span className="block font-extrabold"> {t`With ball trails`} </span>
              <span className="block text-sm text-kiosk-muted">
                {t`The ball's path and its bounces drawn over the video`}
              </span>
            </span>
          </button>
          {switch phase {
          | Failed(message) =>
            <p role="alert" className="px-1 text-sm font-semibold text-red-300"> {React.string(message)} </p>
          | _ => React.null
          }}
        </div>
      }}
    </div>
  }
}

// m:ss
let clockTime = (seconds: float) => {
  let total = Math.max(0., seconds)->Math.floor->Float.toInt
  (total / 60)->Int.toString ++ ":" ++ (total->mod(60))->Int.toString->String.padStart(2, "0")
}

module ScrubBar = {
  // The standard scrub bar (the design's live scrub controls): where the
  // video is and how long it is, either side of a track from its start to
  // its end. Drag along the track to scrub (`onScrub` as it moves, from the
  // grab; `onRelease` where it is let go); the arrow keys move 5 s.
  @react.component
  let make = (
    ~label: string,
    ~position: float,
    ~duration: float,
    ~onScrub: float => unit,
    ~onRelease: float => unit,
  ) => {
    let (held, setHeld) = React.useState(() => None)
    let holding = React.useRef(false)
    let at = e => {
      let rect = PinchZoom.getBoundingClientRect(PinchZoom.currentTarget(e))
      Math.max(0., Math.min(1., (PinchZoom.clientX(e) -. rect.left) /. Math.max(rect.width, 1.))) *. duration
    }
    let move = e => {
      let t = at(e)
      setHeld(_ => Some(t))
      onScrub(t)
    }
    let grab = e =>
      if duration > 0. {
        PinchZoom.capture(e)
        holding.current = true
        move(e)
      }
    let drag = e =>
      if holding.current {
        move(e)
      }
    let release = e =>
      if holding.current {
        holding.current = false
        setHeld(_ => None)
        onRelease(at(e))
      }
    let shown = held->Option.getOr(position)
    let pct = (duration > 0. ? Math.min(1., shown /. duration) *. 100. : 0.)->Float.toFixed(~digits=2) ++ "%"
    <div className="flex min-w-0 items-center gap-3 px-2">
      <span className="w-10 shrink-0 font-mono text-xs font-semibold tabular-nums text-white">
        {React.string(clockTime(shown))}
      </span>
      <div
        role="slider"
        tabIndex=0
        ariaLabel=label
        ariaValuemin=0.
        ariaValuemax=duration
        ariaValuenow=shown
        ariaValuetext={clockTime(shown) ++ " / " ++ clockTime(duration)}
        onPointerDown=grab
        onPointerMove=drag
        onPointerUp=release
        onPointerCancel=release
        onKeyDown={e =>
          switch ReactEvent.Keyboard.key(e) {
          | "ArrowLeft" => onRelease(Math.max(0., shown -. 5.))
          | "ArrowRight" => onRelease(Math.min(duration, shown +. 5.))
          | _ => ()
          }}
        className="relative h-12 min-w-0 flex-1 cursor-pointer touch-none">
        <div className="absolute inset-x-0 top-1/2 h-1.5 -translate-y-1/2 rounded-full bg-white/20" />
        <div
          className="absolute left-0 top-1/2 h-1.5 -translate-y-1/2 rounded-full bg-white"
          style={ReactDOM.Style.make(~width=pct, ())}
        />
        <span
          ariaHidden=true
          className={cx([
            "absolute top-1/2 size-5 -translate-x-1/2 -translate-y-1/2 rounded-full bg-white transition-transform duration-150 ease-out",
            held->Option.isSome ? "scale-125" : "",
          ])}
          style={ReactDOM.Style.make(~left=pct, ())}
        />
      </div>
      <span className="w-10 shrink-0 text-right font-mono text-xs font-semibold tabular-nums text-white/60">
        {React.string(duration > 0. ? clockTime(duration) : "--:--")}
      </span>
    </div>
  }
}

module DeleteExportedOffer = {
  // On a host that keeps clips (the apps' library): the clips just saved or
  // shared have left the device, so they can go from it now — or stay.
  @react.component
  let make = (~count: int, ~onDelete: unit => unit, ~onKeep: unit => unit) =>
    <div
      role="group"
      ariaLabel={Lingui.UtilString.t`Delete the exported clips`}
      className="flex flex-wrap items-center justify-center gap-3 rounded-[24px] bg-black/85 px-5 py-3 text-white">
      <span className="font-semibold">
        {count == 1 ? t`Delete it from this device?` : t`Delete the ${clipsCount(count)} from this device?`}
      </span>
      <span className="flex gap-2">
        <button
          type_="button"
          onClick={_ => onDelete()}
          className="flex min-h-11 items-center gap-2 rounded-full bg-red-500 px-4 font-bold text-white transition-transform duration-150 ease-out active:scale-95">
          <Lucide.Trash2 \"aria-hidden"="true" size=17 />
          {t`Delete`}
        </button>
        <button
          type_="button"
          onClick={_ => onKeep()}
          className="flex min-h-11 items-center rounded-full bg-white/15 px-4 font-bold text-white transition-transform duration-150 ease-out active:scale-95">
          {t`Keep`}
        </button>
      </span>
    </div>
}

module ClipPlaybackScreen = {
  // A saved clip, full screen (the native apps' clip player): share, save,
  // delete, and the standard scrub bar with play/pause, frame steps and speed.
  // An auto clip can show the heat timeline it was cut from.
  @send external play: Dom.element => promise<unit> = "play"
  @send external pause: Dom.element => unit = "pause"
  @get external isPaused: Dom.element => bool = "paused"
  @get external currentTime: Dom.element => float = "currentTime"
  @set external setCurrentTime: (Dom.element, float) => unit = "currentTime"
  @set external setPlaybackRate: (Dom.element, float) => unit = "playbackRate"
  @set external setMuted: (Dom.element, bool) => unit = "muted"
  @val external requestAnimationFrame: (float => unit) => int = "requestAnimationFrame"
  @val external cancelAnimationFrame: int => unit = "cancelAnimationFrame"

  @react.component
  let make = (
    ~clip: clipState,
    ~auto: bool,
    // Told when the clip was saved (to the device, or downloaded): it counts as exported.
    ~onSaved: unit => unit=() => (),
    ~onDelete: unit => unit,
    ~onDone: unit => unit,
  ) => {
    let host = KioskHostContext.use()
    let videoRef = React.useRef(Nullable.null)
    let (playing, setPlaying) = React.useState(() => false)
    let (rate, setRate) = React.useState(() => 1.)
    let (muted, setMutedState) = React.useState(() => true)
    let (now, setNow) = React.useState(() => 0.)
    let (heatOpen, setHeatOpen) = React.useState(() => false)
    let (chrome, setChrome) = React.useState(() => true)
    // Save or Share asked on a clip the host can draw the ball's trail over.
    let (choice, setChoice) = React.useState(() => (None: option<[#save | #share]>))
    // The host renders exports, and can draw this clip's trail.
    let canTrail = clip.trails == Some(true) && host.deviceExport->Option.isSome
    // An export rendering with no choice asked (a clip without a trail): how far along.
    let (rendering, setRendering) = React.useState(() => (None: option<float>))
    // An export is asked or under way: Save and Share wait.
    let exporting = rendering->Option.isSome || choice->Option.isSome
    // Kiosk mode: players take clips by QR code; the device's own exports are the operator's.
    let lock = KioskLock.use()
    let kioskOn = lock->KioskLock.isOn
    // What the last Save or Share came to: done (a check) or failed.
    let (status, setStatus) = React.useState(() => (None: option<(bool, string)>))
    let (share, setShare) = React.useState(() => (None: option<unit => promise<bool>>))
    let sidecar = ClipSave.useSidecar(host, clip)
    // Saved or shared, on a host that keeps clips: offered to go from the device.
    let (offerDelete, setOfferDelete) = React.useState(() => false)
    let exported = () => {
      onSaved()
      if host.library->Option.isSome {
        setOfferDelete(_ => true)
      }
    }
    let timeline = FrameTimeline.make(
      ~frameTimes=clip.frameTimes,
      ~fps=FrameTimeline.medianFps(clip.frameTimes),
    )
    let duration = Math.max(clip.durationSeconds, 0.1)

    // Playback time at display rate, for the frame readout.
    React.useEffect0(() => {
      let handle = ref(None)
      let rec tick = _ => {
        switch videoRef.current->Nullable.toOption {
        | Some(el) => {
            let t = el->currentTime
            setNow(previous => Math.abs(previous -. t) > 0.005 ? t : previous)
          }
        | None => ()
        }
        handle := Some(requestAnimationFrame(tick))
      }
      handle := Some(requestAnimationFrame(tick))
      Some(() => handle.contents->Option.forEach(cancelAnimationFrame))
    })

    React.useEffect1(() => {
      switch status {
      | Some(_) =>
        let timer = setTimeout(() => setStatus(_ => None), 2800)
        Some(() => clearTimeout(timer))
      | None => None
      }
    }, [status])

    // The share action is readied ahead of the tap (see KioskHost.prepareShare).
    React.useEffect1(() => {
      let cancelled = ref(false)
      setShare(_ => None)
      let run = async () => {
        let action = await host.prepareShare(clip)
        if !cancelled.contents {
          setShare(_ => action)
        }
      }
      run()->ignore
      Some(() => cancelled := true)
    }, [clip.url])

    let withVideo = (f: Dom.element => unit) => videoRef.current->Nullable.toOption->Option.forEach(f)
    let togglePlay = () =>
      withVideo(el =>
        if el->isPaused {
          el->setPlaybackRate(rate)
          el->play->ignore
        } else {
          el->pause
        }
      )
    let stepBy = (frames: int) =>
      withVideo(el => {
        el->pause
        el->setCurrentTime(
          Math.max(0., Math.min(duration, timeline->FrameTimeline.stepFrames(el->currentTime, frames))),
        )
      })
    let cycleRate = () => {
      let next = rate == 1. ? 0.5 : rate == 0.5 ? 0.25 : 1.
      setRate(_ => next)
      withVideo(el => el->setPlaybackRate(next))
    }
    // Dragged: paused while held, playing on from where it is let go if it was.
    let scrubbing = React.useRef(None)
    let scrub = t =>
      withVideo(el => {
        if scrubbing.current->Option.isNone {
          scrubbing.current = Some(!(el->isPaused))
          el->pause
        }
        el->setCurrentTime(t)
      })
    let release = t =>
      withVideo(el => {
        el->setCurrentTime(t)
        if scrubbing.current == Some(true) {
          el->setPlaybackRate(rate)
          el->play->ignore
        }
        scrubbing.current = None
      })
    let toggleSound = () => {
      let next = !muted
      setMutedState(_ => next)
      withVideo(el => el->setMuted(next))
    }
    // Downloaded as it is (a browser).
    let download = () => {
      // One name for both files, so the tools pair them (<name>.mp4, <name>.court.pkl).
      let name = "courtside-rally-" ++ Date.now()->Float.toString
      ClipSave.downloadUrl(clip.url, name ++ ".mp4")
      switch sidecar {
      | Ready(url) => ClipSave.downloadUrl(url, name ++ ".court.pkl")
      | Preparing | NotSaved(_) => ()
      }
      onSaved()
      setStatus(_ => Some((true, ClipSave.savedMessage(sidecar))))
    }
    // Rendered on the device (`deviceExport`), then saved or shared.
    let exportClip = async (deviceExport: KioskHost.deviceExport, kind, ~trails, ~onProgress) =>
      switch kind {
      | #save =>
        switch await deviceExport.save(clip, ~trails, ~onProgress) {
        | Ok() => {
            exported()
            setStatus(_ => Some((
              true,
              trails ? Lingui.UtilString.t`Saved with ball trails` : Lingui.UtilString.t`Saved to Photos`,
            )))
            Ok()
          }
        | Error(message) => Error(message)
        }
      | #share =>
        switch await deviceExport.share(clip, ~trails, ~onProgress) {
        | Ok(shared) => {
            if shared {
              exported()
              setStatus(_ => Some((true, Lingui.UtilString.t`Clip shared`)))
            }
            Ok()
          }
        | Error(message) => Error(message)
        }
      }
    // Save or Share tapped: a clip with a trail asks which; one without renders as it is.
    let exportTapped = (deviceExport: KioskHost.deviceExport, kind) =>
      if canTrail {
        setChoice(_ => Some(kind))
      } else {
        setRendering(_ => Some(0.))
        let run = async () => {
          let result = await exportClip(deviceExport, kind, ~trails=false, ~onProgress=fraction =>
            setRendering(_ => Some(fraction))
          )
          setRendering(_ => None)
          switch result {
          | Ok() => ()
          | Error(message) => setStatus(_ => Some((false, message)))
          }
        }
        run()->ignore
      }
    let shareClip = (action: unit => promise<bool>) => {
      let run = async () =>
        if await action() {
          exported()
          setStatus(_ => Some((true, Lingui.UtilString.t`Clip shared`)))
        }
      run()->ignore
    }
    let sourceLabel = auto ? t`RALLY CLIP` : t`RECENT CLIP`
    let rateLabel = rate == 1. ? "1x" : rate == 0.5 ? "0.5x" : "0.25x"

    // The video fills the screen under floating glass chrome; tapping the
    // video hides the chrome (and brings it back).
    let fade = cx([
      "transition-opacity duration-200 ease-out",
      chrome ? "opacity-100" : "pointer-events-none opacity-0",
    ])
    let pill = "flex min-h-14 items-center gap-2 whitespace-nowrap rounded-full px-5 font-bold transition-transform duration-150 ease-out active:scale-95"
    <div className="relative h-full overflow-hidden bg-black">
      <video
        ref={ReactDOM.Ref.domRef(videoRef)}
        src=clip.url
        playsInline=true
        autoPlay=true
        muted=true
        onClick={_ => setChrome(shown => !shown)}
        onPlay={_ => setPlaying(_ => true)}
        onPause={_ => setPlaying(_ => false)}
        className="absolute inset-0 h-full w-full object-contain"
      />
      <div className={cx(["absolute inset-x-0 top-0 z-20 flex items-start justify-between gap-3 px-4 pt-5 sm:px-8 sm:pt-7", fade])}>
        <button
          type_="button"
          onClick={_ => onDone()}
          ariaLabel={Lingui.UtilString.t`Done`}
          className="flex h-14 w-14 shrink-0 items-center justify-center rounded-full bg-black/55 text-white backdrop-blur-md transition-transform duration-150 ease-out active:scale-95">
          <Lucide.X \"aria-hidden"="true" size=24 />
        </button>
        <div className="min-w-0 rounded-full bg-black/55 px-5 py-2.5 text-center backdrop-blur-md">
          <p className="font-mono text-[10px] font-semibold tracking-[0.18em] text-kiosk-accent"> sourceLabel </p>
          <h1 className="truncate text-base font-bold text-white sm:text-lg">
            {t`${clip.durationSeconds->Float.toFixed(~digits=1)} seconds`}
          </h1>
        </div>
        <span
          className="shrink-0 rounded-full bg-black/55 px-4 py-3 font-mono text-xs font-semibold text-white backdrop-blur-md">
          {React.string(
            "FRAME " ++
            timeline->FrameTimeline.frameIndexAt(now)->Int.toString ++
            " · " ++
            now->Float.toFixed(~digits=2) ++ "s",
          )}
        </span>
      </div>
      {switch status {
      | Some((done, message)) =>
        <div
          role={done ? "status" : "alert"}
          className={cx([
            "absolute left-1/2 top-24 z-30 flex max-w-[calc(100%-2rem)] -translate-x-1/2 items-center gap-2 rounded-full bg-black/85 px-5 py-3 font-semibold sm:top-28",
            done ? "text-white" : "text-red-300",
          ])}>
          {done
            ? <Lucide.Check \"aria-hidden"="true" className="shrink-0 text-kiosk-accent" size=18 />
            : <Lucide.X \"aria-hidden"="true" className="shrink-0 text-red-400" size=18 />}
          {React.string(message)}
        </div>
      | None => React.null
      }}
      {switch (kioskOn, host.kiosk) {
      | (true, Some(kiosk)) =>
        <div className="absolute right-4 top-24 z-30 sm:right-8 sm:top-28"> <ClipQr kiosk clip /> </div>
      | _ => React.null
      }}
      {offerDelete
        ? <div className="absolute left-1/2 top-40 z-30 w-max max-w-[calc(100%-2rem)] -translate-x-1/2 sm:top-44">
            <DeleteExportedOffer count=1 onDelete={() => onDelete()} onKeep={() => setOfferDelete(_ => false)} />
          </div>
        : React.null}
      <div
        className={cx([
          "absolute bottom-5 left-1/2 z-20 flex w-[calc(100%-1.5rem)] max-w-5xl -translate-x-1/2 flex-col gap-3 sm:bottom-7",
          fade,
        ])}>
        {switch (choice, host.deviceExport) {
        | (Some(kind), Some(deviceExport)) =>
          <div className="self-end w-full max-w-md">
            <ExportChoice
              title={kind == #save ? Lingui.UtilString.t`Save` : Lingui.UtilString.t`Share`}
              onExport={(~trails, onProgress) => exportClip(deviceExport, kind, ~trails, ~onProgress)}
              onClose={() => setChoice(_ => None)}
            />
          </div>
        | _ => React.null
        }}
        {switch rendering {
        | Some(fraction) =>
          <div ariaLive=#polite className="self-end w-full max-w-md rounded-[28px] bg-black/85 p-4 text-white backdrop-blur-xl">
            <ExportProgress label={Lingui.UtilString.t`Preparing video…`} fraction />
          </div>
        | None => React.null
        }}
        {switch (heatOpen, clip.debug) {
        | (true, Some(debug)) =>
          <div className="max-h-[40vh] overflow-y-auto rounded-[28px] bg-black/75 px-4 pt-4 backdrop-blur-xl">
            <AutoClipReplay clip debug videoRef />
          </div>
        | _ => React.null
        }}
        <div className="flex flex-col gap-2 rounded-[32px] bg-black/60 p-2 backdrop-blur-xl sm:p-3">
          <ScrubBar
            label={Lingui.UtilString.t`Clip position`}
            position=now
            duration
            onScrub=scrub
            onRelease=release
          />
          <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex flex-wrap items-center gap-1.5 sm:gap-2">
            <ControlButton
              label={playing ? Lingui.UtilString.t`Pause` : Lingui.UtilString.t`Play`}
              active=playing
              compact=true
              onClick=togglePlay
              icon={playing
                ? <Lucide.Pause \"aria-hidden"="true" className="fill-current" size=21 />
                : <Lucide.Play \"aria-hidden"="true" className="fill-current" size=21 />}
            />
            <ControlButton
              label={Lingui.UtilString.t`Previous frame`}
              compact=true
              disabled={timeline.fps <= 0.}
              onClick={() => stepBy(-1)}
              icon={<Lucide.ChevronLeft \"aria-hidden"="true" size=24 />}
            />
            <ControlButton
              label={Lingui.UtilString.t`Next frame`}
              compact=true
              disabled={timeline.fps <= 0.}
              onClick={() => stepBy(1)}
              icon={<Lucide.ChevronRight \"aria-hidden"="true" size=24 />}
            />
            <ControlButton label=rateLabel onClick=cycleRate icon={<Lucide.Gauge \"aria-hidden"="true" size=19 />} />
            {clip.hasAudio
              ? <ControlButton
                  label={muted ? Lingui.UtilString.t`Sound off` : Lingui.UtilString.t`Sound on`}
                  active={!muted}
                  compact=true
                  onClick=toggleSound
                  icon={muted
                    ? <Lucide.VolumeX \"aria-hidden"="true" size=21 />
                    : <Lucide.Volume2 \"aria-hidden"="true" size=21 />}
                />
              : React.null}
            {clip.debug->Option.isSome
              ? <ControlButton
                  label={Lingui.UtilString.t`Heat`}
                  active=heatOpen
                  onClick={() => setHeatOpen(value => !value)}
                  icon={<Lucide.Flame \"aria-hidden"="true" size=19 />}
                />
              : React.null}
          </div>
          <div className="flex flex-wrap items-center gap-2">
            {switch (host.deviceExport, share) {
            | _ if kioskOn => React.null
            | (Some(_), _) | (None, Some(_)) =>
              <button
                type_="button"
                disabled={exporting}
                onClick={_ =>
                  switch (host.deviceExport, share) {
                  | (Some(deviceExport), _) => exportTapped(deviceExport, #share)
                  | (None, Some(action)) => shareClip(action)
                  | (None, None) => ()
                  }}
                className={cx([pill, "bg-white/15 text-white disabled:opacity-40"])}>
                <Lucide.Share2 \"aria-hidden"="true" size=19 />
                {t`Share`}
              </button>
            | (None, None) => React.null
            }}
            {switch host.deviceExport {
            | _ if kioskOn => React.null
            | Some(deviceExport) =>
              <button
                type_="button"
                disabled={exporting}
                onClick={_ => exportTapped(deviceExport, #save)}
                className={cx([pill, "bg-white/15 text-white disabled:opacity-40"])}>
                <Lucide.Save \"aria-hidden"="true" size=19 />
                {t`Save`}
              </button>
            | None if host.capabilities.downloads =>
              <button type_="button" onClick={_ => download()} className={cx([pill, "bg-white/15 text-white"])}>
                <Lucide.Save \"aria-hidden"="true" size=19 />
                {t`Save`}
              </button>
            | None => React.null
            }}
            <button
              type_="button"
              onClick={_ => lock.guard(onDelete)}
              className={cx([pill, "bg-red-500/25 text-red-300"])}>
              <Lucide.Trash2 \"aria-hidden"="true" size=19 />
              {t`Delete`}
            </button>
          </div>
          </div>
        </div>
      </div>
    </div>
  }
}

module ResultPanel = {
  // TODO(kiosk): the analysis results are mock data awaiting their pipelines.
  @react.component
  let make = (~mode: analysisMode, ~onDone: unit => unit) =>
    switch mode {
    | DropShot =>
      <ResultShell title={t`Drop shot placement`} subtitle={t`24 shots analyzed · Game session`}>
        <div className="relative aspect-[1.45] overflow-hidden border-2 border-white/60 bg-kiosk-court">
          <span className="absolute inset-y-0 left-1/2 w-0.5 bg-white/60" />
          <span className="absolute inset-x-0 top-1/2 h-0.5 bg-white/60" />
          <span
            className="absolute left-[18%] top-[62%] h-20 w-20 rounded-full border-[12px] border-red-400/35 bg-red-400/30"
          />
          <span className="absolute left-[26%] top-[68%] h-11 w-11 rounded-full bg-red-400/75" />
          <span
            className="absolute right-[20%] top-[56%] h-24 w-24 rounded-full border-[14px] border-amber-300/30 bg-amber-300/25"
          />
          <span className="absolute right-[28%] top-[65%] h-12 w-12 rounded-full bg-amber-300/70" />
          <span className="absolute left-[45%] top-[71%] h-7 w-7 rounded-full bg-kiosk-accent/70" />
          <div className="absolute left-3 top-3 bg-kiosk-bg/85 px-3 py-2 text-xs font-semibold text-white">
            {t`LANDING HEATMAP`}
          </div>
        </div>
        <div
          className="mt-4 grid grid-cols-2 divide-x-2 divide-kiosk-border border-2 border-kiosk-border bg-kiosk-raised">
          <div className="p-5">
            <p className="text-sm text-kiosk-muted"> {t`Kitchen accuracy`} </p>
            <p className="mt-1 text-3xl font-extrabold text-white"> {React.string("79%")} </p>
          </div>
          <div className="p-5">
            <p className="text-sm text-kiosk-muted"> {t`Best target`} </p>
            <p className="mt-1 text-3xl font-extrabold text-white"> {t`Backhand`} </p>
          </div>
        </div>
        <DoneButton onClick=onDone />
      </ResultShell>
    | ServeSpeed =>
      <ResultShell title={t`Serve detected`} subtitle={t`Serve 04 · Clean read`}>
        <VideoMock label={t`Serve replay`} playLabel={Lingui.UtilString.t`Play serve replay`} />
        <div
          className="mt-4 flex items-end justify-between border-2 border-kiosk-accent/40 bg-kiosk-accent/10 p-6">
          <div>
            <p className="text-sm font-medium text-kiosk-muted"> {t`Peak ball speed`} </p>
            <p className="mt-1 font-mono text-6xl font-semibold text-white"> {React.string("42.8")} </p>
          </div>
          <p className="pb-1 font-mono text-xl font-semibold text-kiosk-accent"> {React.string("MPH")} </p>
        </div>
        <DoneButton onClick=onDone />
      </ResultShell>
    }
}

module AnalyzingPanel = {
  @react.component
  let make = () =>
    <>
      <Lucide.Loader2 \"aria-hidden"="true" className="animate-spin text-kiosk-accent" size=52 />
      <h2 className="mt-6 text-3xl font-bold text-white"> {t`Analyzing the play`} </h2>
      <p className="mt-2 max-w-md text-kiosk-muted">
        {t`Finding the clearest camera moments and preparing your result.`}
      </p>
      <div className="mt-7 h-1.5 w-full max-w-xs overflow-hidden bg-kiosk-border">
        <div className="h-full w-3/4 bg-kiosk-accent" />
      </div>
    </>
}

module SessionWorkspace = {
  // An analysis session: capture, then the result.
  @react.component
  let make = (
    ~analysisMode: analysisMode,
    ~stage: stage,
    ~elapsed: int,
    ~stream: option<UserMedia.t>,
    ~onFinishAnalysis: unit => unit,
    ~onResultDone: unit => unit,
  ) =>
    switch stage {
    | Ready => React.null
    | Processing =>
      <section
        ariaLive=#polite
        className="flex min-h-[560px] flex-col items-center justify-center border-2 border-kiosk-border bg-kiosk-surface px-6 text-center">
        <AnalyzingPanel />
      </section>
    | Result => <ResultPanel mode=analysisMode onDone=onResultDone />
    | Active =>
      <section className="flex min-h-0 flex-1 flex-col">
        <div className="relative min-h-0 flex-1">
          <CameraView sessionLabel={analysisModeName(analysisMode)} elapsed stream />
        </div>
        <div
          className="mt-4 flex shrink-0 flex-col gap-4 border-2 border-kiosk-border bg-kiosk-surface p-4 sm:flex-row sm:items-stretch sm:justify-between sm:p-5">
          <div className="flex min-h-20 items-center gap-4">
            <span
              className="flex h-14 w-14 items-center justify-center border-2 border-red-400/40 bg-red-500/15">
              <span className="h-3 w-3 bg-red-500" />
            </span>
            <div>
              <p className="text-lg font-extrabold text-white"> {t`Analysis capture active`} </p>
              <p className="text-sm text-kiosk-muted"> {analysisModeHelper(analysisMode)} </p>
            </div>
          </div>
          <button
            type_="button"
            onClick={_ => onFinishAnalysis()}
            className="flex min-h-20 shrink-0 items-center justify-center gap-3 rounded-2xl border-2 border-kiosk-accent bg-kiosk-accent px-7 text-lg font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-accentDark">
            <Lucide.CheckCircle2 \"aria-hidden"="true" size=23 />
            {t`End & analyze`}
          </button>
        </div>
      </section>
    }
}

// Court setup on a still the host captures (its preview is native: the page
// cannot read it), shown where the feed is.
module StillCourtSetup = {
  // The host's frame, taken again about this often while court setup is open,
  // so aiming the camera shows (the page cannot read a native preview).
  let refreshMs = 1000

  // Loads an image, then `done` — a refreshed still replaces the shown one only
  // once it can be drawn (no blank frame between).
  let preload: (string, unit => unit) => unit = %raw(`(url, done) => {
    const image = new Image();
    image.onload = () => done();
    image.onerror = () => {};
    image.src = url;
  }`)

  @react.component
  let make = (
    ~getStill: unit => promise<result<KioskHost.courtStill, string>>,
    ~view: KioskCourt.view,
    ~toolbarHost: option<Dom.element>,
    ~onDone: unit => unit,
  ) => {
    let (still, setStill) = React.useState(() => (None: option<result<KioskHost.courtStill, string>>))
    // The host follows the points placed as the camera moves; it stops when setup closes.
    let track = KioskHostContext.use().court.track
    React.useEffect0(() => Some(() => track->Option.forEach(follow => follow([]))))
    // While a point is in hand or the detector runs, the picture holds still:
    // no frame is taken, and one already on its way is dropped.
    let holding = React.useRef(false)
    React.useEffect0(() => {
      let alive = ref(true)
      let rec take = () =>
        getStill()
        ->Promise.thenResolve(r => {
          if alive.contents {
            switch r {
            | Ok(st) =>
              preload(st.url, () =>
                if alive.contents && !holding.current {
                  setStill(_ => Some(Ok(st)))
                }
              )
            // A refresh that fails keeps the frame shown; only the first one reports.
            | Error(_) => setStill(shown => shown->Option.isSome ? shown : Some(r))
            }
            setTimeout(() => alive.contents ? next() : (), refreshMs)->ignore
          }
        })
        ->ignore
      and next = () =>
        holding.current ? setTimeout(() => alive.contents ? next() : (), refreshMs)->ignore : take()
      take()
      Some(() => alive := false)
    })
    switch still {
    | None =>
      <div className="flex h-full items-center justify-center font-mono text-sm text-kiosk-muted">
        {t`Capturing the frame…`}
      </div>
    | Some(Error(message)) =>
      <div className="flex h-full flex-col items-center justify-center gap-4 px-6 text-center">
        <p className="text-sm text-white"> {t`The camera frame could not be captured: ${message}`} </p>
        <button
          type_="button"
          onClick={_ => onDone()}
          className="min-h-12 border border-white/30 px-5 font-mono text-sm font-semibold text-white active:bg-white/10">
          {t`Close`}
        </button>
      </div>
    | Some(Ok(st)) =>
      <>
        <img
          src=st.url
          alt=""
          className="pointer-events-none absolute inset-0 h-full w-full select-none object-contain"
        />
        <KioskCourtCalib
          feed=Some(KioskCourtCalib.Still(st))
          view
          toolbarHost
          onDone
          onHold={on => holding.current = on}
          tracked=st.tracked
          // Only marks the user has checked are followed: a suggested point
          // not yet kept may sit on a player or bare floor (measured: a
          // misdetected court's points rode the players, 68 px jumps), and a
          // hidden mark's look is whatever hides it. The rest stay put until
          // they are kept or dragged.
          onPlaced={placed =>
            track->Option.forEach(follow =>
              follow(
                placed
                ->Array.filter(a => {
                  let state = KioskCourt.stateOf(a)
                  state == KioskCourt.anchoredState || state == KioskCourt.restoredState
                })
                ->Array.map(a => {KioskHost.name: a.name, x: a.x, y: a.y}),
              )
            )}
        />
      </>
    }
  }
}

module SaveRalliesSheet = {
  // Clips — all of them, or only the hot ones — joined into one video in the
  // order they happened (footage two share appears once) and saved: in the
  // apps rendered with the pkuru.com mark (and the ball's trail, if asked) to
  // the photo library; as a download in a browser.
  type scope = All | HotOnly
  type phase = Choose | Joining | Rendering(float) | Saved | Failed(string)

  @react.component
  let make = (
    ~clips: array<clipState>,
    ~rules: KioskHost.autoRallies,
    ~allLabel: string,
    // The clips a save took in, once saved (the review screen marks them exported).
    ~onExported: array<clipState> => unit=_ => (),
    // On a host that keeps clips: the saved clips deleted from the device, if asked.
    ~onDeleteExported: option<array<clipState> => unit>=?,
    ~onClose: unit => unit,
  ) => {
    let host = KioskHostContext.use()
    let hot = clips->Array.filter(isHotClip(rules, _))
    let deleteExported = host.library->Option.flatMap(_ => onDeleteExported)
    let (scope, setScope) = React.useState(() => All)
    let (phase, setPhase) = React.useState(() => Choose)
    let (withTrails, setWithTrails) = React.useState(() => false)
    let chosen = scope == HotOnly ? hot : clips
    let seconds = (list: array<clipState>) => list->Array.reduce(0., (sum, clip) => sum +. clip.durationSeconds)
    // The ball's trail, where the host can draw it over what the tracker saw.
    let canTrail = host.deviceExport->Option.isSome && chosen->Array.some(clip => clip.trails == Some(true))
    let trailing = withTrails && canTrail
    let busy = switch phase {
    | Joining | Rendering(_) => true
    | _ => false
    }
    let save = () => {
      setPhase(_ => Joining)
      let run = async () =>
        switch await host.joinClips(chosen) {
        | Ok(joined) => {
            let saved = switch host.deviceExport {
            | Some(deviceExport) =>
              await deviceExport.save(joined, ~trails=trailing && joined.trails == Some(true), ~onProgress=fraction =>
                setPhase(_ => Rendering(fraction))
              )
            | None => {
                ClipSave.downloadUrl(joined.url, "courtside-rallies-" ++ Date.now()->Float.toString ++ ".mp4")
                Ok()
              }
            }
            host.release(joined)
            if saved->Result.isOk {
              onExported(chosen)
            }
            setPhase(_ =>
              switch saved {
              | Ok() => Saved
              | Error(message) => Failed(message)
              }
            )
          }
        | Error(message) => setPhase(_ => Failed(message))
        }
      run()->ignore
    }
    let options = [
      (All, allLabel, clips, <Lucide.Film \"aria-hidden"="true" size=22 />),
      (
        HotOnly,
        Lingui.UtilString.t`Hot clips only`,
        hot,
        <Lucide.Flame \"aria-hidden"="true" className="fill-current text-red-500" size=22 />,
      ),
    ]
    <div className="absolute inset-0 z-40">
      <button
        type_="button"
        ariaLabel={Lingui.UtilString.t`Close`}
        onClick={_ => busy ? () : onClose()}
        className="absolute inset-0 bg-black/60"
      />
      <section
        role="dialog"
        ariaModal=true
        ariaLabelledby="save-rallies-heading"
        className="absolute bottom-0 left-1/2 w-full max-w-xl -translate-x-1/2 rounded-t-[28px] bg-kiosk-surface px-6 pb-8 pt-3">
        <span ariaHidden=true className="mx-auto block h-1.5 w-12 rounded-full bg-white/30" />
        {switch phase {
        | Saved =>
          <div className="flex flex-col items-center py-6 text-center">
            <Lucide.CheckCircle2 \"aria-hidden"="true" className="text-kiosk-accent" size=56 />
            <h2 id="save-rallies-heading" className="mt-4 text-2xl font-extrabold text-white">
              {host.deviceExport->Option.isSome ? t`Saved to Photos` : t`Downloaded`}
            </h2>
            <p className="mt-1 text-kiosk-muted">
              {t`${clipsCount(chosen->Array.length)} · ${formatClock(seconds(chosen))} as one video`}
              {trailing ? t` · with ball trails` : React.null}
            </p>
            {switch deleteExported {
            | Some(delete) =>
              <>
                <p className="mt-8 text-lg font-bold text-white">
                  {chosen->Array.length == 1
                    ? t`Delete it from this device?`
                    : t`Delete the ${clipsCount(chosen->Array.length)} from this device?`}
                </p>
                <div className="mt-4 grid w-full grid-cols-2 gap-3">
                  <button
                    type_="button"
                    onClick={_ => {
                      delete(chosen)
                      onClose()
                    }}
                    className="flex min-h-16 items-center justify-center gap-2 rounded-2xl bg-red-500 text-lg font-extrabold text-white transition-transform duration-150 ease-out active:translate-y-0.5">
                    <Lucide.Trash2 \"aria-hidden"="true" size=20 />
                    {t`Delete`}
                  </button>
                  <button
                    type_="button"
                    onClick={_ => onClose()}
                    className="flex min-h-16 items-center justify-center rounded-2xl bg-kiosk-raised text-lg font-extrabold text-white transition-transform duration-150 ease-out active:translate-y-0.5">
                    {t`Keep`}
                  </button>
                </div>
              </>
            | None =>
              <button
                type_="button"
                onClick={_ => onClose()}
                className="mt-8 flex min-h-16 w-full items-center justify-center rounded-2xl bg-kiosk-accent text-lg font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-0.5 active:bg-kiosk-accentDark">
                {t`Done`}
              </button>
            }}
          </div>
        | _ =>
          <>
            <div className="mt-4 flex items-start justify-between gap-4">
              <div>
                <h2 id="save-rallies-heading" className="text-2xl font-extrabold text-white"> {t`Save as one video`} </h2>
                <p className="mt-1 text-sm text-kiosk-muted"> {t`Clips are joined in the order they happened.`} </p>
              </div>
              {busy
                ? React.null
                : <button
                    type_="button"
                    onClick={_ => onClose()}
                    ariaLabel={Lingui.UtilString.t`Close`}
                    className="flex h-12 w-12 shrink-0 items-center justify-center rounded-full bg-white/10 text-white transition-transform duration-150 ease-out active:scale-95">
                    <Lucide.X \"aria-hidden"="true" size=20 />
                  </button>}
            </div>
            <div role="radiogroup" ariaLabel={Lingui.UtilString.t`Clips to include`} className="mt-6 grid gap-2">
              {options
              ->Array.map(((id, title, list, icon)) => {
                let selected = scope == id
                let empty = list->Array.length == 0
                <button
                  key={id == All ? "all" : "hot"}
                  type_="button"
                  role="radio"
                  ariaChecked={selected ? #"true" : #"false"}
                  disabled={empty || busy}
                  onClick={_ => setScope(_ => id)}
                  className={cx([
                    "flex min-h-20 items-center gap-4 rounded-2xl border-2 px-4 text-left transition-[background-color,border-color] duration-150 ease-out disabled:opacity-40",
                    selected ? "border-kiosk-accent bg-kiosk-accent/10" : "border-kiosk-border bg-kiosk-raised",
                  ])}>
                  <span className={selected ? "text-kiosk-accent" : "text-kiosk-muted"}> icon </span>
                  <span className="flex-1">
                    <span className="block text-lg font-extrabold text-white"> {React.string(title)} </span>
                    <span className="block text-sm text-kiosk-muted">
                      {empty
                        ? t`None yet`
                        : t`${clipsCount(list->Array.length)} · ${formatClock(seconds(list))}`}
                    </span>
                  </span>
                  <span
                    ariaHidden=true
                    className={cx([
                      "flex h-7 w-7 items-center justify-center rounded-full border-2",
                      selected ? "border-kiosk-accent bg-kiosk-accent" : "border-kiosk-muted",
                    ])}>
                    {selected ? <span className="h-2.5 w-2.5 rounded-full bg-kiosk-bg" /> : React.null}
                  </span>
                </button>
              })
              ->React.array}
            </div>
            {host.deviceExport->Option.isSome
              ? <button
                  type_="button"
                  role="switch"
                  ariaChecked={withTrails ? #"true" : #"false"}
                  disabled={busy || !canTrail}
                  onClick={_ => setWithTrails(on => !on)}
                  className="mt-4 flex min-h-16 w-full items-center gap-4 rounded-2xl bg-kiosk-raised px-4 text-left disabled:opacity-60">
                  <Lucide.Sparkles
                    \"aria-hidden"="true" className={withTrails ? "text-kiosk-accent" : "text-kiosk-muted"} size=22
                  />
                  <span className="flex-1">
                    <span className="block font-extrabold text-white"> {t`Ball trails`} </span>
                    <span className="block text-sm text-kiosk-muted"> {t`Draw the ball's path behind it`} </span>
                  </span>
                  <span
                    ariaHidden=true
                    className={cx([
                      "relative h-8 w-[52px] shrink-0 rounded-full transition-[background-color] duration-200 ease-out",
                      withTrails ? "bg-kiosk-accent" : "bg-white/20",
                    ])}>
                    <span
                      className={cx([
                        "absolute left-0.5 top-0.5 h-7 w-7 rounded-full bg-white shadow transition-transform duration-200 ease-[cubic-bezier(0.23,1,0.32,1)]",
                        withTrails ? "translate-x-5" : "translate-x-0",
                      ])}
                    />
                  </span>
                </button>
              : React.null}
            {switch phase {
            | Failed(message) =>
              <p role="alert" className="mt-4 text-sm font-semibold text-red-300"> {React.string(message)} </p>
            | _ => React.null
            }}
            {switch phase {
            | Joining | Rendering(_) =>
              <div className="mt-6" ariaLive=#polite>
                <div className="flex justify-between text-sm font-semibold text-white">
                  {switch phase {
                  | Rendering(fraction) =>
                    <>
                      <span> {trailing ? t`Adding ball trails…` : t`Preparing video…`} </span>
                      <span className="font-mono">
                        {React.string((fraction *. 100.)->Float.toFixed(~digits=0) ++ "%")}
                      </span>
                    </>
                  | _ => <span> {t`Joining ${clipsCount(chosen->Array.length)}…`} </span>
                  }}
                </div>
                <div className="mt-2 h-3 overflow-hidden rounded-full bg-kiosk-raised">
                  {switch phase {
                  | Rendering(fraction) =>
                    <div
                      className="h-full rounded-full bg-kiosk-accent transition-[width] duration-100 ease-linear"
                      style={ReactDOM.Style.make(~width=(fraction *. 100.)->Float.toFixed(~digits=1) ++ "%", ())}
                    />
                  | _ => <div className="h-full w-1/3 animate-pulse rounded-full bg-kiosk-accent" />
                  }}
                </div>
              </div>
            | _ =>
              <button
                type_="button"
                disabled={chosen->Array.length == 0}
                onClick={_ => save()}
                className="mt-6 flex min-h-16 w-full items-center justify-center gap-3 rounded-2xl bg-kiosk-accent text-lg font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-0.5 active:bg-kiosk-accentDark disabled:opacity-40">
                <Lucide.Download \"aria-hidden"="true" size=22 />
                {host.deviceExport->Option.isSome
                  ? t`Save to Photos · ${formatClock(seconds(chosen))}`
                  : t`Download · ${formatClock(seconds(chosen))}`}
              </button>
            }}
          </>
        }}
      </section>
    </div>
  }
}

module ClipStill = {
  // A clip's card image: the host's poster where it makes one (the apps), else
  // the clip's first frame from a video element (Safari paints a frame only at
  // a time > 0). Each video element holds a media player, and the apps' web
  // view runs out of them with a library of clips: the cards, then the opened
  // clip, played black.
  @react.component
  let make = (~clip: clipState) =>
    switch clip.poster {
    | Some(poster) =>
      <img
        src=poster
        alt=""
        loading=#\"lazy"
        className="pointer-events-none h-full w-full object-cover opacity-85"
      />
    | None =>
      <video
        src={clip.url ++ "#t=0.1"}
        muted=true
        playsInline=true
        preload="metadata"
        className="pointer-events-none h-full w-full object-cover opacity-85"
      />
    }
}

module ReviewClips = {
  // Every clip of the session so far (oldest first), over the live view —
  // which records on underneath: play one, delete the ones you don't want
  // (undo for a moment), and export the rest — joined into one video only
  // then. Exported clips are marked; the others go when the session ends —
  // or, on a host that keeps clips, stay until deleted.
  @react.component
  let make = (
    ~clips: array<clipState>,
    ~rules: KioskHost.autoRallies,
    ~exported: array<string>, // the exported clips' URLs
    ~onExported: array<clipState> => unit,
    ~onDelete: array<clipState> => unit, // gone for good (one, once its undo has passed)
    ~onBack: unit => unit,
  ) => {
    let host = KioskHostContext.use()
    let lock = KioskLock.use()
    let (exportOpen, setExportOpen) = React.useState(() => false)
    let (playing, setPlaying) = React.useState(() => (None: option<clipState>))
    // The clip just deleted: hidden at once, deleted when its undo passes (or
    // this screen closes). A ref too, for the close.
    let (pending, setPending) = React.useState(() => (None: option<clipState>))
    let pendingRef = React.useRef(None)
    let settle = () => {
      pendingRef.current->Option.forEach(clip => onDelete([clip]))
      pendingRef.current = None
      setPending(_ => None)
    }
    React.useEffect1(() =>
      pending->Option.map(_ => {
        let timer = setTimeout(settle, 4000)
        () => clearTimeout(timer)
      })
    , [pending])
    React.useEffect0(() => Some(() => pendingRef.current->Option.forEach(clip => onDelete([clip]))))
    let delete = (clip: clipState) => {
      settle()
      pendingRef.current = Some(clip)
      setPending(_ => Some(clip))
      setPlaying(_ => None)
    }
    let undo = () => {
      pendingRef.current = None
      setPending(_ => None)
    }
    let shown = clips->Array.filter(c => pending->Option.mapOr(true, p => p.url != c.url))
    let seconds = shown->Array.reduce(0., (sum, clip) => sum +. clip.durationSeconds)
    let isRally = (clip: clipState) => clip.heat->Option.isSome
    let isExported = (clip: clipState) => exported->Array.includes(clip.url)
    let hotCount = shown->Array.filter(isHotClip(rules, _))->Array.length
    let unexported = shown->Array.filter(clip => !isExported(clip))->Array.length
    let still = (clip: clipState) => <ClipStill clip />
    <div className="relative flex h-full flex-col overflow-hidden bg-kiosk-bg text-white">
      <header
        className="flex flex-wrap items-center justify-between gap-4 border-b border-kiosk-border px-4 py-4 sm:px-8">
        <div className="flex min-w-0 items-center gap-4">
          <button
            type_="button"
            onClick={_ => onBack()}
            ariaLabel={Lingui.UtilString.t`Back to live`}
            className="flex size-14 shrink-0 items-center justify-center rounded-full bg-kiosk-raised text-white transition-transform duration-150 ease-out active:scale-95">
            <Lucide.ArrowLeft \"aria-hidden"="true" size=24 />
          </button>
          <div className="min-w-0">
            <h1 className="text-2xl font-extrabold tracking-tight sm:text-3xl"> {t`Review clips`} </h1>
            <p className="mt-0.5 truncate text-sm text-kiosk-muted">
              {React.string(clipsCount(shown->Array.length) ++ " · " ++ formatClock(seconds))}
              {hotCount > 0
                ? <>
                    {React.string(" · ")}
                    <span className="font-semibold text-red-400"> {t`${hotCount->Int.toString} hot`} </span>
                  </>
                : React.null}
              {shown->Array.length > 0
                ? React.string(
                    " · " ++ (
                      unexported == 0
                        ? Lingui.UtilString.t`all exported`
                        : Lingui.UtilString.t`${unexported->Int.toString} not exported`
                    ),
                  )
                : React.null}
            </p>
          </div>
        </div>
        <button
          type_="button"
          disabled={shown->Array.length == 0}
          onClick={_ => lock.guard(() => setExportOpen(_ => true))}
          className="flex min-h-14 items-center gap-2 whitespace-nowrap rounded-2xl bg-kiosk-accent px-6 font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-0.5 active:bg-kiosk-accentDark disabled:opacity-40">
          <Lucide.Download \"aria-hidden"="true" size=20 />
          {t`Export clips`}
        </button>
      </header>
      <div className="min-h-0 flex-1 overflow-y-auto px-4 pb-28 pt-6 sm:px-8">
        <p className="text-sm text-kiosk-muted">
          {host.library->Option.isSome
            ? t`Delete any you don't want, then export the rest. Clips stay on this device until you delete them.`
            : t`Delete any you don't want, then export the rest. Clips that aren't exported are deleted when the session ends.`}
        </p>
        {shown->Array.length == 0
          ? <p className="mt-6 border-2 border-dashed border-kiosk-border px-6 py-12 text-center text-kiosk-muted">
              {t`No clips in this session yet.`}
            </p>
          : <ul className="mt-5 grid grid-cols-2 gap-4 md:grid-cols-3 xl:grid-cols-4">
              {shown
              ->Array.mapWithIndex((clip, index) => {
                let hot = isHotClip(rules, clip)
                let number = (index + 1)->Int.toString
                <li key=clip.url className="flex flex-col overflow-hidden border-2 border-kiosk-border bg-kiosk-surface">
                  <button
                    type_="button"
                    onClick={_ => setPlaying(_ => Some(clip))}
                    ariaLabel={"Play clip " ++ number}
                    className="relative block aspect-video w-full overflow-hidden bg-black">
                    {still(clip)}
                    <span
                      className="absolute bottom-2 right-2 rounded bg-black/75 px-2 py-0.5 font-mono text-xs font-semibold text-white">
                      {React.string(clip.durationSeconds->Float.toFixed(~digits=0) ++ "s")}
                    </span>
                    {hot
                      ? <span
                          className="absolute left-2 top-2 flex items-center gap-1 rounded-full bg-red-500 px-2.5 py-1 text-xs font-bold text-white">
                          <Lucide.Flame \"aria-hidden"="true" className="fill-current" size=13 />
                          {t`Hot`}
                        </span>
                      : React.null}
                    {isExported(clip)
                      ? <span
                          className="absolute right-2 top-2 flex items-center gap-1 rounded-full bg-black/75 px-2.5 py-1 text-xs font-bold text-kiosk-accent">
                          <Lucide.Check \"aria-hidden"="true" size=13 />
                          {t`Exported`}
                        </span>
                      : React.null}
                  </button>
                  <div className="flex items-center justify-between gap-2 p-2 pl-3">
                    <span className="flex min-w-0 items-center gap-2 text-sm font-semibold text-white">
                      <Lucide.Film \"aria-hidden"="true" className="shrink-0 text-kiosk-muted" size=16 />
                      <span className="truncate">
                        {isRally(clip) ? t`Auto clip ${number}` : t`Manual clip ${number}`}
                      </span>
                    </span>
                    <button
                      type_="button"
                      onClick={_ => lock.guard(() => delete(clip))}
                      ariaLabel={"Delete clip " ++ number}
                      className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full text-red-300 transition-[background-color,transform] duration-150 ease-out active:scale-95 active:bg-red-500/15">
                      <Lucide.Trash2 \"aria-hidden"="true" size=19 />
                    </button>
                  </div>
                </li>
              })
              ->React.array}
            </ul>}
      </div>
      {switch pending {
      | Some(_) =>
        <div
          role="status"
          className="absolute bottom-6 left-1/2 z-40 flex -translate-x-1/2 items-center gap-4 whitespace-nowrap rounded-full bg-kiosk-raised py-2 pl-5 pr-2 font-semibold text-white">
          {t`Clip deleted`}
          <button
            type_="button"
            onClick={_ => undo()}
            className="flex min-h-11 items-center gap-2 rounded-full bg-white px-4 font-bold text-kiosk-bg transition-transform duration-150 ease-out active:scale-95">
            <Icons.Undo2 \"aria-hidden"="true" size=17 />
            {t`Undo`}
          </button>
        </div>
      | None => React.null
      }}
      {exportOpen
        ? <div className="absolute inset-0 z-40">
            <SaveRalliesSheet
              clips=shown
              rules
              allLabel={Lingui.UtilString.t`All clips`}
              onExported
              onDeleteExported=onDelete
              onClose={() => setExportOpen(_ => false)}
            />
          </div>
        : React.null}
      {switch playing {
      | Some(clip) =>
        <Cover key={"review:" ++ clip.url} label={Lingui.UtilString.t`Clip playback`}>
          {close =>
            <ClipPlaybackScreen
              clip
              auto={isRally(clip)}
              onSaved={() => onExported([clip])}
              onDelete={() => close(() => delete(clip))}
              onDone={() => close(() => setPlaying(_ => None))}
            />}
        </Cover>
      | None => React.null
      }}
    </div>
  }
}

module ClipLibraryScreen = {
  // The clips the device keeps across sessions (the apps' library), by the day
  // they were made, with what they take on the device: play one, or select
  // some to export (joined into one video) or delete. A deletion waits out
  // its undo before the files go.
  @react.component
  let make = (~library: KioskHost.library, ~rules: KioskHost.autoRallies, ~onBack: unit => unit) => {
    let lock = KioskLock.use()
    let (kept, setKept) = React.useState(() => (None: option<array<KioskHost.keptClip>>))
    let (selecting, setSelecting) = React.useState(() => false)
    let (selected, setSelected) = React.useState(() => ([]: array<string>))
    let (exportOpen, setExportOpen) = React.useState(() => false)
    let (playing, setPlaying) = React.useState(() => (None: option<clipState>))
    let (pending, setPending) = React.useState(() => ([]: array<clipState>))
    let pendingRef = React.useRef([])
    let refresh = () => {
      let run = async () => {
        let (clips, _) = await library.list()
        setKept(_ => Some(clips))
      }
      run()->ignore
    }
    React.useEffect0(() => {
      refresh()
      None
    })
    let settle = () => {
      let gone = pendingRef.current
      pendingRef.current = []
      setPending(_ => [])
      if gone->Array.length > 0 {
        let run = async () => {
          await library.delete(gone)
          refresh()
        }
        run()->ignore
      }
    }
    React.useEffect1(() =>
      pending->Array.length > 0
        ? {
            let timer = setTimeout(settle, 4000)
            Some(() => clearTimeout(timer))
          }
        : None
    , [pending])
    React.useEffect0(() =>
      Some(
        () =>
          if pendingRef.current->Array.length > 0 {
            library.delete(pendingRef.current)->ignore
          },
      )
    )
    let remove = (gone: array<clipState>) => {
      settle()
      pendingRef.current = gone
      setPending(_ => gone)
      setSelecting(_ => false)
      setSelected(_ => [])
    }
    let undo = () => {
      pendingRef.current = []
      setPending(_ => [])
    }
    let isPending = (clip: clipState) => pending->Array.some(gone => gone.url == clip.url)
    let shown = kept->Option.getOr([])->Array.filter(k => !isPending(k.clip))
    let bytes = shown->Array.reduce(0., (sum, k) => sum +. k.bytes)
    let chosen = shown->Array.filter(k => selected->Array.includes(k.clip.url))->Array.map(k => k.clip)
    let toggle = (clip: clipState) =>
      setSelected(previous =>
        previous->Array.includes(clip.url)
          ? previous->Array.filter(url => url != clip.url)
          : previous->Array.concat([clip.url])
      )
    let allSelected = shown->Array.length > 0 && chosen->Array.length == shown->Array.length
    let still = (clip: clipState) => <ClipStill clip />
    <div className="relative flex h-dvh w-full flex-col overflow-hidden bg-kiosk-bg text-white">
      <header
        className="flex flex-wrap items-center justify-between gap-4 border-b border-kiosk-border px-4 py-4 sm:px-8">
        <div className="flex min-w-0 items-center gap-4">
          <button
            type_="button"
            onClick={_ => onBack()}
            ariaLabel={Lingui.UtilString.t`Back`}
            className="flex size-14 shrink-0 items-center justify-center rounded-full bg-kiosk-raised text-white transition-transform duration-150 ease-out active:scale-95">
            <Lucide.ArrowLeft \"aria-hidden"="true" size=24 />
          </button>
          <div className="min-w-0">
            <h1 className="text-2xl font-extrabold tracking-tight sm:text-3xl"> {t`Saved clips`} </h1>
            <p className="mt-0.5 truncate text-sm text-kiosk-muted">
              {switch kept {
              | None => t`Loading…`
              | Some(_) =>
                React.string(clipsCount(shown->Array.length) ++ " · " ++ Lingui.UtilString.t`${formatBytes(bytes)} on this device`)
              }}
            </p>
          </div>
        </div>
        {shown->Array.length == 0
          ? React.null
          : <div className="flex items-center gap-2">
              {selecting
                ? <button
                    type_="button"
                    onClick={_ => setSelected(_ => allSelected ? [] : shown->Array.map(k => k.clip.url))}
                    className="flex min-h-12 items-center rounded-full px-4 font-bold text-kiosk-accent transition-transform duration-150 ease-out active:scale-95">
                    {allSelected ? t`Deselect all` : t`Select all`}
                  </button>
                : React.null}
              <button
                type_="button"
                onClick={_ =>
                  (selecting ? action => action() : lock.guard)(() => {
                    setSelecting(on => !on)
                    setSelected(_ => [])
                  })}
                className="flex min-h-12 items-center rounded-full bg-kiosk-raised px-5 font-bold text-white transition-transform duration-150 ease-out active:scale-95">
                {selecting ? t`Cancel` : t`Select`}
              </button>
            </div>}
      </header>
      <div className="min-h-0 flex-1 overflow-y-auto px-4 pb-32 pt-6 sm:px-8">
        {switch kept {
        | Some(_) if shown->Array.length == 0 =>
          <p className="mt-6 border-2 border-dashed border-kiosk-border px-6 py-12 text-center text-kiosk-muted">
            {t`No saved clips. The clips a session makes stay here until you delete them.`}
          </p>
        | _ =>
          clipsByDay(shown, ~now=Date.now())
          ->Array.map(((day, clips)) =>
            <section key=day className="mb-8">
              <h2 className="mb-3 text-lg font-bold text-white"> {React.string(day)} </h2>
              <ul className="grid grid-cols-2 gap-4 md:grid-cols-3 xl:grid-cols-4">
                {clips
                ->Array.map(({clip, exported, shared}) => {
                  let picked = selected->Array.includes(clip.url)
                  let label =
                    clip.heat->Option.isSome
                      ? Lingui.UtilString.t`Rally ${clip.capturedAt}`
                      : Lingui.UtilString.t`Clip ${clip.capturedAt}`
                  <li
                    key=clip.url
                    className={cx([
                      "flex flex-col overflow-hidden border-2 bg-kiosk-surface",
                      picked ? "border-kiosk-accent" : "border-kiosk-border",
                    ])}>
                    <button
                      type_="button"
                      onClick={_ => selecting ? toggle(clip) : setPlaying(_ => Some(clip))}
                      ariaLabel={selecting ? label : Lingui.UtilString.t`Play ${label}`}
                      ariaPressed=?{selecting ? Some(picked ? #"true" : #"false") : None}
                      className="relative block aspect-video w-full overflow-hidden bg-black">
                      {still(clip)}
                      <span
                        className="absolute bottom-2 right-2 rounded bg-black/75 px-2 py-0.5 font-mono text-xs font-semibold text-white">
                        {React.string(clip.durationSeconds->Float.toFixed(~digits=0) ++ "s")}
                      </span>
                      {isHotClip(rules, clip)
                        ? <span
                            className="absolute left-2 top-2 flex items-center gap-1 rounded-full bg-red-500 px-2.5 py-1 text-xs font-bold text-white">
                            <Lucide.Flame \"aria-hidden"="true" className="fill-current" size=13 />
                            {t`Hot`}
                          </span>
                        : React.null}
                      {exported
                        ? <span
                            className="absolute right-2 top-2 flex items-center gap-1 rounded-full bg-black/75 px-2.5 py-1 text-xs font-bold text-kiosk-accent">
                            <Lucide.Check \"aria-hidden"="true" size=13 />
                            {t`Exported`}
                          </span>
                        : React.null}
                      {shared && !selecting
                        ? <span
                            className="absolute bottom-2 left-2 flex items-center gap-1 rounded-full bg-black/75 px-2.5 py-1 text-xs font-bold text-white">
                            <Lucide.QrCode \"aria-hidden"="true" size=13 />
                            {t`QR`}
                          </span>
                        : React.null}
                      {selecting
                        ? <span
                            ariaHidden=true
                            className={cx([
                              "absolute bottom-2 left-2 flex h-8 w-8 items-center justify-center rounded-full border-2",
                              picked ? "border-kiosk-accent bg-kiosk-accent text-kiosk-bg" : "border-white bg-black/40",
                            ])}>
                            {picked ? <Lucide.Check size=18 strokeWidth=3. /> : React.null}
                          </span>
                        : React.null}
                    </button>
                    <div className="flex min-h-14 items-center gap-2 p-2 pl-3 text-sm font-semibold text-white">
                      <Lucide.Film \"aria-hidden"="true" className="shrink-0 text-kiosk-muted" size=16 />
                      <span className="truncate"> {React.string(label)} </span>
                    </div>
                  </li>
                })
                ->React.array}
              </ul>
            </section>
          )
          ->React.array
        }}
      </div>
      {selecting
        ? <div
            className="absolute inset-x-0 bottom-0 z-30 flex flex-wrap items-center justify-between gap-3 border-t border-kiosk-border bg-kiosk-surface px-4 pb-[calc(1rem+env(safe-area-inset-bottom,0px))] pt-4 sm:px-8">
            <span className="font-semibold text-white">
              {chosen->Array.length == 0 ? t`Select clips` : React.string(clipsCount(chosen->Array.length))}
            </span>
            <span className="flex gap-3">
              <button
                type_="button"
                disabled={chosen->Array.length == 0}
                onClick={_ => remove(chosen)}
                className="flex min-h-14 items-center gap-2 rounded-2xl bg-red-500/20 px-5 font-extrabold text-red-300 transition-transform duration-150 ease-out active:translate-y-0.5 disabled:opacity-40">
                <Lucide.Trash2 \"aria-hidden"="true" size=20 />
                {t`Delete`}
              </button>
              <button
                type_="button"
                disabled={chosen->Array.length == 0}
                onClick={_ => setExportOpen(_ => true)}
                className="flex min-h-14 items-center gap-2 rounded-2xl bg-kiosk-accent px-6 font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-0.5 active:bg-kiosk-accentDark disabled:opacity-40">
                <Lucide.Download \"aria-hidden"="true" size=20 />
                {t`Export`}
              </button>
            </span>
          </div>
        : React.null}
      {pending->Array.length > 0
        ? <div
            role="status"
            className="absolute bottom-6 left-1/2 z-40 flex -translate-x-1/2 items-center gap-4 whitespace-nowrap rounded-full bg-kiosk-raised py-2 pl-5 pr-2 font-semibold text-white">
            {pending->Array.length == 1 ? t`Clip deleted` : t`${clipsCount(pending->Array.length)} deleted`}
            <button
              type_="button"
              onClick={_ => undo()}
              className="flex min-h-11 items-center gap-2 rounded-full bg-white px-4 font-bold text-kiosk-bg transition-transform duration-150 ease-out active:scale-95">
              <Icons.Undo2 \"aria-hidden"="true" size=17 />
              {t`Undo`}
            </button>
          </div>
        : React.null}
      {exportOpen
        ? <div className="absolute inset-0 z-40">
            <SaveRalliesSheet
              clips={chosen->Array.toReversed}
              rules
              allLabel={Lingui.UtilString.t`Selected clips`}
              onExported={_ => refresh()}
              onDeleteExported=remove
              onClose={() => {
                setExportOpen(_ => false)
                refresh()
              }}
            />
          </div>
        : React.null}
      {switch playing {
      | Some(clip) =>
        <Cover key={"library:" ++ clip.url} label={Lingui.UtilString.t`Clip playback`}>
          {close =>
            <ClipPlaybackScreen
              clip
              auto={clip.heat->Option.isSome}
              onSaved=refresh
              onDelete={() => close(() => {
                setPlaying(_ => None)
                remove([clip])
              })}
              onDone={() => close(() => {
                setPlaying(_ => None)
                refresh()
              })}
            />}
        </Cover>
      | None => React.null
      }}
    </div>
  }
}

module EndSessionDialog = {
  // Ending a live session while some of its clips haven't been exported:
  // they are deleted with it — review and export them, end anyway, or play on.
  @react.component
  let make = (~unexported: int, ~onReview: unit => unit, ~onConfirm: unit => unit, ~onCancel: unit => unit) =>
    <div className="absolute inset-0 z-[56] flex items-end justify-center p-3 sm:items-center sm:p-6">
      <button
        type_="button"
        ariaLabel={Lingui.UtilString.t`Keep playing`}
        onClick={_ => onCancel()}
        className="absolute inset-0 bg-black/70"
      />
      <section
        role="alertdialog"
        ariaModal=true
        ariaLabelledby="end-session-title"
        ariaDescribedby="end-session-body"
        className="relative w-full max-w-md rounded-[28px] bg-kiosk-surface p-6">
        <span className="flex size-12 items-center justify-center rounded-full bg-red-500/15 text-red-400">
          <Lucide.AlertTriangle className="size-6" />
        </span>
        <h2 id="end-session-title" className="mt-4 text-2xl font-extrabold text-white"> {t`End session?`} </h2>
        <p id="end-session-body" className="mt-2 text-kiosk-muted">
          {unexported == 1
            ? t`1 clip hasn't been exported and will be deleted from this kiosk when the session ends.`
            : t`${unexported->Int.toString} clips haven't been exported and will be deleted from this kiosk when the session ends.`}
        </p>
        <div className="mt-6 grid gap-2">
          <button
            type_="button"
            onClick={_ => onReview()}
            className="flex min-h-14 items-center justify-center rounded-2xl bg-kiosk-accent text-lg font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-0.5 active:bg-kiosk-accentDark">
            {t`Review & export clips`}
          </button>
          <button
            type_="button"
            onClick={_ => onConfirm()}
            className="flex min-h-14 items-center justify-center rounded-2xl bg-red-500/15 text-lg font-bold text-red-300 transition-[background-color,transform] duration-150 ease-out active:translate-y-0.5 active:bg-red-500/25">
            {t`End and delete clips`}
          </button>
          <button
            type_="button"
            onClick={_ => onCancel()}
            className="flex min-h-14 items-center justify-center rounded-2xl text-lg font-bold text-white transition-[background-color] duration-150 ease-out active:bg-white/10">
            {t`Keep playing`}
          </button>
        </div>
      </section>
    </div>
}

// The window's size, CSS px, as it resizes (the live view fills it).
let windowSize: unit => (float, float) = %raw(`() => [window.innerWidth, window.innerHeight]`)
let onWindowResize: (unit => unit) => unit => unit = %raw(`(f) => {
  window.addEventListener("resize", f);
  return () => window.removeEventListener("resize", f);
}`)
let useWindowSize = () => {
  let (size, setSize) = React.useState(windowSize)
  React.useEffect0(() => Some(onWindowResize(() => setSize(_ => windowSize()))))
  size
}

// Where a frame of fw × fh is drawn in a w × h box: fitted, centred (the
// native preview's letterbox).
type fitBox = {left: float, top: float, width: float, height: float}
let fitBox = ((w, h): (float, float), (fw, fh): (int, int)): fitBox => {
  let (fw, fh) = (Int.toFloat(fw), Int.toFloat(fh))
  let scale = fw > 0. && fh > 0. ? Math.min(w /. fw, h /. fh) : 0.
  let (width, height) = (fw *. scale, fh *. scale)
  {left: (w -. width) /. 2., top: (h -. height) /. 2., width, height}
}

// The live view's furthest digital zoom (the part on screen is what is recorded).
let liveMaxZoom = 4.

// How long the video controls stay up untouched.
let videoBarHideMs = 4000

module VideoBar = {
  // A saved video's playback over the live view (the design's live scrub
  // controls; tap the picture for them): the scrub bar over the whole video,
  // play/pause, a frame back and on, and the speed where the host can slow
  // it. A seek carries the session on from there.
  @react.component
  let make = (
    ~video: KioskHost.videoControls,
    ~playback: option<KioskHost.playback>,
    ~rate: float,
    ~onRate: float => unit,
    ~onDragging: bool => unit, // the bar stays up while its thumb is held
    ~onPoke: unit => unit, // any touch: it stays up a while longer
  ) => {
    let position = playback->Option.mapOr(0., p => p.position)
    let duration = playback->Option.mapOr(0., p => p.duration)
    let playing = playback->Option.mapOr(false, p => p.playing)
    // Seeks follow a dragged thumb at most every 150 ms (each one restarts
    // the host's reader); the video plays on from where it is let go if it
    // was playing. (was playing, last seek ms) while held.
    let held = React.useRef(None)
    // A seek on its way: shown until the video gets there.
    let (sought, setSought) = React.useState(() => None)
    React.useEffect2(() => {
      switch sought {
      | Some(target) if Math.abs(position -. target) < 0.5 => setSought(_ => None)
      | _ => ()
      }
      None
    }, (position, sought))
    React.useEffect1(() =>
      sought->Option.map(_ => {
        let id = setTimeout(() => setSought(_ => None), 2000)
        () => clearTimeout(id)
      })
    , [sought])
    let seek = t => {
      let target = Math.max(0., duration > 0. ? Math.min(t, duration) : t)
      setSought(_ => Some(target))
      video.seek(target)
    }
    let scrub = t =>
      switch held.current {
      | None => {
          held.current = Some((playing, Date.now()))
          onDragging(true)
          video.pause()
          seek(t)
        }
      | Some((wasPlaying, last)) if Date.now() -. last > 150. => {
          held.current = Some((wasPlaying, Date.now()))
          seek(t)
        }
      | Some(_) => ()
      }
    let release = t => {
      seek(t)
      switch held.current {
      | Some((wasPlaying, _)) => {
          held.current = None
          onDragging(false)
          if wasPlaying {
            video.play()
          }
        }
      | None => ()
      }
    }
    <div
      role="group"
      ariaLabel={Lingui.UtilString.t`Video playback`}
      onPointerDown={_ => onPoke()}
      className="absolute inset-x-3 bottom-[4.25rem] z-20 mx-auto flex max-w-5xl flex-col gap-2 rounded-[32px] bg-black/60 p-2 backdrop-blur-xl sm:inset-x-5 sm:bottom-[4.75rem] sm:p-3 lg:inset-x-6 lg:bottom-[5.75rem] lg:flex-row lg:items-center lg:gap-3">
      <div className="order-first min-w-0 lg:order-none lg:flex-1">
        <ScrubBar
          label={Lingui.UtilString.t`Video position`}
          position={sought->Option.getOr(position)}
          duration
          onScrub=scrub
          onRelease=release
        />
      </div>
      <div className="flex items-center gap-1.5 sm:gap-2 lg:order-first">
        <ControlButton
          label={playing ? Lingui.UtilString.t`Pause` : Lingui.UtilString.t`Play`}
          active=playing
          compact=true
          onClick={() => playing ? video.pause() : video.play()}
          icon={playing
            ? <Lucide.Pause \"aria-hidden"="true" className="fill-current" size=21 />
            : <Lucide.Play \"aria-hidden"="true" className="fill-current" size=21 />}
        />
        <ControlButton
          label={Lingui.UtilString.t`Previous frame`}
          compact=true
          onClick={() => video.step(-1)}
          icon={<Lucide.ChevronLeft \"aria-hidden"="true" size=24 />}
        />
        <ControlButton
          label={Lingui.UtilString.t`Next frame`}
          compact=true
          onClick={() => video.step(1)}
          icon={<Lucide.ChevronRight \"aria-hidden"="true" size=24 />}
        />
        {switch video.setRate {
        | Some(_) =>
          <ControlButton
            label={rate == 1. ? "1x" : rate == 0.5 ? "0.5x" : "0.25x"}
            onClick={() => onRate(rate == 1. ? 0.5 : rate == 0.5 ? 0.25 : 1.)}
            icon={<Lucide.Gauge \"aria-hidden"="true" size=19 />}
          />
        | None => React.null
        }}
      </div>
    </div>
  }
}

module LiveSession = {
  // A live game, full screen (the native apps' live view): the feed under the
  // HUD, the clip pills and the control bar; court setup takes the screen
  // over; a Challenge or a clip opens as a cover sliding up over it all while
  // capture continues underneath.
  @react.component
  let make = (
    ~stage: stage,
    ~resultMode: resultMode,
    ~elapsed: int,
    ~streamingEnabled: bool,
    ~stream: option<UserMedia.t>,
    ~reviewClip: option<clipState>,
    ~challenge: option<challengeState>,
    ~calibOpen: bool,
    ~onCalibOpen: unit => unit,
    ~onCalibDone: unit => unit,
    ~testMode: bool,
    ~rallyClips: array<clipState>,
    ~clipping: bool,
    ~bufferStatus: option<CaptureSession.status>,
    ~clipEnabled: bool,
    ~autoRallies: KioskHost.autoRallies,
    ~onAutoRallies: KioskHost.autoRallies => unit,
    ~rallyReviews: array<challengeState>,
    // Rallies are numbered as they end (Check call's "Rally 12").
    ~rallyNumber: challengeState => option<int>,
    ~ralliesEnded: int,
    ~rallyInPlay: bool,
    ~onPickRally: challengeState => unit,
    ~heat: option<Tails.streamReply>,
    ~streamError: option<string>,
    ~onLiveAction: liveAction => unit,
    ~onReviewClip: clipState => unit,
    ~onDeleteClip: unit => unit,
    // The session's clips so far, oldest first, for the review screen; one
    // deleted there; and the session's end (from the review screen).
    ~sessionClips: array<clipState>,
    ~onRemoveClips: array<clipState> => unit,
    // The clips saved or exported so far (their URLs), and a save's report:
    // ending asks first while any clip is not exported.
    ~exported: array<string>,
    ~onExported: array<clipState> => unit,
    // Told when the review screen opens and closes (the session's toasts wait under it).
    ~onReviewing: bool => unit,
    ~onEndLive: unit => unit,
    ~onResultDone: unit => unit,
    ~onOpenSettings: unit => unit,
    // What the session films: the camera or a saved video (which also names
    // the court it is calibrated against), and whether that video has ended.
    ~source: KioskHost.source,
    ~videoEnded: bool,
    // A saved video's controls and where it is (tap the picture for them).
    ~video: option<KioskHost.videoControls>,
    ~playback: option<KioskHost.playback>,
    // The digital zoom (a host that has one) and the frame it zooms in.
    ~zoom: option<KioskHost.zoomControls>,
    ~frameSize: option<(int, int)>,
    // The host shows the feed itself, under the page: the live view stays see-through.
    ~nativePreview: bool,
    // The camera running and its controls (None: none reported — a saved
    // video, test mode, or a host without camera controls).
    ~camera: option<(KioskHost.camera, KioskHost.cameraControls)>,
    ~cameraBusy: bool,
    ~onCameraLens: string => unit,
    ~onCameraMode: KioskHost.cameraMode => unit,
    ~onCameraZoom: float => unit,
    ~onCameraLock: bool => unit,
    // A tap on the camera's picture: focus and exposure held at that point of
    // the frame (fractions of it).
    ~onCameraFocusAt: (float, float) => unit,
  ) => {
    let host = KioskHostContext.use()
    let (streamShareOpen, setStreamShareOpen) = React.useState(() => false)
    let (cameraOpen, setCameraOpen) = React.useState(() => false)
    let (tunerOpen, setTunerOpen) = React.useState(() => false)
    let (reviewOpen, setReviewOpen) = React.useState(() => false)
    let (endAsked, setEndAsked) = React.useState(() => false)
    React.useEffect1(() => {
      onReviewing(reviewOpen)
      None
    }, [reviewOpen])
    let unexported = sessionClips->Array.filter(clip => !(exported->Array.includes(clip.url)))->Array.length
    // End session asks first while any clip has not been exported (they go with the session).
    let lock = KioskLock.use()
    let requestEnd = () =>
      lock.guard(() => {
        setTunerOpen(_ => false)
        unexported > 0 && host.library->Option.isNone ? setEndAsked(_ => true) : onEndLive()
      })
    let (autoClipsOpen, setAutoClipsOpen) = React.useState(() => false)
    // Court setup takes the screen (a camera change opens it): the sheet goes.
    React.useEffect1(() => {
      if calibOpen {
        setCameraOpen(_ => false)
      }
      None
    }, [calibOpen])
    // The court the session works on: the running camera view's, else the source's.
    let view = camera->Option.mapOr(KioskHost.courtView(source), ((c, _)) => c.view)
    // The DOM node court setup's toolbar portals into. A STABLE callback ref
    // (useCallback0) so React only calls it on mount/unmount — a fresh closure
    // each render would detach/attach, set state, and re-render in a loop.
    let (calibToolbarHost, setCalibToolbarHost) = React.useState(() => (None: option<Dom.element>))
    let calibToolbarRef = React.useCallback0(el => setCalibToolbarHost(_ => el->Nullable.toOption))
    let isRally = (clip: clipState) => rallyClips->Array.some(c => c.url == clip.url)
    // The rallies Auto-Rallies has kept.
    let kept = rallyClips->Array.length

    // The picture's box: the frame fitted into the screen, as the host draws
    // it (the whole screen while its size is unknown).
    let screen = useWindowSize()
    let box = frameSize->Option.mapOr(
      {left: 0., top: 0., width: fst(screen), height: snd(screen)},
      fitBox(screen, _),
    )
    // The digital zoom: the part of the frame on screen (None: all of it).
    // Another frame (another camera) starts unzoomed, as the host does.
    let (part, setPart) = React.useState(() => (None: option<PinchZoom.visible>))
    React.useEffect1(() => {
      setPart(_ => None)
      None
    }, [frameSize])
    let partOf = view => PinchZoom.zoomed(view) ? Some(PinchZoom.visible(view, ~w=box.width, ~h=box.height)) : None
    let applyZoom = next => {
      setPart(_ => next)
      zoom->Option.forEach(z => z.set(next))
    }
    // A saved video's controls: a tap on the picture shows or hides them;
    // untouched (and not held), they hide again. Its speed (where the host
    // can slow it) lasts the session.
    let (barShown, setBarShown) = React.useState(() => false)
    let (barPoke, setBarPoke) = React.useState(() => 0)
    let (barHeld, setBarHeld) = React.useState(() => false)
    let poke = () => setBarPoke(n => n + 1)
    let (rate, setRate) = React.useState(() => 1.)
    let applyRate = next => {
      setRate(_ => next)
      video->Option.flatMap(v => v.setRate)->Option.forEach(set => set(next))
    }
    React.useEffect3(() =>
      barShown && !barHeld
        ? {
            let id = setTimeout(() => setBarShown(_ => false), videoBarHideMs)
            Some(() => clearTimeout(id))
          }
        : None
    , (barShown, barHeld, barPoke))
    // With the bar away, a video that is not playing on at its own pace says so.
    let videoNote = switch (video, playback, barShown) {
    | (Some(_), Some(p), false) if videoEnded => Some((Lingui.UtilString.t`Ended`, p.position))
    | (Some(_), Some(p), false) if !p.playing => Some((Lingui.UtilString.t`Paused`, p.position))
    | (Some(_), Some(p), false) if rate != 1. => Some((Float.toString(rate) ++ "x", p.position))
    | _ => None
    }
    // A camera that can hold focus takes a tap as where to focus: the point
    // of the frame under it (through the digital zoom), marked a moment.
    let canFocus = video->Option.isNone && camera->Option.mapOr(false, ((_, controls)) => controls.lock)
    let (focusMark, setFocusMark) = React.useState(() => (None: option<(float, float)>))
    React.useEffect1(() =>
      switch focusMark {
      | Some(_) => {
          let id = setTimeout(() => setFocusMark(_ => None), 1200)
          Some(() => clearTimeout(id))
        }
      | None => None
      }
    , [focusMark])
    let framePoint = (x, y) => {
      let (fx, fy) = (x /. Math.max(box.width, 1.), y /. Math.max(box.height, 1.))
      switch part {
      | Some(p) => (p.left +. fx *. p.width, p.top +. fy *. p.height)
      | None => (fx, fy)
      }
    }
    let gesture = PinchZoom.use(
      ~view=part->Option.mapOr(PinchZoom.identity, PinchZoom.ofVisible(_, ~w=box.width, ~h=box.height)),
      ~maxScale=zoom->Option.isSome ? liveMaxZoom : 1.,
      ~onChange=view => {
        let next = partOf(view)
        setPart(_ => next)
        zoom->Option.forEach(z => z.preview(next))
      },
      ~onEnd=view => applyZoom(partOf(view)),
      ~onTap=(x, y) =>
        if video->Option.isSome {
          setBarShown(shown => !shown)
          poke()
        } else if canFocus {
          setFocusMark(_ => Some((x, y)))
          let (fx, fy) = framePoint(x, y)
          onCameraFocusAt(fx, fy)
        },
    )

    // overflow-clip, not -hidden: a hidden box still scrolls (focusing a
    // control past its edge shifted the whole live view sideways).
    <section
      className={cx([
        "relative h-dvh w-full overflow-clip text-white",
        nativePreview ? "bg-transparent" : "bg-black",
      ])}>
      {calibOpen
        ? // Court setup: its toolbar sits in the row above the frame, so
          // nothing covers the frame being calibrated.
          <div className="flex h-full flex-col bg-kiosk-bg">
            <div
              ref={ReactDOM.Ref.callbackDomRef(calibToolbarRef)} className="shrink-0 px-4 py-3 sm:px-6"
            />
            <div className="relative min-h-0 flex-1 bg-black">
              {switch (host.court.still, stream) {
              // The preview is native (the page cannot read it): calibrate on
              // a still the host captures.
              | (Some(getStill), None) =>
                <StillCourtSetup getStill view toolbarHost=calibToolbarHost onDone=onCalibDone />
              | _ =>
                <>
                  <LiveFeed stream />
                  <KioskCourtCalib
                    feed={stream->Option.map(s => KioskCourtCalib.Live(s))}
                    view
                    toolbarHost=calibToolbarHost
                    onDone=onCalibDone
                  />
                </>
              }}
            </div>
          </div>
        : <>
            <LiveFeed stream native=nativePreview />
            {video->Option.isSome || zoom->Option.isSome || canFocus
              ? <div
                  ariaHidden=true
                  className="absolute touch-none"
                  style={ReactDOM.Style.make(
                    ~left=box.left->Float.toString ++ "px",
                    ~top=box.top->Float.toString ++ "px",
                    ~width=box.width->Float.toString ++ "px",
                    ~height=box.height->Float.toString ++ "px",
                    (),
                  )}
                  onPointerDown=gesture.onPointerDown
                  onPointerMove=gesture.onPointerMove
                  onPointerUp=gesture.onPointerUp
                  onPointerCancel=gesture.onPointerCancel>
                  {switch focusMark {
                  | Some((x, y)) =>
                    <div
                      className="pointer-events-none absolute size-16 -translate-x-1/2 -translate-y-1/2 rounded-sm border-2 border-kiosk-accent"
                      style={ReactDOM.Style.make(
                        ~left=x->Float.toString ++ "px",
                        ~top=y->Float.toString ++ "px",
                        (),
                      )}
                    />
                  | None => React.null
                  }}
                </div>
              : React.null}
            {part->Option.isSome || videoNote->Option.isSome
              ? <div className="absolute left-1/2 top-12 z-20 flex -translate-x-1/2 items-center gap-2 sm:top-14">
                  {switch videoNote {
                  | Some((note, at)) =>
                    <div className="flex items-center gap-1 rounded-full bg-black/70 p-1 pl-4 backdrop-blur-md">
                      <span className="whitespace-nowrap font-mono text-sm font-semibold tabular-nums text-white">
                        {React.string(note ++ " " ++ clockTime(at))}
                      </span>
                      <button
                        type_="button"
                        onClick={_ => {
                          if rate != 1. {
                            applyRate(1.)
                          }
                          video->Option.forEach(v => v.play())
                        }}
                        className="flex h-11 items-center gap-1.5 whitespace-nowrap rounded-full bg-white px-4 text-sm font-bold text-kiosk-bg transition-transform duration-150 ease-out active:scale-95">
                        {videoEnded
                          ? <Lucide.RotateCcw \"aria-hidden"="true" size=16 />
                          : <Lucide.Play \"aria-hidden"="true" className="fill-current" size=16 />}
                        {videoEnded ? t`Replay` : t`Play`}
                      </button>
                    </div>
                  | None => React.null
                  }}
                  {switch part {
                  | Some(shown) =>
                    <div
                      className="flex items-center gap-1 rounded-full bg-black/70 p-1 pl-3 font-mono text-sm font-semibold text-white backdrop-blur-md">
                      <Lucide.ZoomIn \"aria-hidden"="true" className="text-kiosk-accent" size=15 />
                      {React.string((1. /. shown.width)->Float.toFixed(~digits=1) ++ "×")}
                      <button
                        type_="button"
                        onClick={_ => applyZoom(None)}
                        className="ml-1 flex h-11 items-center rounded-full bg-white/15 px-4 font-sans text-sm font-bold transition-transform duration-150 ease-out active:scale-95">
                        {t`Reset`}
                      </button>
                    </div>
                  | None => React.null
                  }}
                </div>
              : React.null}
            <LiveHud
              bufferStatus
              tracking={clipEnabled && !testMode}
              autoRallies=autoRallies.on
              kept
              heat
              streamError
              streamingEnabled
              elapsed
              onOpenStream={() => setStreamShareOpen(_ => true)}
              onCourtSetup={() => lock.guard(onCalibOpen)}
              onOpenSettings
              onOpenCamera={host.capabilities.cameraControls && camera->Option.isSome
                ? Some(() => lock.guard(() => setCameraOpen(_ => true)))
                : None}
              video={switch source {
              | SavedVideo({name}) => Some(name)
              | Camera(_) => None
              }}
              videoEnded
            />
            // The clip shelf shares the video bar's spot: it steps aside while the bar is up.
            <div
              className={cx([
                "transition-opacity duration-150 ease-out",
                video->Option.isSome && barShown ? "pointer-events-none opacity-0" : "opacity-100",
              ])}>
              <ClipList
                clips=sessionClips
                rules=autoRallies
                onOpen={() => {
                  setTunerOpen(_ => false)
                  setAutoClipsOpen(_ => true)
                }}
              />
            </div>
            {autoRallies.on && tunerOpen
              ? <RallyTuner
                  rules=autoRallies
                  onRules=onAutoRallies
                  onClose={() => setTunerOpen(_ => false)}
                />
              : React.null}
            {switch (video, barShown) {
            | (Some(video), true) =>
              <VideoBar video playback rate onRate=applyRate onDragging={held => setBarHeld(_ => held)} onPoke=poke />
            | _ => React.null
            }}
            <LiveControls
              onAction=onLiveAction
              onEnd=requestEnd
              clipEnabled
              clipping
              testMode
              autoRallies
              onToggleAutoRallies={() => lock.guard(() => onAutoRallies({...autoRallies, on: !autoRallies.on}))}
              tunerOpen
              onToggleTuner={() => tunerOpen ? setTunerOpen(_ => false) : lock.guard(() => setTunerOpen(_ => true))}
              rallyReady={rallyReviews->Array.length > 0}
              rallyInPlay
            />
            {autoClipsOpen
              ? <ClipsSheet
                  clips={sessionClips->Array.toReversed}
                  rules=autoRallies
                  // The list stays beneath the clip: closing the clip returns to it.
                  onSelect=onReviewClip
                  onReview={() => {
                    setAutoClipsOpen(_ => false)
                    setReviewOpen(_ => true)
                  }}
                  onClose={() => setAutoClipsOpen(_ => false)}
                />
              : React.null}
            {streamingEnabled && streamShareOpen
              ? <LiveStreamShare onClose={() => setStreamShareOpen(_ => false)} />
              : React.null}
            {switch (cameraOpen, camera) {
            | (true, Some((camera, controls))) =>
              <CameraSheet
                camera
                controls
                busy=cameraBusy
                onLens=onCameraLens
                onMode=onCameraMode
                onZoom=onCameraZoom
                onLock=onCameraLock
                onClose={() => setCameraOpen(_ => false)}
              />
            | _ => React.null
            }}
          </>}
      {stage == Processing
        ? <div
            ariaLive=#polite
            className="absolute inset-0 z-40 flex flex-col items-center justify-center bg-black/85 px-6 text-center backdrop-blur-sm">
            <p
              className="mb-5 rounded-full border-2 border-red-400/40 bg-red-500/15 px-4 py-3 font-mono text-xs font-semibold text-red-300">
              {t`LIVE SESSION CONTINUES · BUFFER RECORDING`}
            </p>
            <AnalyzingPanel />
          </div>
        : React.null}
      {switch (stage, resultMode, challenge, reviewClip) {
      | (Result, LiveResult(Challenge), Some(challenge), _) =>
        // One cover while rallies are switched within it.
        <Cover key="challenge" label={Lingui.UtilString.t`Check call review`}>
          {close =>
            <ChallengeScreen
              key={challenge.clip.url}
              challenge
              rallies={rallyChoices(
                ~current=challenge,
                ~reviews=rallyReviews,
                ~number=rallyNumber,
                ~ended=ralliesEnded,
              )}
              onPick=onPickRally
              onDone={() => close(onResultDone)}
            />}
        </Cover>
      | (Result, LiveResult(RallyClip), _, Some(clip)) =>
        <Cover key={"clip:" ++ clip.url} label={Lingui.UtilString.t`Clip playback`}>
          {close =>
            <ClipPlaybackScreen
              clip
              auto={isRally(clip)}
              onSaved={() => onExported([clip])}
              onDelete={() => close(onDeleteClip)}
              onDone={() => close(onResultDone)}
            />}
        </Cover>
      | _ => React.null
      }}
      {reviewOpen
        ? <Cover key="review" label={Lingui.UtilString.t`Review clips`}>
            {close =>
              <ReviewClips
                clips=sessionClips
                rules=autoRallies
                exported
                onExported
                onDelete=onRemoveClips
                onBack={() => close(() => setReviewOpen(_ => false))}
              />}
          </Cover>
        : React.null}
      {endAsked
        ? <EndSessionDialog
            unexported
            onReview={() => {
              setEndAsked(_ => false)
              setReviewOpen(_ => true)
            }}
            onConfirm={() => {
              setEndAsked(_ => false)
              onEndLive()
            }}
            onCancel={() => setEndAsked(_ => false)}
          />
        : React.null}
    </section>
  }
}

module AutoRalliesSwitch = {
  // Auto-Rallies on or off before a session (the session setup), and what it keeps.
  @react.component
  let make = (~rules: KioskHost.autoRallies, ~onToggle: unit => unit) =>
    <button
      type_="button"
      role="switch"
      ariaChecked={rules.on ? #"true" : #"false"}
      onClick={_ => onToggle()}
      className={cx([
        "flex min-h-24 w-full items-center justify-between gap-4 rounded-2xl border-2 p-4 text-left transition-[background-color,border-color,transform] duration-150 ease-out active:translate-y-1",
        rules.on ? "border-kiosk-accent bg-kiosk-accent/10 text-white" : "border-kiosk-border bg-kiosk-raised text-white",
      ])}>
      <span className="flex min-w-0 items-center gap-4">
        <span
          className={cx([
            "flex h-14 w-14 shrink-0 items-center justify-center border-2",
            rules.on ? "border-kiosk-accent text-kiosk-accent" : "border-kiosk-border text-kiosk-muted",
          ])}>
          <Lucide.Sparkles \"aria-hidden"="true" size=25 />
        </span>
        <span>
          <span className="block text-lg font-extrabold"> {React.string("Auto-Rallies")} </span>
          <span className="mt-1 block text-sm text-kiosk-muted">
            {switch rules.level {
            | KioskHost.EveryRally => t`Keep every rally as a clip`
            | KioskHost.HotRallies => t`Keep rallies hotter than ${(rules.minHeat *. 100.)->Float.toFixed(~digits=0)}`
            }}
          </span>
        </span>
      </span>
      <span
        className={cx([
          "shrink-0 border-2 px-4 py-2 font-mono text-sm font-bold",
          rules.on ? "border-kiosk-accent bg-kiosk-accent text-kiosk-bg" : "border-kiosk-muted text-kiosk-muted",
        ])}>
        {rules.on ? t`ON` : t`OFF`}
      </span>
    </button>
}

module BasicStart = {
  // The native apps' home (tails apps/README.md, UX 1): what a session
  // offers, whether the court and the tracker are ready, Start session.
  module StatusLine = {
    type tone = Good | Warn | Bad | Pending
    @react.component
    let make = (~tone: tone, ~children: React.element) =>
      <p className="flex items-center gap-3 text-base text-white">
        <span
          className={cx([
            "h-3 w-3 shrink-0 rounded-full",
            switch tone {
            | Good => "bg-kiosk-accent"
            | Warn => "bg-amber-400"
            | Bad => "bg-red-500"
            | Pending => "bg-kiosk-muted"
            },
          ])}
        />
        children
      </p>
  }

  module Feature = {
    @react.component
    let make = (~icon: React.element, ~title: React.element, ~detail: React.element) =>
      <li className="flex items-center gap-4">
        <span className="flex w-7 shrink-0 justify-center text-kiosk-accent"> icon </span>
        <span>
          <span className="block text-lg font-semibold text-white"> title </span>
          <span className="block text-sm text-kiosk-muted"> detail </span>
        </span>
      </li>
  }

  @react.component
  let make = (
    ~onStart: unit => promise<unit>,
    ~onStartVideo: KioskHost.savedVideo => promise<unit>,
    ~onOpenSettings: unit => unit,
    ~autoRallies: KioskHost.autoRallies,
    ~onToggleAutoRallies: unit => unit,
    ~onOpenLibrary: unit => unit,
  ) => {
    let host = KioskHostContext.use()
    let lock = KioskLock.use()
    let (health, setHealth) = React.useState(() => (None: option<KioskHost.health>))
    let (starting, setStarting) = React.useState(() => false)
    // What the device keeps (a host with a library): how many clips, how much space.
    let (kept, setKept) = React.useState(() => (None: option<(int, float)>))
    React.useEffect0(() => {
      let cancelled = ref(false)
      let run = async () => {
        let found = await host.health()
        if !cancelled.contents {
          setHealth(_ => Some(found))
        }
      }
      run()->ignore
      let list = async (library: KioskHost.library) => {
        let (clips, bytes) = await library.list()
        if !cancelled.contents {
          setKept(_ => Some((clips->Array.length, bytes)))
        }
      }
      host.library->Option.forEach(library => list(library)->ignore)
      Some(() => cancelled := true)
    })
    let start = () => {
      setStarting(_ => true)
      let run = async () => {
        await onStart()
        setStarting(_ => false)
      }
      run()->ignore
    }
    // The picker opens inside the tap; the session starts once a video is chosen.
    let startVideo = (pick: unit => promise<option<KioskHost.savedVideo>>) => {
      let run = async () =>
        switch await pick() {
        | Some(video) => {
            setStarting(_ => true)
            await onStartVideo(video)
            setStarting(_ => false)
          }
        | None => ()
        }
      run()->ignore
    }

    <div
      className="flex min-h-dvh w-full flex-col bg-gradient-to-b from-[#141414] to-[#050505] px-6 py-8 text-white sm:px-10 sm:py-10">
      <div className="flex items-start justify-between gap-4">
        <div>
          <p className="text-sm font-extrabold tracking-[0.3em] text-kiosk-accent"> {React.string("PICKLE TAILS")} </p>
          <h1 className="mt-2 text-4xl font-bold sm:text-5xl"> {t`Courtside Kiosk`} </h1>
        </div>
        <button
          type_="button"
          ariaLabel={Lingui.UtilString.t`Open kiosk settings`}
          onClick={_ => onOpenSettings()}
          className="flex h-14 w-14 shrink-0 items-center justify-center rounded-full border border-white/30 bg-white/10 text-white transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-white/20">
          <Lucide.Settings \"aria-hidden"="true" size=24 />
        </button>
      </div>
      <ul className="mt-8 grid max-w-xl gap-4">
        <Feature
          icon={<Lucide.Film \"aria-hidden"="true" size=22 />}
          title={t`Rally clips`}
          detail={t`The last 20 seconds, saved with one tap.`}
        />
        <Feature
          icon={<Lucide.ScanLine \"aria-hidden"="true" size=22 />}
          title={t`Challenge`}
          detail={t`Was it in? The last 8 seconds with every bounce marked.`}
        />
      </ul>
      <div className="mt-6 max-w-xl">
        <AutoRalliesSwitch rules=autoRallies onToggle={() => lock.guard(onToggleAutoRallies)} />
      </div>
      <div className="mt-10 flex flex-col gap-6 sm:flex-row sm:items-center">
        <div className="flex shrink-0 flex-col gap-3 sm:min-w-64">
          <button
            type_="button"
            disabled=starting
            onClick={_ => start()}
            className="flex min-h-16 items-center justify-center gap-3 rounded-full border-2 border-kiosk-accent bg-kiosk-accent px-8 text-xl font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-accentDark disabled:opacity-60">
            <Lucide.Play \"aria-hidden"="true" className="fill-current" size=22 />
            {starting ? t`Starting…` : t`Start session`}
          </button>
          {switch host.pickVideo {
          | Some(pick) =>
            <button
              type_="button"
              disabled=starting
              onClick={_ => lock.guard(() => startVideo(pick))}
              className="flex min-h-14 items-center justify-center gap-3 rounded-full border-2 border-white/30 bg-white/5 px-6 font-bold text-white transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-white/10 disabled:opacity-60">
              <Lucide.Images \"aria-hidden"="true" size=20 />
              {t`Play a saved video`}
            </button>
          | None => React.null
          }}
          {switch kept {
          | Some((count, bytes)) =>
            <button
              type_="button"
              disabled=starting
              onClick={_ => onOpenLibrary()}
              className="flex min-h-14 items-center justify-center gap-3 rounded-full border-2 border-white/30 bg-white/5 px-6 font-bold text-white transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-white/10 disabled:opacity-60">
              <Lucide.Film \"aria-hidden"="true" size=20 />
              {t`Saved clips`}
              {count > 0
                ? <span className="font-semibold text-kiosk-muted">
                    {React.string(Int.toString(count) ++ " · " ++ formatBytes(bytes))}
                  </span>
                : React.null}
            </button>
          | None => React.null
          }}
        </div>
        <div ariaLive=#polite className="grid gap-2">
          {switch health {
          | None => <StatusLine tone=Pending> {t`Checking tracker…`} </StatusLine>
          | Some({service, court}) =>
            <>
              {switch court {
              | CourtOnFile({width, height}) =>
                <StatusLine tone=Good>
                  {t`Court calibrated (${width->Int.toString}x${height->Int.toString})`}
                </StatusLine>
              | NoCourt =>
                <StatusLine tone=Warn>
                  {t`Court not set up — the session opens Court setup first`}
                </StatusLine>
              | CourtUnknown => React.null
              }}
              {switch service {
              | Ok({version, devAttest}) =>
                <StatusLine tone=Good>
                  {React.string(
                    [
                      Some(Lingui.UtilString.t`Tracker online`),
                      version->Option.map(v => "v" ++ v),
                      devAttest ? Some(Lingui.UtilString.t`dev attestation`) : None,
                    ]
                    ->Array.filterMap(part => part)
                    ->Array.join(" · "),
                  )}
                </StatusLine>
              | Error(reason) =>
                <StatusLine tone=Bad> {t`Tracker offline — ${reason}`} </StatusLine>
              }}
            </>
          }}
        </div>
      </div>
    </div>
  }
}

// `host` is the platform the kiosk runs on (KioskHost): the website's
// BrowserHost unless an app provides its own.
@react.component
// `autostart`: a session to start at once (an unattended kiosk, a test run).
let make = (
  ~host: KioskHost.t=BrowserHost.host,
  ~startScreen: startScreen=Basic,
  ~autostart: option<KioskHost.source>=?,
) => {
  let (category, setCategory) = React.useState(() => Live)
  let (selectedAnalysisMode, setSelectedAnalysisMode) = React.useState(() => DropShot)
  let (streamingEnabled, setStreamingEnabled) = React.useState(() => false)
  let (stage, setStage) = React.useState(() => Ready)
  let (resultMode, setResultMode) = React.useState(() => LiveResult(RallyClip))
  let (elapsed, setElapsed) = React.useState(() => 0)
  let (notice, setNotice) = React.useState(() => None)
  // The running session's live feed (KioskHost.preview).
  let (preview, setPreview) = React.useState(() => (None: option<KioskHost.preview>))
  let (settingsOpen, setSettingsOpen) = React.useState(() => false)
  // Bumped when Settings closes: the start screen checks the tracker again
  // (its URL may have changed).
  let (settingsCloses, setSettingsCloses) = React.useState(() => 0)
  // The saved clips (a host that keeps them), over the home.
  let (libraryOpen, setLibraryOpen) = React.useState(() => false)
  // Kiosk mode (a host that has it), and an operator action waiting for the PIN.
  let (kioskState, setKioskState) = React.useState(() => (None: option<KioskHost.kioskState>))
  let (pinFor, setPinFor) = React.useState(() => (None: option<unit => unit>))
  React.useEffect0(() => {
    let cancelled = ref(false)
    host.kiosk->Option.forEach(kiosk => {
      let run = async () => {
        let state = await kiosk.state()
        if !cancelled.contents {
          setKioskState(_ => Some(state))
        }
      }
      run()->ignore
    })
    Some(() => cancelled := true)
  })
  // Privacy (a host whose label data can leave the device): the user's
  // answer, None until the host has said; the consent screen until answered.
  let (consent, setConsent) = React.useState(() => (None: option<KioskHost.dataConsent>))
  React.useEffect0(() => {
    let cancelled = ref(false)
    host.privacy->Option.forEach(privacy => {
      let run = async () => {
        let answer = await privacy.consent()
        if !cancelled.contents {
          setConsent(_ => Some(answer))
        }
      }
      run()->ignore
    })
    Some(() => cancelled := true)
  })
  // Nothing to ask here (a browser), or answered: the kiosk may run.
  let consentSettled = switch (host.privacy, consent) {
  | (None, _) | (Some(_), Some(Granted | Declined)) => true
  | (Some(_), None | Some(Unasked)) => false
  }
  let lock: KioskLock.t = {
    state: kioskState,
    guard: action => kioskState->Option.mapOr(false, state => state.on) ? setPinFor(_ => Some(action)) : action(),
    changed: state => setKioskState(_ => Some(state)),
  }
  let (cameras, setCameras) = React.useState(() => [])
  let (selectedCameraId, setSelectedCameraId) = React.useState(() => None)
  // The camera choice beyond the lens: the capture mode (None: 1080p), and
  // each lens's zoom (keyed by lens id; "" = the default camera).
  let (cameraMode, setCameraMode) = React.useState(() => (None: option<KioskHost.cameraMode>))
  let (cameraZooms, setCameraZooms) = React.useState(() => (Dict.make(): Dict.t<float>))
  // The session's camera as the host reports it, whether a change is in
  // flight, and the view and frame size it last reported (another camera
  // opens court setup, as a session's start does).
  let (liveCamera, setLiveCamera) = React.useState(() => (None: option<(KioskHost.camera, KioskHost.cameraControls)>))
  let (cameraBusy, setCameraBusy) = React.useState(() => false)
  let cameraViewRef: React.ref<option<(KioskCourt.view, int, int)>> = React.useRef(None)
  let (captureMode, setCaptureMode) = React.useState(() => CaptureSession.LocalRing)
  let (testMode, setTestMode) = React.useState(() => false)
  // The running session's source, and whether a saved video has played out.
  let (sessionSource, setSessionSource) = React.useState(() => KioskHost.Camera(KioskHost.defaultCamera))
  let (videoEnded, setVideoEnded) = React.useState(() => false)
  // A saved video's controls and position, the digital zoom (hosts that have
  // them), and the session's frame size.
  let (videoControls, setVideoControls) = React.useState(() => (None: option<KioskHost.videoControls>))
  let (playback, setPlayback) = React.useState(() => (None: option<KioskHost.playback>))
  let (zoomControls, setZoomControls) = React.useState(() => (None: option<KioskHost.zoomControls>))
  let (frameSize, setFrameSize) = React.useState(() => (None: option<(int, int)>))
  // The running session (KioskHost.session). A ref, not state: handlers need
  // the current session without re-rendering on session identity.
  let sessionRef: React.ref<option<KioskHost.session>> = React.useRef(None)
  let (captureStatus, setCaptureStatus) = React.useState(() => (None: option<CaptureSession.status>))
  let (clippingReady, setClippingReady) = React.useState(() => false)
  // Auto-saved clip history (newest first), the clip open in review, and
  // whether a takeClip is currently in flight.
  let (clips, setClips) = React.useState(() => ([]: array<clipState>))
  let (reviewClip, setReviewClip) = React.useState(() => (None: option<clipState>))
  let (challenge, setChallenge) = React.useState(() => (None: option<challengeState>))
  // Court calibration overlay: opens when a live session starts (prefilled
  // from the last confirmed corners), reopenable from the session controls.
  let (calibOpen, setCalibOpen) = React.useState(() => false)
  let (clipping, setClipping) = React.useState(() => false)
  let clipsRef: React.ref<array<clipState>> = React.useRef([])
  // Auto-Rallies: which rallies the tracker ends become clips, the rally clips
  // of this session (all kept — the reel joins them; their own strip, so they
  // never push out clips saved by hand), and whether the session ends with
  // them joined into one video.
  let (autoRallies, setAutoRallies) = React.useState(() => KioskHost.defaultAutoRallies)
  // Kitchen contacts (the host's people model): the live picture's player discs and Check call's list.
  let (kitchen, setKitchen) = React.useState(() => false)
  // For the session's event handlers (made once per session).
  let autoRalliesRef = React.useRef(KioskHost.defaultAutoRallies)
  let (rallyClips, setRallyClips) = React.useState(() => ([]: array<clipState>))
  let (exported, setExported) = React.useState(() => ([]: array<string>))
  // The review screen is up over the live view.
  let (reviewing, setReviewing) = React.useState(() => false)
  let rallyClipsRef: React.ref<array<clipState>> = React.useRef([])
  // Each clip's URL in the order it arrived: the end screen lists them so.
  let arrivalRef: React.ref<array<string>> = React.useRef([])
  let (heat, setHeat) = React.useState(() => (None: option<Tails.streamReply>))
  let (streamError, setStreamError) = React.useState(() => (None: option<string>))
  // The settled bounces' reviews (newest first; Check call opens the first).
  // The rallies the tracker ended, reviewed (newest first): Check call's list.
  let (rallyReviews, setRallyReviews) = React.useState(() => ([]: array<challengeState>))
  // The session's rallies, numbered as they end (by their review's clip).
  let (ralliesEnded, setRalliesEnded) = React.useState(() => 0)
  let rallyNumbers: React.ref<Dict.t<int>> = React.useRef(Dict.make())
  let rallyReviewsRef: React.ref<array<challengeState>> = React.useRef([])
  // The review on screen: a bounce leaving the strip while open is released once it closes.
  let challengeRef: React.ref<option<challengeState>> = React.useRef(None)

  // ── FeliCa test reader ────────────────────────────────────────────────────
  // Once connected (one chooser prompt, from Settings), the reader is polled
  // for as long as the kiosk page is open, in every stage; a scanned card
  // pops FelicaCardModal. "kiosk.felicaTest" remembers it's on, and Chrome
  // remembers the device grant, so a reload resumes without prompting.
  let (felicaStatus, setFelicaStatus) = React.useState(() => FelicaOff)
  let (felicaDevice, setFelicaDevice) = React.useState(() => (None: option<Felica.device>))
  let (felicaScan, setFelicaScan) = React.useState(() => (None: option<felicaScan>))
  // The running watch loop: a new one waits for the previous to release the
  // device (StrictMode mounts effects twice; two loops would fight over it).
  let felicaRun: React.ref<promise<unit>> = React.useRef(Promise.resolve())
  let felicaOn = () => getStoredItem(felicaStorageKey)->Nullable.toOption == Some("1")

  React.useEffect1(() => {
    switch felicaDevice {
    | None => None
    | Some(device) => {
        let controller = Felica.makeAbortController()
        let name = device->Felica.productName->Nullable.toOption->Option.getOr("RC-S300")
        let cancelled = ref(false)
        let run = async () => {
          await felicaRun.current
          if !cancelled.contents {
            setFelicaStatus(_ => FelicaListening(name))
            try {
              await Felica.watchCards(
                device,
                card =>
                  setFelicaScan(_ => Some({card, at: Date.make()->Date.toLocaleTimeString})),
                controller->Felica.signal,
              )
            } catch {
            | exn =>
              if !cancelled.contents {
                setFelicaStatus(_ => FelicaFailed(Felica.errorMessage(exn)))
                setFelicaDevice(_ => None)
              }
            }
          }
        }
        felicaRun.current = run()
        Some(
          () => {
            cancelled := true
            controller->Felica.abort
          },
        )
      }
    }
  }, [felicaDevice])

  // Resume on load (no prompt: the grant persists) and when the reader is
  // plugged back in.
  React.useEffect0(() => {
    if felicaOn() && Felica.isSupported() {
      let resume = async () =>
        switch await Felica.grantedReader() {
        | Some(device) => setFelicaDevice(_ => Some(device))
        | None =>
          setFelicaStatus(_ => FelicaFailed("Reader not found — plug it in, or reconnect it here."))
        }
      resume()->ignore
    }
    Felica.isSupported()
      ? Some(
          Felica.onReaderConnected(device =>
            if felicaOn() {
              setFelicaDevice(_ => Some(device))
            }
          ),
        )
      : None
  })

  // From the Settings button: the device chooser needs this user gesture.
  let connectFelica = () => {
    setFelicaStatus(_ => FelicaConnecting)
    let run = async () =>
      try {
        let device = switch await Felica.grantedReader() {
        | Some(device) => device
        | None => await Felica.requestReader()
        }
        setStoredItem(felicaStorageKey, "1")
        setFelicaDevice(_ => Some(device))
      } catch {
      | exn => setFelicaStatus(_ => FelicaFailed(Felica.errorMessage(exn)))
      }
    run()->ignore
  }

  let disconnectFelica = () => {
    setStoredItem(felicaStorageKey, "0")
    setFelicaDevice(_ => None)
    setFelicaStatus(_ => FelicaOff)
  }

  // Restore the persisted camera and capture-mode choices. Runs in an effect
  // because the page is SSR'd and localStorage only exists in the browser.
  React.useEffect0(() => {
    switch getStoredItem(cameraStorageKey)->Nullable.toOption {
    | Some(id) if id != "" => setSelectedCameraId(_ => Some(id))
    | _ => ()
    }
    switch getStoredItem(testModeStorageKey)->Nullable.toOption {
    | Some("1") => setTestMode(_ => true)
    | _ => ()
    }
    let stored = key => getStoredItem(key)->Nullable.toOption
    switch stored(autoRalliesStorageKey)->Option.flatMap(autoRalliesOfJson) {
    | Some(rules) => setAutoRallies(_ => rules)
    | None => {
        // Carried over from auto-clip (hot rallies) and Record Rallies (every rally, one video).
        let minHeat =
          stored(legacyThresholdKey)
          ->Option.flatMap(Float.fromString)
          ->Option.mapOr(KioskHost.defaultAutoRallies.minHeat, clampMinHeat)
        switch (stored(legacyAutoClipKey), stored(legacyRecordRalliesKey)) {
        | (_, Some("1")) => setAutoRallies(_ => {on: true, level: KioskHost.EveryRally, minHeat})
        | (Some("1"), _) => setAutoRallies(_ => {on: true, level: KioskHost.HotRallies, minHeat})
        | (Some("0"), _) => setAutoRallies(_ => {...KioskHost.defaultAutoRallies, on: false, minHeat})
        | _ => ()
        }
      }
    }
    switch stored(kitchenStorageKey) {
    | Some("1") => setKitchen(_ => true)
    | _ => ()
    }
    switch getStoredItem(cameraModeStorageKey)->Nullable.toOption->Option.flatMap(modeOfKey) {
    | Some(mode) => setCameraMode(_ => Some(mode))
    | None => ()
    }
    switch getStoredItem(cameraZoomStorageKey)->Nullable.toOption {
    | Some(raw) =>
      try {
        switch JSON.parseExn(raw) {
        | Object(entries) =>
          setCameraZooms(_ =>
            entries
            ->Dict.toArray
            ->Array.filterMap(((lens, value)) =>
              switch value {
              | Number(z) => Some((lens, z))
              | _ => None
              }
            )
            ->Dict.fromArray
          )
        | _ => ()
        }
      } catch {
      | _ => ()
      }
    | None => ()
    }
    switch getStoredItem(CaptureSession.modeStorageKey)
    ->Nullable.toOption
    ->Option.flatMap(CaptureSession.modeFromString) {
    | Some(mode) => setCaptureMode(_ => mode)
    | None => ()
    }
    None
  })

  // Session timer shown in the camera overlay.
  React.useEffect2(() => {
    let liveSessionRunning = category == Live && stage != Ready
    if !liveSessionRunning && stage != Active {
      None
    } else {
      let timer = setInterval(() => setElapsed(value => value + 1), 1000)
      Some(() => clearInterval(timer))
    }
  }, (category, stage))

  // TODO(kiosk): replace this fake delay with the real pipelines for line
  // check and the analysis modes. The rally-clip path is real now — it
  // resolves itself via takeClip — so it is excluded here.
  React.useEffect2(() => {
    if (
      stage == Processing &&
      resultMode != LiveResult(RallyClip) &&
      resultMode != LiveResult(Challenge)
    ) {
      let timer = setTimeout(() => setStage(_ => Result), 1400)
      Some(() => clearTimeout(timer))
    } else {
      None
    }
  }, (stage, resultMode))

  React.useEffect1(() => {
    switch notice {
    | Some(_) =>
      let timer = setTimeout(() => setNotice(_ => None), 2800)
      Some(() => clearTimeout(timer))
    | None => None
    }
  }, [notice])

  // Deletion/eviction/session-end release clips explicitly; this pair covers
  // the page unmounting with clips still in the history (and a session running).
  React.useEffect1(() => {
    clipsRef.current = clips
    None
  }, [clips])
  React.useEffect1(() => {
    rallyClipsRef.current = rallyClips
    None
  }, [rallyClips])
  React.useEffect1(() => {
    autoRalliesRef.current = autoRallies
    None
  }, [autoRallies])
  React.useEffect1(() => {
    rallyReviewsRef.current = rallyReviews
    None
  }, [rallyReviews])
  React.useEffect1(() => {
    challengeRef.current = challenge
    None
  }, [challenge])
  React.useEffect0(() =>
    Some(
      () => {
        clipsRef.current->Array.forEach(host.release)
        rallyClipsRef.current->Array.forEach(host.release)
        rallyReviewsRef.current->Array.forEach(review => host.release(review.clip))
        sessionRef.current->Option.forEach(session => session.stop())
      },
    )
  )

  // Newest first, bounded so a long session cannot accumulate unbounded clip
  // memory; evicted clips are released.
  // Newest first; every clip stays for the session (its end lists them all).
  let pushClip = (previous: array<clipState>, clip: clipState) => {
    arrivalRef.current = arrivalRef.current->Array.concat([clip.url])
    [clip]->Array.concat(previous)
  }

  let stopSession = () => {
    sessionRef.current->Option.forEach(session => session.stop())
    sessionRef.current = None
    setVideoControls(_ => None)
    setPlayback(_ => None)
    setZoomControls(_ => None)
    setFrameSize(_ => None)
    setLiveCamera(_ => None)
    cameraViewRef.current = None
    setPreview(_ => None)
    setCaptureStatus(_ => None)
    setClippingReady(_ => false)
    setHeat(_ => None)
    setStreamError(_ => None)
  }

  // The session's end: its clips are released — or, `keepClips`, handed on
  // (the session's end screen releases them). (Releasing twice under
  // StrictMode double-invoke is harmless.)
  let resetSession = (~keepClips=false) => {
    setStage(_ => Ready)
    setElapsed(_ => 0)
    setReviewClip(_ => None)
    let release = (previous: array<clipState>) => keepClips ? () : previous->Array.forEach(host.release)
    setClips(previous => {
      release(previous)
      []
    })
    setRallyClips(previous => {
      release(previous)
      []
    })
    arrivalRef.current = []
    setExported(_ => [])
    setReviewing(_ => false)
    setRallyReviews(previous => {
      previous->Array.forEach(review => host.release(review.clip))
      []
    })
    rallyNumbers.current = Dict.make()
    setRalliesEnded(_ => 0)
    stopSession()
  }

  // A rally's review joins the list; past what Auto-Rallies keeps reviewable
  // (all while every rally is kept, else the last 3) the oldest leave it
  // (released, unless on screen — then when its review closes).
  let pushRallyReview = (previous: array<challengeState>, review: challengeState) => {
    let next = [review]->Array.concat(previous)
    switch KioskHost.reviewsKept(autoRalliesRef.current) {
    | None => next
    | Some(keep) => {
        let isOpen = (r: challengeState) =>
          challengeRef.current->Option.mapOr(false, open_ => open_.clip.url == r.clip.url)
        next->Array.sliceToEnd(~start=keep)->Array.forEach(r => isOpen(r) ? () : host.release(r.clip))
        next->Array.slice(~start=0, ~end=keep)
      }
    }
  }

  let refreshCameras = async () => {
    let found = await host.cameras()
    setCameras(_ => found)
  }

  let openSettings = () =>
    lock.guard(() => {
      setSettingsOpen(_ => true)
      refreshCameras()->ignore
    })

  // Keep the picker current while it's open if a camera is (un)plugged.
  React.useEffect1(() => {
    if settingsOpen {
      Some(host.watchCameras(() => refreshCameras()->ignore))
    } else {
      None
    }
  }, [settingsOpen])

  let zoomFor = (zooms: Dict.t<float>, lens: option<string>) => zooms->Dict.get(lens->Option.getOr(""))->Option.getOr(1.)
  let cameraChoice = (): KioskHost.cameraChoice => {
    lens: selectedCameraId,
    mode: cameraMode,
    zoom: zoomFor(cameraZooms, selectedCameraId),
  }

  // A running session takes a new camera choice at once (a new lens or mode
  // restarts its buffer; clips stay); otherwise the next session opens with it.
  let applyCamera = async (next: KioskHost.cameraChoice) =>
    switch sessionRef.current {
    | Some(session) => {
        setCameraBusy(_ => true)
        switch await session.setCamera(next) {
        | Ok() => ()
        | Error(KioskHost.CameraUnavailable) => setNotice(_ => Some(CameraError))
        | Error(KioskHost.VideoUnreadable(reason)) => setNotice(_ => Some(VideoUnreadable(reason)))
        }
        setCameraBusy(_ => false)
      }
    | None => ()
    }

  let selectCamera = async (deviceId: option<string>) => {
    setSelectedCameraId(_ => deviceId)
    switch deviceId {
    | Some(id) => setStoredItem(cameraStorageKey, id)
    | None => removeStoredItem(cameraStorageKey)
    }
    await applyCamera({lens: deviceId, mode: cameraMode, zoom: zoomFor(cameraZooms, deviceId)})
  }

  let selectCameraMode = (mode: KioskHost.cameraMode) => {
    setCameraMode(_ => Some(mode))
    setStoredItem(cameraModeStorageKey, modeKey(mode))
    applyCamera({...cameraChoice(), mode: Some(mode)})->ignore
  }

  let selectCameraZoom = (zoom: float) => {
    let zooms = cameraZooms->Dict.copy
    zooms->Dict.set(selectedCameraId->Option.getOr(""), zoom)
    setCameraZooms(_ => zooms)
    JSON.stringifyAny(zooms)->Option.forEach(raw => setStoredItem(cameraZoomStorageKey, raw))
    applyCamera({...cameraChoice(), zoom})->ignore
  }

  let lockCamera = (on: bool) =>
    switch sessionRef.current {
    | Some(session) => {
        setCameraBusy(_ => true)
        let run = async () => {
          switch await session.lockFocus(on) {
          | Ok() => ()
          | Error(reason) => setNotice(_ => Some(CameraControlFailed(reason)))
          }
          setCameraBusy(_ => false)
        }
        run()->ignore
      }
    | None => ()
    }

  let focusCameraAt = (x, y) =>
    switch sessionRef.current {
    | Some(session) => {
        let run = async () =>
          switch await session.focusAt(x, y) {
          | Ok() => ()
          | Error(reason) => setNotice(_ => Some(CameraControlFailed(reason)))
          }
        run()->ignore
      }
    | None => ()
    }

  let selectCaptureMode = (mode: CaptureSession.mode) => {
    setCaptureMode(_ => mode)
    setStoredItem(CaptureSession.modeStorageKey, CaptureSession.modeToString(mode))
  }

  // Start a session on the host — the camera, and in a live game the rolling
  // buffer (with sound, for clips) — and show the feed in the session
  // workspace.
  let startSession = async (source: KioskHost.source) => {
    let live = category == Live
    setVideoEnded(_ => false)
    let events: KioskHost.events = {
      onPreview: next => setPreview(_ => Some(next)),
      onStatus: status => setCaptureStatus(_ => status),
      onClippingReady: ready => setClippingReady(_ => ready),
      onHeat: reading => setHeat(_ => reading),
      onStreamError: error => setStreamError(_ => error),
      onRallyClip: clip => {
        arrivalRef.current = arrivalRef.current->Array.concat([clip.url])
        setRallyClips(previous => [clip]->Array.concat(previous))
        if autoRalliesRef.current->KioskHost.isHot(clip.heat->Option.getOr(0.)) {
          setNotice(_ => Some(HotRallyKept))
        }
      },
      onRallyReview: review => {
        rallyNumbers.current->Dict.set(review.clip.url, rallyNumbers.current->Dict.keysToArray->Array.length + 1)
        setRalliesEnded(_ => rallyNumbers.current->Dict.keysToArray->Array.length)
        setRallyReviews(previous => pushRallyReview(previous, review))
      },
      onVideoEnded: () => setVideoEnded(_ => true),
      onPlayback: next => {
        setPlayback(_ => Some(next))
        if next.playing {
          setVideoEnded(_ => false)
        }
      },
      onFrame: (width, height) => setFrameSize(_ => Some((width, height))),
      onCamera: (camera, controls) => {
        setLiveCamera(_ => Some((camera, controls)))
        // Another camera — lens, zoom or frame size — is calibrated as a
        // session's start is: court setup opens over it, prefilled with its
        // court when it has one. (The first report is the start itself; a
        // focus lock or a frame-rate change keeps the view.)
        let seen = (camera.view, camera.mode.width, camera.mode.height)
        switch cameraViewRef.current {
        // The session's start: its court is set up on the camera it reports
        // (a built-in camera's court lasts the session, a USB camera's is kept).
        | None if live && host.capabilities.courtSetup => setCalibOpen(_ => true)
        | Some(previous) if previous != seen && live && host.capabilities.courtSetup => setCalibOpen(_ => true)
        | _ => ()
        }
        cameraViewRef.current = Some(seen)
      },
      // The device moved (the apps' motion sensors) and the court with it in
      // the picture: a built-in camera's court no longer holds — the host
      // dropped it. Set it up again from where the host followed the marks to.
      onCameraMoved: followed => {
        let at = Dict.fromArray(followed->Array.map((p: KioskHost.trackedPoint) => (p.name, (p.x, p.y))))
        KioskCourt.deviceMoved(
          ~keep=cameraViewRef.current->Option.map(((view, _, _)) => view),
          ~move=a => at->Dict.get(a.name)->Option.mapOr(a, ((x, y)) => {...a, x, y}),
        )
        setNotice(_ => Some(CameraMoved))
        if live && host.capabilities.courtSetup {
          setCalibOpen(_ => true)
        }
      },
    }
    let options: KioskHost.startOptions = {
      source,
      live,
      testMode: testMode && live,
      captureMode,
      events,
    }
    switch await host.start(options) {
    | Ok(session) => {
        sessionRef.current = Some(session)
        setVideoControls(_ => session.video)
        setZoomControls(_ => session.zoom)
        setSessionSource(_ => source)
        session.setAutoRallies(autoRallies)
        session.setKitchen(kitchen)
        setElapsed(_ => 0)
        setStage(_ => Active)
        // Court setup opens over a live session's feed — a saved video's now,
        // a camera's once it reports which camera it is (onCamera). A test
        // session runs on the server's test clip, which carries its own court.
        switch source {
        | SavedVideo(_) if live && !testMode && host.capabilities.courtSetup => setCalibOpen(_ => true)
        | _ => ()
        }
      }
    | Error(KioskHost.CameraUnavailable) => setNotice(_ => Some(CameraError))
    | Error(KioskHost.VideoUnreadable(reason)) => setNotice(_ => Some(VideoUnreadable(reason)))
    }
  }
  let startCamera = () => startSession(KioskHost.Camera(cameraChoice()))
  let startVideo = video => startSession(KioskHost.SavedVideo(video))

  // Once, even under StrictMode's double mount, and not before the consent
  // screen is answered.
  let autostarted = React.useRef(false)
  React.useEffect1(() => {
    switch autostart {
    | Some(source) if consentSettled && !autostarted.current => {
        autostarted.current = true
        startSession(source)->ignore
      }
    | _ => ()
    }
    None
  }, [consentSettled])

  let handleAutoRallies = (next: KioskHost.autoRallies) => {
    setAutoRallies(_ => next)
    setStoredItem(autoRalliesStorageKey, autoRalliesJson(next))
    sessionRef.current->Option.forEach(session => session.setAutoRallies(next))
  }

  let handleKitchen = (on: bool) => {
    setKitchen(_ => on)
    setStoredItem(kitchenStorageKey, on ? "1" : "0")
    sessionRef.current->Option.forEach(session => session.setKitchen(on))
  }

  // Whether the tracker has a rally in play (Check call is about it).
  let rallyInPlay =
    heat
    ->Option.flatMap(reply => reply.rally)
    ->Option.flatMap(rally => rally->Js.Nullable.toOption)
    ->Option.isSome

  // A rally's review, already cut and analysed.
  let openReview = (review: challengeState) => {
    setChallenge(_ => Some(review))
    setResultMode(_ => LiveResult(Challenge))
    setStage(_ => Result)
  }

  let handleLiveAction = (action: liveAction) =>
    switch action {
    // Clip rally: the clip muxes in the background and drops into the history
    // strip; the UI stays live and can clip again as soon as it finishes.
    | RallyClip =>
      if !clipping {
        setClipping(_ => true)
        let run = async () => {
          switch sessionRef.current {
          | Some(session) =>
            switch await session.takeClip() {
            | Ok(clip) => {
                setClips(previous => pushClip(previous, clip))
                setNotice(_ => Some(ClipSaved))
              }
            | Error(_) => setNotice(_ => Some(ClipFailed))
            }
          | None => setNotice(_ => Some(ClipFailed))
          }
          setClipping(_ => false)
        }
        run()->ignore
      }
    // Check call: the rally in play, cut and analysed now (from its start) —
    // between rallies, the last one's review, already made; with neither, the
    // last seconds. The clip stays reviewable even when analysis fails.
    | Challenge =>
      switch (rallyInPlay, rallyReviews->Array.get(0)) {
      | (false, Some(review)) => openReview(review)
      | _ =>
        if !clipping {
          setClipping(_ => true)
          setResultMode(_ => LiveResult(Challenge))
          setStage(_ => Processing)
          let run = async () => {
            switch sessionRef.current {
            | Some(session) =>
              switch await session.challenge() {
              | Ok(result) => {
                  setChallenge(_ => Some(result))
                  setStage(_ => Result)
                }
              | Error(KioskHost.ChallengeClipFailed) => {
                  setNotice(_ => Some(ClipFailed))
                  setStage(_ => Active)
                }
              | Error(KioskHost.TestClipMissing(_)) => {
                  setNotice(_ => Some(TestClipMissing))
                  setStage(_ => Active)
                }
              | Error(KioskHost.ChallengeRefused(reason)) => {
                  setNotice(_ => Some(ChallengeRefused(reason)))
                  setStage(_ => Active)
                }
              }
            | None => {
                setNotice(_ => Some(ClipFailed))
                setStage(_ => Active)
              }
            }
            setClipping(_ => false)
          }
          run()->ignore
        }
      }
    }

  let handleReviewClip = (clip: clipState) => {
    setReviewClip(_ => Some(clip))
    setResultMode(_ => LiveResult(RallyClip))
    setStage(_ => Result)
  }

  // Clips deleted for good: from the library, on a host that keeps them; else
  // released (the session's files go).
  let discardClips = (gone: array<clipState>) =>
    switch host.library {
    | Some(library) => library.delete(gone)->ignore
    | None => gone->Array.forEach(host.release)
    }

  let handleDeleteClip = () => {
    switch reviewClip {
    | Some(clip) => {
        discardClips([clip])
        // Rally clips live in their own strip — remove from both, or a
        // deleted rally clip lingered in the list with a released URL.
        setClips(previous => previous->Array.filter(existing => existing.url != clip.url))
        setRallyClips(previous => previous->Array.filter(existing => existing.url != clip.url))
      }
    | None => ()
    }
    setReviewClip(_ => None)
    setStage(_ => Active)
  }

  // TODO(kiosk): run the selected analysis over the captured session.
  let handleFinishAnalysis = () => {
    setResultMode(_ => AnalysisResult(selectedAnalysisMode))
    setStage(_ => Processing)
  }

  let handleResultDone = () => {
    setReviewClip(_ => None)
    // The strip keeps its bounce reviews; a buffer Challenge (or a bounce that
    // left the strip while open) is done with.
    switch challenge {
    | Some(existing) if !(rallyReviews->Array.some(r => r.clip.url == existing.clip.url)) =>
      host.release(existing.clip)
    | _ => ()
    }
    setChallenge(_ => None)
    switch category {
    | Live => setStage(_ => Active)
    | Analysis => resetSession()
    }
  }

  // Ending a live session (from the review screen): its clips go with it — or,
  // on a host that keeps clips, stay in its library.
  let handleEndLive = () => {
    resetSession()
    setNotice(_ => Some(LiveEnded))
  }

  // Clips saved or exported (their URLs): ending the session asks while any is
  // not (on a host that doesn't keep clips).
  let markExported = (saved: array<clipState>) =>
    setExported(previous =>
      previous->Array.concat(saved->Array.map(clip => clip.url)->Array.filter(url => !(previous->Array.includes(url))))
    )

  // Clips deleted on the review screen: gone from the session (and the device).
  let removeClips = (gone: array<clipState>) => {
    let kept = (url: string) => !(gone->Array.some(clip => clip.url == url))
    setExported(previous => previous->Array.filter(kept))
    discardClips(gone)
    arrivalRef.current = arrivalRef.current->Array.filter(kept)
    setClips(previous => previous->Array.filter(existing => kept(existing.url)))
    setRallyClips(previous => previous->Array.filter(existing => kept(existing.url)))
  }

  // The session's clips in the order they were made.
  let sessionClips = {
    let all = clips->Array.concat(rallyClips)
    arrivalRef.current->Array.filterMap(url => all->Array.find(clip => clip.url == url))
  }

  let inSession = stage != Ready
  // The feed the UI renders itself (the browser's camera stream).
  let stream = switch preview {
  | Some(KioskHost.Video(cameraStream)) => Some(cameraStream)
  | Some(KioskHost.Native) | Some(KioskHost.NoFeed) | None => None
  }
  let activeTitle = category == Live ? t`Live rolling session` : analysisModeName(selectedAnalysisMode)
  // Clip needs a started session plus at least one closed GOP (~2s) to work.
  let clipEnabled =
    clippingReady && captureStatus->Option.mapOr(false, status => status.bufferedSeconds >= 2.)
  // A live game takes the whole screen (no kiosk header).
  let liveSession = inSession && category == Live
  let nativePreview = preview == Some(KioskHost.Native)
  // A Challenge or clip covering the live view (it reports its own status).
  let liveCover = liveSession && (stage == Result || reviewing)
  // An analysis capture locks to the viewport (the feed flexes to fill, the
  // controls hug the bottom); every other screen scrolls normally.
  let fullScreenSession = stage == Active && category == Analysis

  <KioskHostContext.Provider value=host>
  <KioskLock.Provider value=lock>
  <div
    className={cx([
      // font-sans: the website sets <html> monospace and restores sans in its
      // own layout, which the apps' bundle does not have.
      "w-full font-sans text-white",
      // Over a native preview the live view is see-through down to the feed.
      liveSession && nativePreview ? "bg-transparent" : "bg-kiosk-bg",
      fullScreenSession ? "flex h-dvh flex-col overflow-hidden" : "min-h-screen",
    ])}>
    {liveSession
      ? <LiveSession
          stage
          resultMode
          elapsed
          streamingEnabled
          stream
          reviewClip
          challenge
          calibOpen
          onCalibOpen={() => setCalibOpen(_ => true)}
          onCalibDone={() => {
            setCalibOpen(_ => false)
            // Confirmed or kept: the device's movement counts from here.
            sessionRef.current->Option.forEach(session => session.courtChecked())
          }}
          testMode
          rallyClips
          clipping
          bufferStatus=captureStatus
          clipEnabled
          autoRallies
          onAutoRallies=handleAutoRallies
          rallyReviews
          rallyNumber={review => rallyNumbers.current->Dict.get(review.clip.url)}
          ralliesEnded
          rallyInPlay
          onPickRally=openReview
          heat
          streamError
          onLiveAction=handleLiveAction
          onReviewClip=handleReviewClip
          onDeleteClip=handleDeleteClip
          sessionClips
          onRemoveClips=removeClips
          exported
          onExported=markExported
          onReviewing={open_ => setReviewing(_ => open_)}
          onEndLive=handleEndLive
          onResultDone=handleResultDone
          onOpenSettings=openSettings
          source=sessionSource
          videoEnded
          video=videoControls
          playback
          zoom=zoomControls
          frameSize
          nativePreview
          camera=liveCamera
          cameraBusy
          onCameraLens={id => selectCamera(Some(id))->ignore}
          onCameraMode=selectCameraMode
          onCameraZoom=selectCameraZoom
          onCameraLock=lockCamera
          onCameraFocusAt=focusCameraAt
        />
      : !inSession && startScreen == Basic
      ? switch (libraryOpen, host.library) {
        | (true, Some(library)) =>
          <ClipLibraryScreen library rules=autoRallies onBack={() => setLibraryOpen(_ => false)} />
        | _ =>
          <BasicStart
            key={settingsCloses->Int.toString}
            onStart=startCamera
            onStartVideo=startVideo
            onOpenSettings=openSettings
            autoRallies
            onToggleAutoRallies={() => handleAutoRallies({...autoRallies, on: !autoRallies.on})}
            onOpenLibrary={() => setLibraryOpen(_ => true)}
          />
        }
      : <>
          <header className="shrink-0 border-b border-kiosk-border bg-kiosk-surface">
            <div className="mx-auto flex min-h-20 max-w-[1500px] items-center justify-between px-4 sm:px-6 lg:px-8">
              <div className="flex items-center gap-3">
                <span className="flex h-14 w-14 items-center justify-center bg-kiosk-accent text-kiosk-bg">
                  <Lucide.Camera \"aria-hidden"="true" size=28 strokeWidth=2.4 />
                </span>
                <div>
                  <p className="text-lg font-extrabold tracking-tight">
                    {React.string("COURTSIDE")}
                    <span className="text-kiosk-accent"> {React.string(".AI")} </span>
                  </p>
                  <p className="text-xs text-kiosk-muted"> {t`Pickleball camera kiosk`} </p>
                </div>
              </div>
              <div className="flex items-center gap-2 sm:gap-3">
                <span
                  className="hidden min-h-14 items-center gap-2 border border-kiosk-border px-4 text-xs font-medium text-kiosk-muted sm:flex">
                  <Lucide.Wifi \"aria-hidden"="true" className="text-kiosk-accent" size=17 />
                  {t`Camera connected`}
                </span>
                <button
                  type_="button"
                  ariaLabel={Lingui.UtilString.t`Open kiosk settings`}
                  onClick={_ => openSettings()}
                  className="flex h-14 w-14 items-center justify-center rounded-full border-2 border-kiosk-border bg-kiosk-raised text-kiosk-muted transition-[background-color,color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-border active:text-white">
                  <Lucide.Settings \"aria-hidden"="true" size=24 />
                </button>
              </div>
            </div>
          </header>
          <main
            className={cx([
              "mx-auto w-full max-w-[1500px] px-4 sm:px-6 lg:px-8",
              fullScreenSession ? "flex min-h-0 flex-1 flex-col py-4" : "py-6 lg:py-8",
            ])}>
            {inSession
              ? <>
                  <button
                    type_="button"
                    onClick={_ => resetSession()}
                    className={cx([
                      "flex min-h-16 shrink-0 items-center gap-3 rounded-full border-2 border-kiosk-border bg-kiosk-surface px-6 font-bold text-kiosk-muted transition-[background-color,color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-raised active:text-white",
                      fullScreenSession ? "mb-4 self-start" : "mb-5",
                    ])}>
                    <Lucide.ArrowLeft \"aria-hidden"="true" size=23 />
                    {t`Back to modes`}
                  </button>
                  <SessionWorkspace
                    analysisMode=selectedAnalysisMode
                    stage
                    elapsed
                    stream
                    onFinishAnalysis=handleFinishAnalysis
                    onResultDone=handleResultDone
                  />
                </>
              : <div className="grid gap-8 lg:grid-cols-[minmax(0,0.9fr)_minmax(520px,1.1fr)] lg:gap-12">
                  <section className="flex flex-col justify-center lg:pr-4">
                    <div className="flex items-baseline justify-between gap-4">
                      <h1 className="text-2xl font-extrabold tracking-tight sm:text-3xl">
                        {category == Live ? t`Live session` : t`Analysis setup`}
                      </h1>
                      <p className="shrink-0 font-mono text-xs font-semibold text-kiosk-accent">
                        {React.string("COURT 04 · READY")}
                      </p>
                    </div>
                    <p className="mt-2 text-sm text-kiosk-muted">
                      {category == Live
                        ? t`Rolling capture with optional YouTube streaming.`
                        : t`Select a mode, then start capture.`}
                    </p>
                    <div className="mt-5 border-2 border-kiosk-border bg-kiosk-surface p-4 sm:p-6">
                      <p className="font-mono text-sm font-semibold text-kiosk-muted">
                        {category == Live ? t`SESSION SETUP` : t`SELECTED ANALYSIS`}
                      </p>
                      <h2 className="mt-2 text-2xl font-extrabold"> activeTitle </h2>
                      {category == Live
                        ? <div className="mt-6">
                            <AutoRalliesSwitch
                              rules=autoRallies
                              onToggle={() => handleAutoRallies({...autoRallies, on: !autoRallies.on})}
                            />
                          </div>
                        : React.null}
                      {category == Live
                        ? // TODO(kiosk): actually start a YouTube stream when enabled.
                          <button
                            type_="button"
                            role="switch"
                            ariaChecked={streamingEnabled ? #"true" : #"false"}
                            onClick={_ => setStreamingEnabled(enabled => !enabled)}
                            className={cx([
                              "mt-6 flex min-h-24 w-full items-center justify-between gap-4 rounded-2xl border-2 p-4 text-left transition-[background-color,border-color,transform] duration-150 ease-out active:translate-y-1",
                              streamingEnabled
                                ? "border-red-400 bg-red-500 text-white"
                                : "border-kiosk-border bg-kiosk-raised text-white",
                            ])}>
                            <span className="flex min-w-0 items-center gap-4">
                              <span
                                className={cx([
                                  "flex h-14 w-14 shrink-0 items-center justify-center border-2",
                                  streamingEnabled ? "border-white/50" : "border-kiosk-border text-kiosk-muted",
                                ])}>
                                <Lucide.Radio \"aria-hidden"="true" size=25 />
                              </span>
                              <span>
                                <span className="block text-lg font-extrabold"> {t`Stream on YouTube`} </span>
                                <span
                                  className={cx([
                                    "mt-1 block text-sm",
                                    streamingEnabled ? "text-white/75" : "text-kiosk-muted",
                                  ])}>
                                  {t`Show a viewer QR code during the session`}
                                </span>
                              </span>
                            </span>
                            <span
                              className={cx([
                                "shrink-0 border-2 px-4 py-2 font-mono text-sm font-bold",
                                streamingEnabled
                                  ? "border-white bg-white text-red-600"
                                  : "border-kiosk-muted text-kiosk-muted",
                              ])}>
                              {streamingEnabled ? t`ON` : t`OFF`}
                            </span>
                          </button>
                        : React.null}
                      <button
                        type_="button"
                        onClick={_ => startCamera()->ignore}
                        className="mt-4 flex min-h-24 w-full items-center justify-center gap-4 rounded-2xl border-2 border-kiosk-accent bg-kiosk-accent px-6 text-xl font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-accentDark">
                        <Lucide.Play \"aria-hidden"="true" className="fill-current" size=27 />
                        {category == Live ? t`Start live session` : t`Start analysis`}
                      </button>
                      {switch (category, host.pickVideo) {
                      | (Live, Some(pick)) =>
                        <button
                          type_="button"
                          onClick={_ => {
                            let run = async () =>
                              switch await pick() {
                              | Some(video) => await startVideo(video)
                              | None => ()
                              }
                            run()->ignore
                          }}
                          className="mt-3 flex min-h-16 w-full items-center justify-center gap-3 rounded-2xl border-2 border-kiosk-border bg-kiosk-raised px-6 text-lg font-bold text-white transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-border">
                          <Lucide.Images \"aria-hidden"="true" size=22 />
                          {t`Play a saved video`}
                        </button>
                      | _ => React.null
                      }}
                      <div className="mt-4 flex items-center gap-2 text-sm text-kiosk-muted">
                        <Lucide.CheckCircle2 \"aria-hidden"="true" className="text-kiosk-accent" size=17 />
                        {t`Camera framing and connection look good`}
                      </div>
                    </div>
                  </section>
                  <section className="border-2 border-kiosk-border bg-kiosk-surface/50 p-4 sm:p-6">
                    <div
                      className="grid grid-cols-2 gap-1.5 rounded-2xl border-2 border-kiosk-border bg-kiosk-raised p-1.5"
                      role="tablist"
                      ariaLabel="Session category">
                      {[(Live, t`Live game`), (Analysis, t`Analysis`)]
                      ->Array.map(((tab, label)) =>
                        <button
                          key={tab == Live ? "live" : "analysis"}
                          type_="button"
                          role="tab"
                          ariaSelected={category == tab}
                          onClick={_ => setCategory(_ => tab)}
                          className={cx([
                            "min-h-20 whitespace-nowrap rounded-xl px-4 text-lg font-extrabold transition-[background-color,color,transform] duration-150 ease-out active:translate-y-1",
                            category == tab
                              ? "bg-white text-kiosk-bg"
                              : "text-kiosk-muted active:bg-kiosk-border active:text-white",
                          ])}>
                          label
                        </button>
                      )
                      ->React.array}
                    </div>
                    {category == Live
                      ? <div className="mt-6">
                          <h2 className="text-xl font-bold"> {t`Available while playing`} </h2>
                          <p className="mt-1 text-sm text-kiosk-muted">
                            {t`No action selection is needed before starting.`}
                          </p>
                          <div className="mt-5 overflow-hidden border-2 border-kiosk-border bg-kiosk-surface">
                            {[RallyClip, Challenge]
                            ->Array.mapWithIndex((action, index) => {
                              let icon = switch action {
                              | RallyClip => <Lucide.Scissors \"aria-hidden"="true" size=28 />
                              | Challenge => <Lucide.ScanLine \"aria-hidden"="true" size=28 />
                              }
                              <div
                                key={liveActionKey(action)}
                                className={cx([
                                  "flex min-h-28 items-center gap-5 p-5",
                                  index > 0 ? "border-t-2 border-kiosk-border" : "",
                                ])}>
                                <span
                                  className="flex h-16 w-16 shrink-0 items-center justify-center border-2 border-kiosk-border bg-kiosk-raised text-kiosk-accent">
                                  icon
                                </span>
                                <div>
                                  <h3 className="text-lg font-extrabold text-white"> {liveActionName(action)} </h3>
                                  <p className="mt-1 text-sm leading-5 text-kiosk-muted">
                                    {liveActionDescription(action)}
                                  </p>
                                </div>
                              </div>
                            })
                            ->React.array}
                          </div>
                          <div
                            className="mt-4 flex min-h-20 items-center gap-4 border-l-4 border-kiosk-accent bg-kiosk-accent/10 p-4 text-sm text-kiosk-muted">
                            <Lucide.History \"aria-hidden"="true" className="shrink-0 text-kiosk-accent" size=24 />
                            <p> {t`The camera continuously keeps recent play ready for either action.`} </p>
                          </div>
                        </div>
                      : <div className="mt-6">
                          <h2 className="text-xl font-bold"> {t`Analysis modes`} </h2>
                          <p className="mt-1 text-sm text-kiosk-muted"> {t`Select one before starting the camera.`} </p>
                          <div className="mt-4 grid gap-3">
                            {[DropShot, ServeSpeed]
                            ->Array.map(mode =>
                              <ModeCard
                                key={analysisModeKey(mode)}
                                mode
                                selected={selectedAnalysisMode == mode}
                                onSelect={mode => setSelectedAnalysisMode(_ => mode)}
                              />
                            )
                            ->React.array}
                          </div>
                        </div>}
                  </section>
                </div>}
          </main>
        </>}
    {settingsOpen
      ? <SettingsPanel
          felicaStatus
          onConnectFelica=connectFelica
          onDisconnectFelica=disconnectFelica
          testMode
          onToggleTestMode={() => {
            let next = !testMode
            setTestMode(_ => next)
            setStoredItem(testModeStorageKey, next ? "1" : "0")
          }}
          cameras
          selectedCameraId
          onSelect={deviceId => selectCamera(deviceId)->ignore}
          captureMode
          onSelectMode=selectCaptureMode
          autoRallies
          onAutoRallies=handleAutoRallies
          kitchen
          onKitchen=handleKitchen
          liveCamera
          cameraMode
          cameraBusy
          onCameraMode=selectCameraMode
          onCameraZoom=selectCameraZoom
          onCameraLock=lockCamera
          consent
          onConsent={answered => setConsent(_ => Some(answered))}
          onClose={() => {
            setSettingsOpen(_ => false)
            setSettingsCloses(n => n + 1)
          }}
        />
      : React.null}
    {switch felicaScan {
    | Some(scan) => <FelicaCardModal scan onClose={() => setFelicaScan(_ => None)} />
    | None => React.null
    }}
    {switch notice {
    | Some(notice) if !liveCover =>
      <div
        role="status"
        className={cx([
          "pointer-events-none fixed left-1/2 z-[60] flex min-h-16 -translate-x-1/2 items-center gap-3 whitespace-nowrap rounded-full border-2 border-kiosk-accent bg-kiosk-raised px-6 font-bold text-white",
          // Below the live HUD, clear of the control bar.
          liveSession ? "top-14" : "bottom-5",
        ])}>
        <Lucide.CheckCircle2 \"aria-hidden"="true" className="text-kiosk-accent" size=22 />
        {switch notice {
        | ClipSaved =>
          switch sessionSource {
          | Camera(_) => t`Clip saved · live capture continues`
          | SavedVideo(_) => t`Clip saved`
          }
        | HotRallyKept => t`Hot rally kept`
        | LiveEnded => t`Live session ended`
        | CameraError => t`Camera unavailable — check permissions and try again`
        | VideoUnreadable(reason) => t`This video can't be played: ${reason}`
        | ChallengeRefused(reason) => React.string(reason)
        | ClipFailed => t`Could not create the clip — the buffer keeps recording`
        | CameraControlFailed(reason) => t`The camera did not take that: ${reason}`
        | CameraMoved => t`The camera moved — check the court's points`
        | TestClipMissing =>
          t`Test clip not found — put test_challenge.mov in the tails folder (and restart nothing; it is picked up live)`
        }}
      </div>
    | Some(_) | None => React.null
    }}
  </div>
    {switch (host.privacy, consent) {
    | (Some(privacy), Some(Unasked)) =>
      <ConsentScreen privacy onAnswered={answered => setConsent(_ => Some(answered))} />
    // Asking the host (a moment): nothing shows through before the answer.
    | (Some(_), None) => <div className="fixed inset-0 z-[80] bg-kiosk-bg" />
    | _ => React.null
    }}
    {switch (pinFor, host.kiosk) {
    | (Some(action), Some(kiosk)) =>
      <PinPad
        title={Lingui.UtilString.t`Operator PIN`}
        detail={Lingui.UtilString.t`Kiosk mode is on.`}
        onSubmit={async pin =>
          if await kiosk.unlock(pin) {
            setPinFor(_ => None)
            action()
            true
          } else {
            false
          }}
        onCancel={() => setPinFor(_ => None)}
      />
    | _ => React.null
    }}
  </KioskLock.Provider>
  </KioskHostContext.Provider>
}
