// The apps' kiosk host (KioskHost; tails apps/HOST.md): the Tauri 2 shells
// on iOS and Android, where the session runs in the native engine
// (tails apps/kiosk, `tauri-plugin-kiosk`: camera or saved video, encoder
// ring, on-device detector, tracker client) and this page only renders. Every
// call is a `plugin:kiosk|<command>` invoke answered by the native side; a
// session's events arrive on the Channel passed to `start_session`, and its
// picture is a native layer under the see-through page (preview `Native`).
// Court setup works on a still the engine captures (the page cannot read the
// native preview); its solves run where Settings → Tracking says — the cloud
// tracker or the same Rust solve in-process.
//
open KioskHost

@module("@tauri-apps/api/core") external invoke: (string, 'args) => promise<'reply> = "invoke"
// A file path as a URL the page's <video> can play (the asset protocol).
@module("@tauri-apps/api/core") external convertFileSrc: string => string = "convertFileSrc"

type channel<'message>
@module("@tauri-apps/api/core") @new external makeChannel: unit => channel<'message> = "Channel"
@set external onMessage: (channel<'message>, 'message => unit) => unit = "onmessage"

// A native `invoke.reject(message)` rejects with the bare message string.
let errorText: exn => string = %raw(`(e) => {
  const v = e && e.RE_EXN_ID ? e._1 : e;
  return typeof v === "string" ? v : (v && v.message) || String(v);
}`)

let call = async (command: string, args: 'args): result<'reply, string> =>
  try {
    Ok(await invoke("plugin:kiosk|" ++ command, args))
  } catch {
  | e => Error(errorText(e))
  }

// ── Health and the tracker ──────────────────────────────────────────────────

type healthReply = {
  ok: bool,
  version?: string,
  devAttest?: bool,
  courtChecked?: bool,
  courtWidth?: int,
  courtHeight?: int,
  core?: string, // the engine's Rust core (tails native/perspective-ffi core_version)
  protocol?: int, // the tracker protocol it speaks (apps/PROTOCOL.md)
}

// The tracker protocol this page's bodies are (tails apps/PROTOCOL.md, "v1").
let trackerProtocol = 1

let health = async (): health =>
  switch await call("health", Object.make()) {
  | Ok(reply: healthReply) => {
      service: switch reply.protocol {
      | Some(spoken) if spoken != trackerProtocol =>
        Error(
          `The app's engine speaks tracker protocol ${spoken->Int.toString}, this page ${trackerProtocol->Int.toString} — update the app (core ${reply.core->Option.getOr("?")}).`,
        )
      | _ => Ok({version: reply.version, devAttest: reply.devAttest->Option.getOr(false)})
      },
      court: switch (reply.courtChecked, reply.courtWidth, reply.courtHeight) {
      | (Some(true), Some(width), Some(height)) => CourtOnFile({width, height})
      | (Some(true), _, _) => NoCourt
      | _ => CourtUnknown
      },
    }
  | Error(message) => {service: Error(message), court: CourtUnknown}
  }

let tracker: trackerSettings = {
  get: () => call("tracker_settings", Object.make()),
  set: serverUrl => call("set_tracker_settings", {"serverUrl": serverUrl}),
}

// ── Clips ───────────────────────────────────────────────────────────────────

// A clip as the engine reports it (plugin EngineEvents.swift ClipPayload).
type clipPayload = {
  id: string,
  kind: string,
  path: string,
  // Where to play it: the engine's clip server (loopback HTTP), which the media
  // engine streams far faster than the asset protocol; absent until it listens.
  url?: string,
  poster?: string, // its still for the clip lists, from the same server
  duration: float,
  frameTimes: array<float>,
  capturedAt: string,
  heat?: float, // a rally clip's heat
  trails?: bool, // the engine can draw the ball's trail over it
  startedAt?: float,
  createdAt?: float,
}

// The engine's clip id for each clip URL the page holds, to release it by.
let clipIds: Dict.t<string> = Dict.make()

let clipOf = (payload: clipPayload, ~view, ~frameTimes=payload.frameTimes): clip => {
  let url = payload.url->Option.getOr(convertFileSrc(payload.path))
  clipIds->Dict.set(url, payload.id)
  {
    url,
    view,
    durationSeconds: payload.duration,
    hasAudio: false,
    capturedAt: payload.capturedAt,
    frameTimes,
    debug: None,
    heat: ?payload.heat,
    trails: ?payload.trails,
    startedAt: ?payload.startedAt,
    createdAt: ?payload.createdAt,
    poster: ?payload.poster,
  }
}

let release = (clip: clip) =>
  switch clipIds->Dict.get(clip.url) {
  | Some(id) => {
      clipIds->Dict.delete(clip.url)
      call("release_clip", {"id": id})->ignore
    }
  | None => ()
  }

// The system share sheet (no gesture rule to honour: the engine presents it)
// takes the clip's export: see deviceExport.
type shareReply = {shared: bool}
let prepareShare = async (_: clip): option<unit => promise<bool>> => None

// Clips joined into one video by the engine — of any session: it keeps them in
// its library until deleted. The joined video is the export's alone (the page
// releases it, and the engine deletes it then).
let joinClips = async (clips: array<clip>): result<clip, string> => {
  let ids = clips->Array.filterMap(clip => clipIds->Dict.get(clip.url))
  switch clips->Array.get(0) {
  | None => Error(Lingui.UtilString.t`No rallies to join yet.`)
  | Some(_) if ids->Array.length < clips->Array.length =>
    Error(Lingui.UtilString.t`This clip is no longer available.`)
  | Some(first) =>
    switch await call("join_clips", {"ids": ids}) {
    | Ok(payload) => Ok(clipOf(payload, ~view=first.view))
    | Error(message) => Error(message)
    }
  }
}

// The clips the engine keeps beyond their sessions (plugin LibraryPayload). A
// kept clip's camera view is no longer at hand: its court is the device's.
type keptPayload = {
  clip: clipPayload,
  session: string,
  bytes: float,
  exported: bool,
  shared: bool,
  labeler?: string,
}
type libraryPayload = {clips: array<keptPayload>, bytes: float, labelerError?: string}
type contributorPayload = {device: Nullable.t<string>, clips: Nullable.t<bool>}

// Why clips asked for are not reaching the labeler, as the engine last said.
let labelerProblem = ref(None)

let library: library = {
  list: async () =>
    switch await call("library_clips", Object.make()) {
    | Ok(reply: libraryPayload) =>
      labelerProblem := reply.labelerError
      (
        reply.clips->Array.map((kept): KioskHost.keptClip => {
          clip: clipOf(kept.clip, ~view=KioskCourt.DeviceView("")),
          session: kept.session,
          bytes: kept.bytes,
          exported: kept.exported,
          shared: kept.shared,
          labeler: switch kept.labeler {
          | Some("queued") => Queued
          | Some("sending") => Sending
          | Some("sent") => Sent
          | _ => NotSent
          },
        }),
        reply.bytes,
      )
    | Error(_) => ([], 0.)
    },
  labeler: Some({
    who: async () =>
      switch await call("contributor", Object.make()) {
      | Ok(reply: contributorPayload) =>
        ({device: reply.device->Nullable.toOption, clips: reply.clips->Nullable.toOption}: KioskHost.contributor)
      | Error(_) => ({device: None, clips: None}: KioskHost.contributor)
      },
    send: async clips =>
      switch await call("contribute_clips", {"ids": clips->Array.filterMap(clip => clipIds->Dict.get(clip.url))}) {
      | Ok(reply: libraryPayload) => labelerProblem := reply.labelerError
      | Error(message) => labelerProblem := Some(message)
      },
    problem: () => labelerProblem.contents,
  }),
  delete: async clips => {
    let ids = clips->Array.filterMap(clip => clipIds->Dict.get(clip.url))
    clips->Array.forEach(clip => clipIds->Dict.delete(clip.url))
    switch await call("delete_clips", {"ids": ids}) {
    | Ok(()) | Error(_) => ()
    }
  },
}

// Kiosk mode and QR downloads (plugin KioskModePayload, ClipLinkPayload).
type kioskPayload = {on: bool, guidedAccess: bool, clips: Nullable.t<bool>}
let kioskOf = (payload: kioskPayload): kioskState => {
  on: payload.on,
  guidedAccess: payload.guidedAccess,
  clips: payload.clips->Nullable.toOption,
}
type linkPayload = {
  state: string,
  page?: string,
  expiresAt?: float,
  phase?: string,
  progress?: float,
  error?: string,
}
type pinReply = {ok: bool}

let kiosk: kiosk = {
  state: async () =>
    switch await call("kiosk_mode", Object.make()) {
    | Ok(reply) => kioskOf(reply)
    | Error(_) => {on: false, guidedAccess: false, clips: None}
    },
  set: async (~on, ~pin) =>
    switch await call("set_kiosk_mode", {"on": on, "pin": pin}) {
    | Ok(reply) => Ok(kioskOf(reply))
    | Error(message) => Error(message)
    },
  unlock: async pin =>
    switch await call("check_kiosk_pin", {"pin": pin}) {
    | Ok(reply: pinReply) => reply.ok
    | Error(_) => false
    },
  link: async clip =>
    switch clipIds->Dict.get(clip.url) {
    | None => NotShared
    | Some(id) =>
      switch await call("clip_link", {"id": id}) {
      | Ok(reply: linkPayload) =>
        switch (reply.state, reply.page, reply.expiresAt) {
        | ("shared", Some(page), Some(expiresAt)) => Shared({page, expiresAt})
        | ("uploading", _, _) =>
          Uploading({rendering: reply.phase == Some("rendering"), progress: reply.progress->Option.getOr(0.)})
        | ("waiting", _, _) => Waiting({error: reply.error})
        | _ => NotShared
        }
      | Error(message) => Waiting({error: Some(message)})
      }
    },
}

// ── Processing a saved video ──────────────────────────────────────────────────

// How far the run has got (plugin ProcessStageEvent).
type processStageEvent = {stage: string, done: float}

// A processed video as the engine gives it (plugin ProcessedPayload); heat steps as [t, heat].
type rallyPayload = {start: float, end: float, heat: float, keep: videoSpan}
type processedPayload = {
  name: string,
  uri: string,
  url?: string,
  width: int,
  height: int,
  duration: float,
  rallies: array<rallyPayload>,
  heat: array<array<float>>,
  recording: bool,
}
let processedOf = (p: processedPayload): processedVideo => {
  name: p.name,
  uri: p.uri,
  url: p.url,
  width: p.width,
  height: p.height,
  duration: p.duration,
  rallies: p.rallies->Array.map((r): videoRally => {start: r.start, end: r.end, heat: r.heat, keep: (r.keep.start, r.keep.end)}),
  heat: p.heat->Array.filterMap(step =>
    switch step {
    | [t, heat] => Some((t, heat))
    | _ => None
    }
  ),
  recording: p.recording,
}

let videoProcess: videoProcess = {
  run: async (~onStage) => {
    let progress = makeChannel()
    progress->onMessage((event: processStageEvent) =>
      onStage(event.stage == "tracking" ? Tracking : Detecting({done: event.done}))
    )
    switch await call("process_video", {"progress": progress}) {
    | Ok(payload) => Ok(processedOf(payload))
    | Error(message) => Error(message)
    }
  },
  cancel: () => call("cancel_process", Object.make())->ignore,
  reopen: async uri =>
    switch await call("open_processed", {"uri": uri}) {
    | Ok(payload) => Ok(processedOf(payload))
    | Error(message) => Error(message)
    },
  trail: async span =>
    switch await call("editor_trail", {"start": span.start, "end": span.end}) {
    | Ok(analysis: Tails.challengeAnalysis) => Some(analysis)
    | Error(_) => None
    },
  slice: async spans =>
    switch await call("slice_video", {"spans": spans}) {
    | Ok(payload: clipPayload) => Ok(clipOf(payload, ~view=KioskCourt.DeviceView("")))
    | Error(message) => Error(message)
    },
  close: () => call("close_editor", Object.make())->ignore,
}

// ── Privacy and the app around the page ─────────────────────────────────────

// The engine's answer on label data leaving the device (plugin DataConsentPayload).
type consentReply = {consent: string}
let consentOf = (reply: consentReply): dataConsent =>
  switch reply.consent {
  | "granted" => Granted
  | "declined" => Declined
  | _ => Unasked
  }

let privacy: privacy = {
  consent: async () =>
    switch await call("data_consent", Object.make()) {
    | Ok(reply) => consentOf(reply)
    | Error(_) => Unasked
    },
  setConsent: async allow =>
    switch await call("set_data_consent", {"on": allow}) {
    | Ok(reply) => Ok(consentOf(reply))
    | Error(message) => Error(message)
    },
}

// The bundle's version and build, and the device's languages (plugin
// AppInfoPayload, the shape of appInfo).
let app: app = {
  info: async () =>
    switch await call("app_info", Object.make()) {
    | Ok(reply: appInfo) => Some(reply)
    | Error(_) => None
    },
  openUrl: url => call("open_url", {"url": url})->ignore,
}

@val @scope("navigator") external navigatorLanguages: array<string> = "languages"

// The device's languages, most preferred first: the engine's (the app's own
// language setting first), then the web view's.
@genType
let languages = async () => {
  let own = switch await app.info() {
  | Some({languages}) => languages
  | None => []
  }
  own->Array.concat(navigatorLanguages)
}

@module("./kioskLanguage") external activate: string => promise<unit> = "activate"

// The page's language: the choice kept on the device (KioskLocale), the page
// re-rendered in it at once (kioskLanguage.activate).
let language: language = {
  choice: KioskLocale.chosen,
  automatic: async () => KioskLocale.pick(await languages()),
  choose: async choice => {
    KioskLocale.keep(choice)
    await activate(KioskLocale.resolve(choice, await languages()))
  },
}

// The engine's render progress (plugin ProgressEvent).
type progressEvent = {fraction: float}

// A clip's export rendered by the engine (the mark; the trail if asked), then
// saved to the photo library (the app asks for add-only access once) or shared.
let exportCall = async (command, clip: clip, ~trails, ~vertical, ~onProgress) =>
  switch clipIds->Dict.get(clip.url) {
  | None => Error(Lingui.UtilString.t`This clip is no longer available.`)
  | Some(id) => {
      let progress = makeChannel()
      progress->onMessage((event: progressEvent) => onProgress(event.fraction))
      await call(command, {"id": id, "trails": trails, "vertical": vertical, "progress": progress})
    }
  }

let deviceExport: deviceExport = {
  save: async (clip, ~trails, ~vertical, ~onProgress) =>
    await exportCall("save_clip", clip, ~trails, ~vertical, ~onProgress),
  share: async (clip, ~trails, ~vertical, ~onProgress) =>
    switch await exportCall("share_clip", clip, ~trails, ~vertical, ~onProgress) {
    | Ok(reply: shareReply) => Ok(reply.shared)
    | Error(message) => Error(message)
    },
}

// ── A session ───────────────────────────────────────────────────────────────

// The engine's Challenge answer: the clip (when one was cut) and the analysis,
// or why there is none (plugin ChallengePayload); a bounce review's also names
// the called bounce.
type challengePayload = {
  clip?: clipPayload,
  analysis?: Tails.challengeAnalysis,
  error?: string,
  focus?: int,
}

// The camera as the engine reports it (plugin CameraPayload): the lens running,
// its mode, zoom and lock, the court view key, and what it can be set to.
type zoomRange = {min: float, max: float, stops?: array<float>}
type controlsPayload = {lenses: array<lens>, modes: array<cameraMode>, zoom?: zoomRange, lock: bool}
type cameraPayload = {
  lens: string,
  width: int,
  height: int,
  fps: int,
  zoom: float,
  locked: bool,
  view: string,
  courtOnFile: bool,
  // A USB camera, which stays put when the device moves (its court is kept).
  fixed: bool,
  cooled?: bool,
  controls: controlsPayload,
}

let cameraOf = (p: cameraPayload): (camera, cameraControls) => (
  {
    lens: p.lens,
    mode: {width: p.width, height: p.height, fps: p.fps},
    zoom: p.zoom,
    locked: p.locked,
    view: p.fixed ? KioskCourt.CameraView(p.view) : KioskCourt.DeviceView(p.view),
    courtOnFile: p.courtOnFile,
    cooled: ?p.cooled,
  },
  {
    lenses: p.controls.lenses,
    modes: p.controls.modes,
    zoom: p.controls.zoom->Option.map(r => (r.min, r.max)),
    zoomStops: p.controls.zoom->Option.flatMap(r => r.stops)->Option.getOr([]),
    lock: p.controls.lock,
  },
)

// A camera choice as the engine takes it (absent fields: its defaults).
let choiceArgs = (c: cameraChoice) => {
  "lens": c.lens->Nullable.fromOption,
  "width": c.mode->Option.map(m => m.width)->Nullable.fromOption,
  "height": c.mode->Option.map(m => m.height)->Nullable.fromOption,
  "fps": c.mode->Option.map(m => m.fps)->Nullable.fromOption,
  "zoom": c.zoom,
}

// One engine event (plugin EngineEvents.swift), told apart by `kind`.
type engineEvent = {
  kind: string,
  buffered?: float,
  target?: float,
  bytes?: int,
  failed?: bool,
  ready?: bool,
  reply?: Tails.streamReply,
  message?: string,
  clip?: clipPayload,
  review?: challengePayload,
  camera?: cameraPayload,
  position?: float,
  duration?: float,
  playing?: bool,
  width?: int,
  height?: int,
  points?: array<trackedPoint>,
  ids?: array<string>,
}

// A Challenge or a bounce review from the engine's answer.
let challengeOf = (answer: challengePayload, ~view): result<challenge, challengeError> =>
  switch (answer.clip, answer.analysis) {
  // The overlay is timed by the analysis's own frame times (the stream's
  // answer), as the native player does.
  | (Some(payload), Some(a)) =>
    Ok({
      clip: clipOf(payload, ~view, ~frameTimes=a.frameTimes),
      bounces: a.bounces,
      paths: a.paths,
      kitchen: a.kitchen->Option.getOr([]),
      frameW: a.width,
      frameH: a.height,
      fps: a.fps,
      // What the analysis could not cover (the engine's note), said over it.
      error: answer.error,
      focus: answer.focus,
    })
  | (Some(payload), None) =>
    Ok({
      clip: clipOf(payload, ~view, ~frameTimes=[]),
      bounces: [],
      paths: [],
      kitchen: [],
      frameW: 1920,
      frameH: 1080,
      fps: 30.,
      error: answer.error,
      focus: None,
    })
  | (None, _) => Error(ChallengeRefused(answer.error->Option.getOr("no clip")))
  }

let start = async (options: startOptions): result<session, startError> => {
  let events = options.events
  let view = courtView(options.source)
  let channel = makeChannel()
  channel->onMessage((event: engineEvent) =>
    switch event.kind {
    | "status" =>
      events.onStatus(
        event.failed == Some(true)
          ? None
          : Some({
              bufferedSeconds: event.buffered->Option.getOr(0.),
              targetSeconds: event.target->Option.getOr(20.),
              totalBytes: event.bytes->Option.getOr(0),
              droppedFrames: 0,
            }),
      )
    | "clippingReady" => events.onClippingReady(event.ready->Option.getOr(false))
    | "heat" => events.onHeat(event.reply)
    | "streamError" => events.onStreamError(event.message)
    | "rallyClip" => event.clip->Option.forEach(payload => events.onRallyClip(clipOf(payload, ~view)))
    | "clipsGone" => {
        let gone = event.ids->Option.getOr([])
        let urls =
          clipIds
          ->Dict.toArray
          ->Array.filterMap(((url, id)) => gone->Array.includes(id) ? Some(url) : None)
        urls->Array.forEach(url => clipIds->Dict.delete(url))
        events.onClipsGone->Option.forEach(onGone => onGone(urls))
      }
    | "rallyReview" =>
      switch event.review->Option.map(review => challengeOf(review, ~view)) {
      | Some(Ok(review)) => events.onRallyReview(review)
      | _ => ()
      }
    | "camera" =>
      event.camera->Option.forEach(payload => {
        let (camera, controls) = cameraOf(payload)
        events.onCamera(camera, controls)
      })
    | "cameraMoved" => events.onCameraMoved(event.points->Option.getOr([]))
    | "videoEnded" => events.onVideoEnded()
    | "frame" =>
      switch (event.width, event.height) {
      | (Some(width), Some(height)) => events.onFrame(width, height)
      | _ => ()
      }
    | "playback" =>
      events.onPlayback({
        position: event.position->Option.getOr(0.),
        duration: event.duration->Option.getOr(0.),
        playing: event.playing->Option.getOr(false),
      })
    | _ => ()
    }
  )
  let (source, camera) = switch options.source {
  | Camera(choice) => ({"kind": "camera", "uri": Nullable.null, "held": false}, choiceArgs(choice))
  | SavedVideo({uri}) =>
    (
      {"kind": "video", "uri": Nullable.make(uri), "held": options.held->Option.getOr(false)},
      choiceArgs(defaultCamera),
    )
  }
  let session = {
    setCamera: async choice =>
      switch await call("set_camera", {"camera": choiceArgs(choice)}) {
      | Ok() => Ok()
      | Error(_) => Error(CameraUnavailable)
      },
    lockFocus: async on => await call("lock_focus", {"on": on}),
    focusAt: async (x, y) => await call("focus_at", {"x": x, "y": y}),
    courtChecked: () => call("court_checked", Object.make())->ignore,
    setAutoRallies: rules =>
      call(
        "set_auto_rallies",
        {
          "on": rules.on,
          "level": switch rules.level {
          | EveryRally => "every"
          | HotRallies => "hot"
          },
          "minHeat": rules.minHeat,
        },
      )->ignore,
    setKitchen: on => call("set_kitchen", {"on": on})->ignore,
    setSound: on => call("set_sound", {"on": on})->ignore,
    takeClip: async () =>
      switch await call("take_clip", Object.make()) {
      | Ok(payload) => Ok(clipOf(payload, ~view))
      | Error("Nothing buffered yet") => Error(NothingBuffered)
      | Error(message) => Error(ClipFailed(message))
      },
    challenge: async () =>
      switch await call("challenge", Object.make()) {
      | Ok(answer: challengePayload) => challengeOf(answer, ~view)
      | Error(message) => Error(ChallengeRefused(message))
      },
    video: switch options.source {
    | SavedVideo(_) =>
      Some({
        play: () => call("video_play", Object.make())->ignore,
        pause: () => call("video_pause", Object.make())->ignore,
        seek: t => call("video_seek", {"t": t})->ignore,
        step: frames => call("video_step", {"frames": frames})->ignore,
        setRate: Some(rate => call("video_rate", {"rate": rate})->ignore),
      })
    | Camera(_) => None
    },
    zoom: Some({
      preview: part => call("zoom_preview", {"part": part->Nullable.fromOption})->ignore,
      set: part => call("zoom_set", {"part": part->Nullable.fromOption})->ignore,
    }),
    picture: on => call("show_picture", {"on": on})->ignore,
    dim: on => call("dim_recorder", {"on": on})->ignore,
    lensZoom: ?switch options.source {
    | Camera(_) =>
      Some({
        zoom: async zoom =>
          switch await call("camera_zoom", {"zoom": zoom}) {
          | Ok(now: Nullable.t<cameraZoom>) => now->Nullable.toOption
          | Error(_) => None
          },
        reframe: () => call("reframe", Object.make())->ignore,
      })
    | SavedVideo(_) => None
    },
    stop: () => call("stop_session", Object.make())->ignore,
  }
  switch await call("start_session", {"source": source, "camera": camera, "events": channel}) {
  | Ok() => {
      events.onPreview(Native)
      Ok(session)
    }
  | Error(message) =>
    switch options.source {
    | SavedVideo(_) => Error(VideoUnreadable(message))
    | Camera(_) => Error(CameraUnavailable)
    }
  }
}

// ── Record mode ─────────────────────────────────────────────────────────────

// A recording as the engine gives it (plugin RecordingPayload).
type recordingPayload = {
  name: string,
  uri: string,
  duration: float,
  bytes: float,
  recordedAt: float,
  poster?: string,
  processed: bool,
}
let recordingOf = (r: recordingPayload): recording => {
  name: r.name,
  uri: r.uri,
  duration: r.duration,
  bytes: r.bytes,
  recordedAt: r.recordedAt,
  poster: r.poster,
  processed: r.processed,
}
// What the engine says on record mode's Channel (plugin RecordingEndedEvent).
type recorderEvent = {kind: string, recording?: recordingPayload, error?: string}
type recordingsPayload = {recordings: array<recordingPayload>}

let recorder: recorder = {
  open_: async (~camera, ~onEnded) => {
    let channel = makeChannel()
    channel->onMessage((event: recorderEvent) =>
      if event.kind == "recordingEnded" {
        onEnded(
          switch (event.recording, event.error) {
          | (Some(r), _) => Ok(recordingOf(r))
          | (None, error) => Error(error->Option.getOr(""))
          },
        )
      }
    )
    await call("open_recorder", {"camera": choiceArgs(camera), "events": channel})
  },
  record: async () => await call("start_recording", Object.make()),
  stop: async () =>
    switch await call("stop_recording", Object.make()) {
    | Ok(r) => Ok(recordingOf(r))
    | Error(message) => Error(message)
    },
  close: () => call("close_recorder", Object.make())->ignore,
  zoom: async zoom =>
    switch await call("zoom_recorder", {"zoom": zoom}) {
    | Ok(now: cameraZoom) => Some(now)
    | Error(_) => None
    },
  dim: on => call("dim_recorder", {"on": on})->ignore,
  // The engine's focus commands go to record mode's camera while it is open.
  focusAt: async (x, y) => await call("focus_at", {"x": x, "y": y}),
  releaseFocus: async () => await call("lock_focus", {"on": false}),
  list: async () =>
    switch await call("recordings", Object.make()) {
    | Ok(reply: recordingsPayload) => reply.recordings->Array.map(recordingOf)
    | Error(_) => []
    },
  delete: async recordings => {
    let _: result<unit, string> = await call(
      "delete_recordings",
      {"uris": recordings->Array.map(r => r.uri)},
    )
  },
  save: recording => call("save_recording", {"uri": recording.uri}),
  share: async recording =>
    switch await call("share_recording", {"uri": recording.uri}) {
    | Ok(reply: shareReply) => Ok(reply.shared)
    | Error(message) => Error(message)
    },
}

// The photo library (resolves nothing when the user cancels).
let pickVideo = async (): option<savedVideo> =>
  switch await call("pick_video", Object.make()) {
  | Ok(picked: Nullable.t<savedVideo>) => picked->Nullable.toOption
  | Error(message) => {
      Js.Console.error2("[kiosk] pick_video failed:", message)
      None
    }
  }

// A video the app was launched to run a session on by itself (tests:
// KIOSK_AUTOPILOT_VIDEO in the launch environment).
type autopilotReply = {video?: savedVideo}
let autopilot = async (): option<savedVideo> =>
  switch await call("autopilot", Object.make()) {
  | Ok(reply: autopilotReply) => reply.video
  | Error(_) => None
  }

let notYet = "not available in the app yet"

// ── The court ───────────────────────────────────────────────────────────────

type stillReply = {path: string, width: int, height: int, points?: array<trackedPoint>}

let courtStill = async (): result<courtStill, string> =>
  switch await call("court_still", Object.make()) {
  | Ok(reply: stillReply) =>
    Ok({
      url: convertFileSrc(reply.path),
      width: reply.width,
      height: reply.height,
      tracked: reply.points->Option.getOr([]),
    })
  | Error(e) => Error(e)
  }

// The engine's CourtRequest (PROTOCOL.md §3): analysis-frame corners and where
// that frame sits in the native one; the engine adds the device intrinsics.
type courtRequest = {
  width: int,
  height: int,
  corners: array<Tails.courtCorner>,
  nativeWidth: int,
  nativeHeight: int,
  offsetX: float,
  offsetY: float,
}

let courtRequest = (~width, ~height, ~corners: array<Tails.courtCorner>, ~frame: option<Tails.courtFrame>) => {
  let f = frame->Option.getOr({nativeWidth: width, nativeHeight: height, offsetX: 0., offsetY: 0.})
  {
    width,
    height,
    // The engine decodes a state on every corner.
    corners: corners->Array.map(c => {...c, state: c.state->Option.getOr("anchored")}),
    nativeWidth: f.nativeWidth,
    nativeHeight: f.nativeHeight,
    offsetX: f.offsetX,
    offsetY: f.offsetY,
  }
}

type courtArgs = {request: courtRequest}

let court: court = {
  still: Some(courtStill),
  track: Some(points => call("court_track", {"points": points})->ignore),
  // The detector runs on the engine's own still (the page never has the frame).
  suggest: async _ => await call("court_suggest", Object.make()),
  preview: async (~width, ~height, ~corners, ~frame) =>
    await call("court_preview", {request: courtRequest(~width, ~height, ~corners, ~frame)}),
  confirm: async (~width, ~height, ~corners, ~frame) =>
    await call("court_confirm", {request: courtRequest(~width, ~height, ~corners, ~frame)}),
  file: async (~width as _, ~height as _, ~corners as _) => Error(notYet),
}

let host: t = {
  capabilities: {
    cameraChoice: true,
    captureModes: false,
    testMode: false,
    downloads: false,
    felica: false,
    courtSetup: true,
    cameraControls: true,
    kitchen: true,
    sound: true,
  },
  health,
  tracker: Some(tracker),
  // The device's lenses (the engine lists them without opening a camera).
  cameras: async () =>
    switch await call("camera_lenses", Object.make()) {
    | Ok(lenses: array<lens>) => lenses->Array.map(l => ({deviceId: l.id, kind: "videoinput", label: l.label}: UserMedia.deviceInfo))
    | Error(_) => []
    },
  watchCameras: _ => () => (),
  court,
  start,
  release,
  pickVideo: Some(pickVideo),
  prepareShare,
  joinClips,
  deviceExport: Some(deviceExport),
  kiosk: Some(kiosk),
  library: Some(library),
  privacy: Some(privacy),
  language: Some(language),
  app: Some(app),
  videoProcess: Some(videoProcess),
  recorder: Some(recorder),
}
