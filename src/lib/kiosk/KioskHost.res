// The kiosk UI's contract with the platform under it (apps/HOST.md in the
// tails repo). The UI (Kiosk.res, KioskCourtCalib.res) is the one source
// of truth for screens and flows; a host owns everything platform-specific:
// - BrowserHost: the website — getUserMedia, the WebCodecs rolling buffer
//   (CaptureSession), the tails analysis sidecar for the court, the live
//   heat stream and the Challenge.
// - the apps' Tauri host (to come): the native camera and encoder ring, the
//   on-device detector, the Rust tracker in-process or the cloud tracker.
// The UI asks the host for a running session and gets operations and events
// back; HOW (segment uploads, detector windows, court storage, clip files)
// never leaves the host.

// ── What a session shows and produces ───────────────────────────────────────

// The live feed: a camera stream the UI shows in a <video> (browser); a native
// layer under the transparent page (apps — the UI keeps that area clear); or
// none (test mode).
type preview = Video(UserMedia.t) | Native | NoFeed

// Auto-clip debug record: everything needed to replay WHY an auto clip was cut
// where it was — the heat readings around it and what was asked for vs.
// delivered, all on the stream clock (seconds). Distinguishes "the detection
// missed the heated moment" (heat never rose while it played) from "the clip
// missed it" (heat rose, but outside the delivered range).
type heatSample = {
  t: float, // stream time the reading covers up to (its segment's end)
  heat: float, // this window's reading, 0..1
  avg: float, // rolling heat — what arms a clip
  threshold: float,
  hot: bool, // server phase == "hot"
  exchanges: int, // back-and-forths in the scored window
  speed: option<float>, // m/s
  receivedAt: float, // stream time the reply arrived (latency = receivedAt - t)
  processingS: float, // server time spent on the segment
}
type autoClipDebug = {
  samples: array<heatSample>,
  requestedStart: float, // the span the server asked to clip
  requestedEnd: float,
  clipStart: float, // what the ring delivered (first frame)
  clipEnd: float,
  decidedAt: float, // stream time the clip decision arrived
}

// A clip the UI can play and offer: `url` is something a <video> plays (a blob
// URL in the browser, a clip file's URL in the apps). The UI hands it back to
// the host (`release`) when it drops the clip — clips outlive their session.
type clip = {
  url: string,
  view: KioskCourt.view, // the camera view it was cut from (whose court it uses)
  durationSeconds: float,
  hasAudio: bool,
  capturedAt: string, // "HH:MM" label for the history strip
  frameTimes: array<float>, // real per-frame timestamps (s); empty = unknown
  debug: option<autoClipDebug>, // auto clips only
  heat?: float, // a rally clip's heat (0..1), as the tracker scored the rally
  trails?: bool, // the host can draw the ball's trail over it (what the tracker saw)
  startedAt?: float, // when its first frame was filmed (ms since 1970); none for a joined video
  createdAt?: float, // when it was made (ms since 1970) — a kept clip's day in the library
  // A still of it for the clip lists (the apps' clip server makes it): where
  // there is none, a list draws a video element per clip, and the apps' web
  // view runs out of media players with a library of clips.
  poster?: string,
}

// A kept clip and the labeler: not sent, asked for, on its way, or there.
type labelerState = NotSent | Queued | Sending | Sent

// A clip the host keeps beyond its session (the apps' library): the clip, the
// session it was made in, the space it takes, whether it has left the device
// (saved or shared), and whether its QR download is up.
type keptClip = {clip: clip, session: string, bytes: float, exported: bool, shared: bool, labeler: labelerState}

// Whether this device's clips are taken for the labeler, and the key the
// tracker's allow-list names the device by (None: the tracker could not be asked).
type contributor = {device: option<string>, clips: option<bool>}

// Kept clips sent to the cloud labeler as training data (the apps, for the
// devices the tracker allows): each clip goes once, and stays marked sent.
type labeler = {
  who: unit => promise<contributor>,
  // Asks for the clips to go (those not sent yet): they go in the background, `list` says how far.
  send: array<clip> => promise<unit>,
  // Why the clips asked for are not getting there, as the last `list` or `send` heard it.
  problem: unit => option<string>,
}

// The clips the host keeps beyond their sessions — every clip a session makes
// but a rally's review — until they are deleted.
type library = {
  // Every kept clip, newest first, and what they take on the device (bytes).
  list: unit => promise<(array<keptClip>, float)>,
  // Kept clips deleted for good.
  delete: array<clip> => promise<unit>,
  // Sending kept clips to the labeler; None where the host cannot.
  labeler: option<labeler>,
}

// Kiosk mode (the apps): players use the device at the court. The operator's
// controls wait behind a PIN, and every clip kept goes up for a QR download
// (PROTOCOL §6). `guidedAccess`: iOS holds the device in the app; `clips`: the
// tracker signs QR downloads (None: it could not be asked).
type kioskState = {on: bool, guidedAccess: bool, clips: option<bool>}

// A clip's QR download: its page (until `expiresAt`, ms since 1970); on its
// way up (`rendering` the export, else uploading); waiting its turn (or a
// retry, after `error`); or not shared (not kiosk mode, not a kept clip).
type clipLink =
  | Shared({page: string, expiresAt: float})
  | Uploading({rendering: bool, progress: float})
  | Waiting({error: option<string>})
  | NotShared

type kiosk = {
  state: unit => promise<kioskState>,
  // On with a new PIN, or off with the PIN.
  set: (~on: bool, ~pin: string) => promise<result<kioskState, string>>,
  // Whether a PIN opens the operator's controls.
  unlock: string => promise<bool>,
  // A clip's QR download, asking for it: poll until Shared.
  link: clip => promise<clipLink>,
}

// Processing a saved video (the apps): the session's video — opened `held`
// for its court — read once, whole, rather than replayed (the session ends as
// the run starts; `onStage` hears how far it has got: the ball looked for in
// every frame, `done` of the file, then the whole video tracked). Nothing is
// picked there: the reading has every rally and the rolling heat, and the
// editor slices it any way after — `slice` stitches any spans into one clip,
// exported like any (deviceExport: the mark, the ball's trail if asked).
type processStage = Detecting({done: float}) | Tracking

// A rally of a processed video: when, how hot, the span a clip keeps of it.
type videoRally = {start: float, end: float, heat: float, keep: (float, float)}
// A video read whole, open in the editor: where it plays from, its size and
// length, every rally, and the rolling heat as (t, heat) steps (the heat from
// t until the next step); `recording`: one of record mode's, deleted once a
// clip of it is saved or shared. Times are the video's own.
type processedVideo = {
  name: string,
  uri: string,
  url: option<string>,
  width: int,
  height: int,
  duration: float,
  rallies: array<videoRally>,
  heat: array<(float, float)>,
  recording: bool,
}
type videoSpan = {start: float, end: float}

type videoProcess = {
  run: (~onStage: processStage => unit) => promise<result<processedVideo, string>>,
  cancel: unit => unit,
  // A recording read before (`recording.processed`), open in the editor again: no reading.
  reopen: string => promise<result<processedVideo, string>>,
  // The ball's trail over a stretch of the editor's video (its pixels; times from `start`).
  trail: videoSpan => promise<option<Tails.challengeAnalysis>>,
  // Stretches of the editor's video stitched into one clip, with their trails.
  slice: array<videoSpan> => promise<result<clip, string>>,
  // The editor closed (a picked video's copy goes; a recording stays, read).
  close: unit => unit,
}

// Privacy (the apps): whether label data leaves the device — the still of a
// court the user corrected (PROTOCOL /v1/court/labels) and the crops around
// each Challenge contact (/v1/contact/crops). Asked once at first launch (the
// consent screen), changed in Settings → Privacy. Kiosk mode's QR uploads are
// the operator's, apart.
type dataConsent = Unasked | Granted | Declined
type privacy = {
  consent: unit => promise<dataConsent>,
  // Allow or decline; declined, the host drops what it still holds.
  setConsent: bool => promise<result<dataConsent, string>>,
}

// The app around the page (the apps): its version and build (Settings →
// About), and the system browser for a web page (a link that leaves the page
// goes nowhere in the app's web view).
// `languages`: the device's, most preferred first (BCP 47 tags; the app's own
// language setting first when the user chose one).
type appInfo = {version: string, build: string, languages: array<string>}
// The page's language where the host is the page's own (the apps): the user's
// choice (None: automatic, the device's), the locale automatic gives, and a
// change — kept, and the page re-rendered in it at once.
type language = {
  choice: unit => option<string>,
  automatic: unit => promise<string>,
  choose: option<string> => promise<unit>,
}

type app = {
  info: unit => promise<option<appInfo>>,
  openUrl: string => unit,
}

// A clip rendered on the device for export — the pkuru.com mark burned into
// its corner and, `trails` (a clip whose `trails` is true), the ball's trail
// and the bounce pulses — then saved to the photo library or shared (true once
// shared); the render reports its progress (0..1).
// `vertical`: a 9:16 video that follows the ball (a clip the tracker saw it in).
type deviceExport = {
  save: (clip, ~trails: bool, ~vertical: bool, ~onProgress: float => unit) => promise<result<unit, string>>,
  share: (clip, ~trails: bool, ~vertical: bool, ~onProgress: float => unit) => promise<result<bool, string>>,
}

// A Challenge: the buffered clip plus the ground bounces over it (times are
// clip-relative, so they map straight onto the player timeline). ``error``
// keeps the clip reviewable even when analysis failed (server down, court not
// confirmed).
type challenge = {
  clip: clip,
  bounces: array<Tails.bounce>,
  // Overlay data (empty when analysis failed): per-shot ball paths in clip
  // pixels + the clip's native frame size the pixel space refers to.
  paths: array<array<Tails.pathPoint>>,
  // Paddle contacts made from inside a kitchen over the clip (empty where the
  // host cannot tell, or Kitchen contacts is off).
  kitchen: array<Tails.kitchenHit>,
  frameW: int,
  frameH: int,
  fps: float,
  error: option<string>,
  // The bounce the review opens on: the one the tracker called (a bounce
  // review); None for a Challenge over the buffer.
  focus: option<int>,
}

// A rally's last bounce (by time): the one a call is about.
let lastBounce = (bounces: array<Tails.bounce>): option<int> =>
  bounces->Array.reduceWithIndex(None, (best, b, i) =>
    switch best {
    | Some(j) if (bounces->Array.getUnsafe(j)).t >= b.t => best
    | _ => Some(i)
    }
  )

// Auto-Rallies: the rallies the tracker ends become clips — every rally, or
// only the hot ones (heat at least `minHeat`, 0..1). A clip's heat marks it
// hot in the history against the same bar.
type rallyLevel = EveryRally | HotRallies
type autoRallies = {on: bool, level: rallyLevel, minHeat: float}

let defaultAutoRallies = {on: true, level: EveryRally, minHeat: 0.7}

// Whether a rally of this heat is kept, and whether it counts as hot.
let isHot = (rules: autoRallies, heat: float) => heat >= rules.minHeat
let keeps = (rules: autoRallies, heat: float) =>
  rules.on && (rules.level == EveryRally || isHot(rules, heat))

// Check call always has the last rallies, kept or not: the last 20 while every
// rally is kept anyway (each review is a file of its own on the device; an
// all-day kiosk session has hundreds — the older stay in the library), else
// the last few. (tails KioskCore AutoRallies.reviewsKept.)
let reviewedAtLeast = 3
let reviewedWhenAllKept = 20
let reviewsKept = (rules: autoRallies): option<int> =>
  Some(rules.on && rules.level == EveryRally ? reviewedWhenAllKept : reviewedAtLeast)

// ── The camera ──────────────────────────────────────────────────────────────

// A capture mode: frame size and rate.
type cameraMode = {width: int, height: int, fps: int}

// The kiosk's camera choice (Settings, the live camera sheet); None: the
// host's default (its default camera; 1080p).
type cameraChoice = {lens: option<string>, mode: option<cameraMode>, zoom: float}

let defaultCamera = {lens: None, mode: None, zoom: 1.}

// What a session's camera is set to. A lens, mode or zoom change gives a new
// view, each with its own court (`view`); the focus/exposure lock does not. A
// camera built into the device moves with it, so its court lasts the session
// (`KioskCourt.DeviceView`); a USB camera stays put, and keeps its court
// (`KioskCourt.CameraView`).
type camera = {
  lens: string, // the host's id of the lens running
  mode: cameraMode, // what it actually delivers
  zoom: float, // within the lens (1 = none)
  locked: bool, // focus and exposure held
  view: KioskCourt.view, // the court the session uses
  courtOnFile: bool, // that view has a confirmed court for this mode
  cooled?: bool, // its frame rate was lowered because the device is hot
}

// What the camera can be set to, as the running one reports it.
type lens = {id: string, label: string}
type cameraControls = {
  lenses: array<lens>,
  modes: array<cameraMode>, // the running lens's, smallest first
  zoom: option<(float, float)>, // the running lens's range; None: fixed
  // The back camera's lenses' own zooms (as the Camera app shows them: the wide lens 1×).
  zoomStops: array<float>,
  lock: bool, // focus + exposure lock supported
}

// A camera's zoom as the Camera app shows it (the wide lens is 1×): its range,
// the lenses' own zooms (`stops`), and where it is now.
type cameraZoom = {min: float, max: float, stops: array<float>, now: float}

// A built-in camera's framing (the apps): before its court is set, a pinch
// zooms the camera itself across its lenses (another view: the court is set
// on the one framed) → the zoom now (None: it cannot — a court is set, a USB
// camera); `reframe` lets the court go to frame the camera again.
type lensZoom = {
  zoom: float => promise<option<cameraZoom>>,
  reframe: unit => unit,
}

// A saved video (the camera roll, or files), replayed in real time as a
// session's camera: the same buffer, detection, auto-clips and Challenge as a
// live game. `uri` is what the host plays it from (an object URL in the
// browser, a file in the apps).
type savedVideo = {name: string, uri: string}
type source = Camera(cameraChoice) | SavedVideo(savedVideo)

// The court view a source's court is stored under (a camera's: the lens chosen,
// until the session reports the one running).
let courtView = source =>
  switch source {
  | Camera({lens, zoom}) =>
    KioskCourt.CameraView(lens->Option.mapOr("", lens => KioskCourt.cameraViewKey(~lens, ~zoom)))
  | SavedVideo({name}) => KioskCourt.VideoView(name)
  }

type startError = CameraUnavailable | VideoUnreadable(string)
type clipError = NothingBuffered | ClipFailed(string)
type challengeError =
  | ChallengeClipFailed
  | TestClipMissing(string)
  | ChallengeRefused(string) // nothing to review: why (no court yet, nothing buffered, …)

// Results come back in the pixel space of the clip the server analysed. When
// that clip was cropped to the court's analysis region, shift them back into
// the full frame the Challenge player overlays.
let reprojectAnalysis = (
  a: Tails.challengeAnalysis,
  crop: option<ClipCrop.rect>,
): Tails.challengeAnalysis =>
  switch crop {
  | None => a
  | Some(r) => {
      let dx = Int.toFloat(r.x)
      let dy = Int.toFloat(r.y)
      let shift = (p: array<float>) =>
        switch (p->Array.get(0), p->Array.get(1)) {
        | (Some(x), Some(y)) => [x +. dx, y +. dy]
        | _ => p
        }
      {
        ...a,
        bounces: a.bounces->Array.map(b => {
          ...b,
          pixel: shift(b.pixel),
          footprint: b.footprint->Array.map(shift),
        }),
        paths: a.paths->Array.map(path =>
          path->Array.map((pt: Tails.pathPoint) => {...pt, x: pt.x +. dx, y: pt.y +. dy})
        ),
        kitchen: ?a.kitchen->Option.map(ks =>
          ks->Array.map((k: Tails.kitchenHit) => {...k, pixel: shift(k.pixel)})
        ),
      }
    }
  }

// ── The court ───────────────────────────────────────────────────────────────

// A court point and where it is, native px.
type trackedPoint = {name: string, x: float, y: float}

// The frame court setup works on where the page cannot read the session's
// picture (a native preview under the page): an image URL, the native frame's
// size, and where the points the host follows are in it (none while it
// follows none).
type courtStill = {url: string, width: int, height: int, tracked: array<trackedPoint>}

// The court calls court setup makes, in its native-frame pixels: the still to
// work on (hosts whose preview is native; None = the page's own live feed), the
// court keypoint model's suggestion for a frame (None: the host's own still), a
// solve without saving (live lens feedback), the confirm (solve + save), and —
// where a host saves clips as files — the court file to keep beside a clip.
type court = {
  still: option<unit => promise<result<courtStill, string>>>,
  // The points as placed on the newest still: the host follows them from that
  // frame as the camera moves (each still then says where they went); none
  // stops. None: a host that does not follow.
  track: option<array<trackedPoint> => unit>,
  suggest: option<Tails.frameBlob> => promise<result<Tails.courtSuggestion, string>>,
  preview: (
    ~width: int,
    ~height: int,
    ~corners: array<Tails.courtCorner>,
    ~frame: option<Tails.courtFrame>,
  ) => promise<result<Tails.courtResult, string>>,
  confirm: (
    ~width: int,
    ~height: int,
    ~corners: array<Tails.courtCorner>,
    ~frame: option<Tails.courtFrame>,
  ) => promise<result<Tails.courtResult, string>>,
  file: (
    ~width: int,
    ~height: int,
    ~corners: array<Tails.courtCorner>,
  ) => promise<result<Tails.courtFile, string>>,
}

// ── A session ───────────────────────────────────────────────────────────────

// A saved video's playback (the session's source is a file): where it is, in
// the file's seconds, and whether it plays. Its controls: a seek continues
// from there (the buffer and the tracker run on — time never goes back), and
// play once it has ended starts it over.
type playback = {position: float, duration: float, playing: bool}
type videoControls = {
  play: unit => unit,
  pause: unit => unit,
  seek: float => unit,
  step: int => unit, // frames on (negative: back), paused
  // Slow motion (1 = real time): the frames are only shown later — the buffer
  // and the tracker keep the video's own timing. None where the host cannot.
  setRate: option<float => unit>,
}

// A digital zoom that is also the region of interest (the apps): the part of
// the frame on screen is what the buffer records, the detector looks at and
// clips show; the court stays set on the whole frame. `preview` follows a
// pinch (the picture alone); `set` applies it — the buffer starts over at its
// size. Fractions of the frame; None: all of it.
type zoomControls = {
  preview: option<PinchZoom.visible> => unit,
  set: option<PinchZoom.visible> => unit,
}

// What the host tells the UI while a session runs.
type events = {
  onPreview: preview => unit, // at start and whenever the feed changes (camera switch)
  onStatus: option<CaptureSession.status> => unit, // the rolling buffer; None = clipping unavailable
  onClippingReady: bool => unit,
  onHeat: option<Tails.streamReply> => unit, // the tracker's readings; None when the stream resets
  onStreamError: option<string> => unit,
  onRallyClip: clip => unit, // a rally Auto-Rallies keeps, cut by the host from its buffer
  onRallyReview: challenge => unit, // a rally the tracker ended, cut and analysed (Check call's list)
  onVideoEnded: unit => unit, // a saved video played out (the session stays open)
  onPlayback: playback => unit, // a saved video's position, several times a second, and play/pause
  // The session's frame size (a host that zooms: the picture is fitted into
  // the screen by it): at the start and with each camera change, which ends a zoom.
  onFrame: (int, int) => unit,
  onCamera: (camera, cameraControls) => unit, // the camera running: at start and after each change
  // The device was moved (its motion sensors) and the court with it in the
  // picture: a built-in camera's court no longer holds — the host has dropped
  // it; set the court up again, from where the host followed its marks to
  // (empty: they could not be followed).
  onCameraMoved: array<trackedPoint> => unit,
  // Kept clips the host deleted (the apps' retention: older than the last 200,
  // or the device short of space), by url: the page lets them go.
  onClipsGone?: array<string> => unit,
}

// The tracker streams through a live game (bounce reviews need it);
// Auto-Rallies only chooses which of the rallies it ends are kept.
type session = {
  // Lens, mode and zoom: the buffer restarts on a new lens or mode (the ring
  // cannot mix encoder configs); clips taken so far stay.
  setCamera: cameraChoice => promise<result<unit, startError>>,
  // Holds focus and exposure (on the court, where the camera can aim them), or lets them run again.
  lockFocus: bool => promise<result<unit, string>>,
  // Holds focus and exposure settled at a point of the frame (x, y as fractions
  // of it, top-left 0, 0): a tap on the picture.
  focusAt: (float, float) => promise<result<unit, string>>,
  // Court setup closed (confirmed or kept): movement of the device counts from here.
  courtChecked: unit => unit,
  setAutoRallies: autoRallies => unit,
  // Kitchen contacts on or off: each player's disc over the live picture (red on a
  // kitchen's line or inside), an alarm when a player hits the ball from inside a
  // kitchen, and a Challenge's kitchen hits (`capabilities.kitchen`).
  setKitchen: bool => unit,
  // The live camera's microphone on or off: clips with their sound, or filmed in
  // silence (`capabilities.sound`). The camera starts over when it changes.
  setSound: bool => unit,
  takeClip: unit => promise<result<clip, clipError>>,
  challenge: unit => promise<result<challenge, challengeError>>,
  video: option<videoControls>, // a saved video's controls; None on a camera
  zoom: option<zoomControls>, // None where the host cannot zoom its picture
  // Framing a built-in camera across its lenses (the apps' camera sessions).
  lensZoom?: lensZoom,
  // The live picture drawn or not, where the host draws it itself (the apps):
  // a game in play shows the court's outline instead, and the host saves the drawing.
  picture?: bool => unit,
  // The screen's brightness at its lowest or back (a game in play nobody is touching).
  dim?: bool => unit,
  stop: unit => unit,
}

type startOptions = {
  source: source, // a camera (device id; None = the platform's default) or a saved video
  live: bool, // a live game: the rolling buffer (clips, Challenge, auto-clip) and sound; else the feed only
  testMode: bool, // no camera: Challenge runs on the server's fixed test clip
  captureMode: CaptureSession.mode,
  events: events,
  // A saved video opened paused on its first frame: its court set up, then
  // processed (videoProcess) rather than replayed.
  held?: bool,
}

// ── The host ────────────────────────────────────────────────────────────────

// What the start screen reports before a session: the tracker the session
// relies on (the analysis sidecar, or the apps' tracker service), and the
// court the next session starts from.
type service = {version: option<string>, devAttest: bool}
type courtStatus =
  | CourtOnFile({width: int, height: int}) // confirmed for frames of this size
  | NoCourt
  | CourtUnknown // the host knows its camera view only once capture starts
type health = {
  service: result<service, string>, // reachable, or why not
  court: courtStatus,
}

// What the UI may offer on this host.
type capabilities = {
  cameraChoice: bool, // a camera picker
  captureModes: bool, // local ring vs thin client (browser)
  testMode: bool,
  downloads: bool, // clips are saved as browser downloads (with the court file)
  felica: bool, // the FeliCa test reader (WebUSB)
  courtSetup: bool, // court setup over the session's feed
  cameraControls: bool, // resolution, frame rate, zoom and focus lock for the running camera
  kitchen: bool, // kitchen contacts (the players' shoes against the kitchens: the apps' people model)
  sound: bool, // the live camera records its microphone, and can be told not to
}

// Record mode (the apps): the camera recorded as a camera app records —
// picture and sound into a file, nothing analysed while it films — so a long
// recording costs what filming does. A recording waits on the device until it
// is processed like a saved video (its court set on it then, `uri` opened
// held); saving or sharing the video it became deletes it. `poster`: a still
// of it.
type recording = {
  name: string,
  uri: string,
  duration: float,
  bytes: float,
  recordedAt: float, // ms since 1970
  poster: option<string>,
  processed: bool, // read already: the editor opens it without reading it again
}
// The camera opened to record: its frame, whether the sound is recorded (the
// microphone allowed), and its zoom.
type recorderInfo = {width: int, height: int, fps: float, sound: bool, zoom: cameraZoom}
type recorder = {
  // The camera on, its picture under the page; `onEnded` hears a recording the
  // system ended (the app left the screen, a call, a full disk) — what was kept.
  open_: (~camera: cameraChoice, ~onEnded: result<recording, string> => unit) => promise<result<recorderInfo, string>>,
  record: unit => promise<result<unit, string>>,
  // The recording finished and the camera off.
  stop: unit => promise<result<recording, string>>,
  close: unit => unit,
  // Zoomed, across the lenses as a pinch zooms the Camera app (not while
  // recording: the court is set on the recording as it was framed) → the zoom now.
  zoom: float => promise<option<cameraZoom>>,
  // The screen blacked out while recording (the picture off, the brightness
  // at its lowest), or back.
  dim: bool => unit,
  // Focus and exposure held where a tap lands (x, y as fractions of the frame,
  // top-left 0,0), as a live camera's are — before or while recording — or let
  // run again.
  focusAt: (float, float) => promise<result<unit, string>>,
  releaseFocus: unit => promise<result<unit, string>>,
  list: unit => promise<array<recording>>,
  delete: array<recording> => promise<unit>,
  // A recording exported whole, as it was filmed (it stays a recording):
  // saved to the photo library, or shared (Ok(false): the sheet dismissed).
  save: recording => promise<result<unit, string>>,
  share: recording => promise<result<bool, string>>,
}

// The tracker a session talks to, where the user may choose it (the apps; the
// website's analysis sidecar is fixed).
type trackerConfig = {serverUrl: string, devAttest: bool}
type trackerSettings = {
  get: unit => promise<result<trackerConfig, string>>,
  set: string => promise<result<trackerConfig, string>>, // a new server URL
}

type t = {
  capabilities: capabilities,
  health: unit => promise<health>,
  tracker: option<trackerSettings>,
  cameras: unit => promise<array<UserMedia.deviceInfo>>,
  watchCameras: (unit => unit) => unit => unit, // subscribe; returns the unsubscribe
  court: court,
  start: startOptions => promise<result<session, startError>>,
  release: clip => unit,
  // Lets the user pick a saved video for a session (the platform's picker);
  // None where this host cannot replay one. Call it from the tap.
  pickVideo: option<unit => promise<option<savedVideo>>>,
  // Readies a clip, as it is, for the platform's share sheet: an action to run
  // INSIDE the tap (browsers allow sharing only within the user's gesture, so
  // the file is prepared beforehand) that resolves true once shared; None where
  // this host cannot (a host with `deviceExport` shares through it instead).
  prepareShare: clip => promise<option<unit => promise<bool>>>,
  // Rally clips laid end to end into one video (chronologically; footage two
  // clips share appears once) — the rally reel, the game without its dead
  // time. Clips of different camera modes cannot join.
  joinClips: array<clip> => promise<result<clip, string>>,
  // Exports rendered on the device, saved to its photo library or shared (the
  // apps); None where a clip leaves as it is — downloaded
  // (capabilities.downloads) or shared (prepareShare).
  deviceExport: option<deviceExport>,
  // The clips kept beyond their sessions; None where clips live only as long
  // as their session (a browser: they are released with it).
  library: option<library>,
  // Kiosk mode and QR downloads; None where the host has neither (a browser).
  kiosk: option<kiosk>,
  // Whether label data leaves the device; None where none does (a browser).
  privacy: option<privacy>,
  // Processing a saved video into one clip of its rallies; None where the
  // host replays videos only (a browser).
  videoProcess: option<videoProcess>,
  recorder: option<recorder>,
  // The app around the page; None in a browser (links open in a new tab).
  app: option<app>,
  language: option<language>,
}
