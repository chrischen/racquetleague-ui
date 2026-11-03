// Minimal bindings for navigator.mediaDevices camera capture, used by the
// kiosk page to show a live court camera feed.
type track

@send external stopTrack: track => unit = "stop"

// A MediaStream returned by getUserMedia.
type t

@send external getTracks: t => array<track> = "getTracks"
@send external getAudioTracks: t => array<track> = "getAudioTracks"
@send external getVideoTracks: t => array<track> = "getVideoTracks"

// MediaTrackSettings — only the fields the kiosk needs (native frame size,
// for mapping calibration drags into video-pixel space; the delivered frame
// rate, for sizing the ring encoder).
type trackSettings = {
  width?: int,
  height?: int,
  frameRate?: float,
  deviceId?: string,
  zoom?: float,
  focusMode?: string,
  // "user" / "environment" for a camera built into the device (a phone's, a
  // laptop's); absent for a USB camera.
  facingMode?: string,
}
@send external getSettings: track => trackSettings = "getSettings"

// MediaTrackCapabilities — what the running camera can be set to (each field
// absent where the browser or camera does not offer it).
type range = {min?: float, max?: float, step?: float}
type trackCapabilities = {
  width?: range,
  height?: range,
  frameRate?: range,
  zoom?: range,
  focusMode?: array<string>,
  exposureMode?: array<string>,
}
// Not every browser has it (Firefox before 132), and a canvas stream's track has none.
let getCapabilities: track => trackCapabilities = %raw(`(t) => (typeof t.getCapabilities === "function" ? t.getCapabilities() || {} : {})`)

// Constraints applied to a running track: zoom, and the focus/exposure modes
// with the point they meter on (normalized frame coordinates).
type point = {x: float, y: float}
type liveConstraint = {
  zoom?: float,
  focusMode?: string,
  exposureMode?: string,
  pointsOfInterest?: array<point>,
}
type liveConstraints = {advanced: array<liveConstraint>}
@send external applyConstraints: (track, liveConstraints) => promise<unit> = "applyConstraints"

let videoSettings = (stream: t): option<trackSettings> =>
  stream->getVideoTracks->Array.get(0)->Option.map(getSettings)

let videoSize = (stream: t): option<(int, int)> =>
  stream
  ->videoSettings
  ->Option.flatMap(settings =>
    switch (settings.width, settings.height) {
    | (Some(w), Some(h)) => Some((w, h))
    | _ => None
    }
  )

let videoFrameRate = (stream: t): option<float> =>
  stream->videoSettings->Option.flatMap(settings => settings.frameRate)

type exactDevice = {exact: string}
type ideal<'a> = {ideal: 'a}
type videoTrackConstraints = {
  deviceId?: exactDevice,
  width?: ideal<int>,
  height?: ideal<int>,
  frameRate?: ideal<int>,
}
type constraints = {video: videoTrackConstraints, audio: bool}

// The frame size the kiosk asks the camera for by default.  Without a size
// constraint browsers open a small default mode (Chrome: 640x480) — measured:
// every spooled Challenge clip was 640x480 from a camera that runs 1080p in
// the Python app.  `ideal` is a preference, so a camera without this mode
// still opens at its nearest one.  1080p by default: the ball detector
// resizes its input to 512x288 regardless; a larger mode (the kiosk's camera
// setting) buys sharper clips and zoomed replays for the analysis sidecar's
// decode cost.
let nativeVideo = (1920, 1080)

// `Native(size, fps)` is the kiosk's capture mode (fps None: the camera's
// default); `BrowserDefault` is for throwaway streams (device-label priming)
// that should not spin the camera up.
type videoMode = Native((int, int), option<int>) | BrowserDefault

let constraintsFor = (
  ~deviceId: option<string>,
  ~audio: bool=false,
  ~mode: videoMode=Native(nativeVideo, None),
) => {
  let deviceId = deviceId->Option.map(id => {exact: id})
  switch mode {
  | Native((w, h), fps) => {
      video: {
        deviceId: ?deviceId,
        width: {ideal: w},
        height: {ideal: h},
        frameRate: ?fps->Option.map(f => {ideal: f}),
      },
      audio,
    }
  | BrowserDefault => {video: {deviceId: ?deviceId}, audio}
  }
}

type deviceInfo = {deviceId: string, kind: string, label: string}

type mediaDevices

// Undefined on insecure origins and very old browsers, so keep it nullable.
@val @scope("navigator")
external mediaDevices: Nullable.t<mediaDevices> = "mediaDevices"

@send
external getUserMedia: (mediaDevices, constraints) => promise<t> = "getUserMedia"

@send
external enumerateDevices: mediaDevices => promise<array<deviceInfo>> = "enumerateDevices"

// Fires when a camera is plugged in or removed.
@send
external addDeviceChangeListener: (mediaDevices, @as("devicechange") _, unit => unit) => unit =
  "addEventListener"
@send
external removeDeviceChangeListener: (mediaDevices, @as("devicechange") _, unit => unit) => unit =
  "removeEventListener"

// video.srcObject has no ReScript DOM prop; set it imperatively via a ref.
@set external setSrcObject: (Dom.element, Nullable.t<t>) => unit = "srcObject"

let stopAll = (stream: t) => stream->getTracks->Array.forEach(stopTrack)
