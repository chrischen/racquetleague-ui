// Client for the dinkhunt analysis server (tools/graphql_server.py in the
// dinkhunt repo) — assumed to run on the same machine as the kiosk for now.
//
//   POST /clips     spools a muxed MP4 from the kiosk's rolling buffer and
//                   returns its repo-relative path (plus whether a court
//                   calibration sidecar was attached — see
//                   DINKHUNT_KIOSK_COURT on the server side).
//   POST /graphql   groundBounces(video) → the shot-finder's classified
//                   ground bounces, with times relative to the clip start
//                   (a spooled clip is a standalone video, so t maps
//                   directly onto the kiosk's buffer timeline).

let base = "http://localhost:3003"

type bounce = {
  i: int,
  t: float, // seconds from clip start
  frame: int,
  world: array<float>, // court metres, Z = 0
  pixel: array<float>, // image position in the clip's frame space
  footprint: array<array<float>>, // projected ground disc (perspective-correct marker), clip pixels
}

type response
@val external fetch: (string, 'init) => promise<response> = "fetch"
@get external ok: response => bool = "ok"
@get external status: response => int = "status"
@send external json: response => promise<Js.Json.t> = "json"
external unsafeFromJson: Js.Json.t => 'a = "%identity"

type clipUpload = {path: string, calibrated: bool}
type gqlError = {message: string}
type gqlEnvelope = {
  data: Js.Nullable.t<Dict.t<Js.Json.t>>,
  errors: Js.Nullable.t<array<gqlError>>,
}
type gqlData = {groundBounces: array<bounce>}
type gqlResponse = {data: Js.Nullable.t<gqlData>, errors: Js.Nullable.t<array<gqlError>>}

let uploadClip = async (blob: CaptureSession.blob): result<clipUpload, string> =>
  try {
    let response = await fetch(
      base ++ "/clips",
      {"method": "POST", "headers": {"Content-Type": "video/mp4"}, "body": blob},
    )
    if response->ok {
      Ok(unsafeFromJson(await response->json))
    } else {
      Error("clip upload failed (" ++ response->status->Int.toString ++ ")")
    }
  } catch {
  | _ => Error("dinkhunt server unreachable at " ++ base)
  }

// Whether the server answers (GET /healthz).
let healthz = async (): result<unit, string> =>
  try {
    let response = await fetch(base ++ "/healthz", {"method": "GET"})
    response->ok ? Ok() : Error("health check failed (" ++ response->status->Int.toString ++ ")")
  } catch {
  | _ => Error("dinkhunt server unreachable at " ++ base)
  }

// The court detector's suggestion for a camera frame (tools/graphql_server.py
// POST /court/suggest, a JPEG body): landmarks on the FITTED court in the
// `auto` state, a confidence calibrated on held-out courts (high = check it,
// medium = check it carefully, low = nothing worth showing) and a message.
type frameBlob
type suggestedCorner = {name: string, x: float, y: float, state: string, conf: float, residualPx: float}
type courtSuggestion = {
  ok: bool,
  found: bool,
  confidence: string,
  message: string,
  width: int,
  height: int,
  points: array<suggestedCorner>,
}

let suggestCourt = async (frame: frameBlob): result<courtSuggestion, string> =>
  try {
    let response = await fetch(
      base ++ "/court/suggest",
      {"method": "POST", "headers": {"Content-Type": "image/jpeg"}, "body": frame},
    )
    if response->ok {
      Ok(unsafeFromJson(await response->json))
    } else {
      Error("court suggestion failed (" ++ response->status->Int.toString ++ ")")
    }
  } catch {
  | _ => Error("dinkhunt server unreachable at " ++ base)
  }

let groundBounces = async (video: string): result<array<bounce>, string> =>
  try {
    let query = "query($v: String!) { groundBounces(video: $v) { i t frame world pixel footprint } }"
    let response = await fetch(
      base ++ "/graphql",
      {
        "method": "POST",
        "headers": {"Content-Type": "application/json"},
        "body": Js.Json.stringifyAny({"query": query, "variables": {"v": video}}),
      },
    )
    let payload: gqlResponse = unsafeFromJson(await response->json)
    switch payload.errors->Js.Nullable.toOption {
    | Some(errors) if errors->Array.length > 0 =>
      Error((errors->Array.getUnsafe(0)).message)
    | _ =>
      switch payload.data->Js.Nullable.toOption {
      | Some(data) => Ok(data.groundBounces)
      | None => Error("empty GraphQL response")
      }
    }
  } catch {
  | _ => Error("dinkhunt server unreachable at " ++ base)
  }

// ── Challenge analysis (bounces + the analyze.py-style overlay data) ─────────

type pathPoint = {t: float, x: float, y: float}

// A kitchen hit (PROTOCOL §4, ChallengeAnalysis `kitchen`; the native engine's
// on-device tracking only): a paddle contact at `t` (seconds, as a bounce's `t`) by
// a player standing in a kitchen — `near`: the near side's — with their shoes'
// deepest touch (court metres, clip pixels) and its margin (m, ≤ 0: how far
// inside). The primitive kitchen calls build on: a hit from the kitchen, not yet a fault.
type kitchenHit = {
  t: float,
  frame: int,
  near: bool,
  world: array<float>,
  pixel: array<float>,
  margin: float,
}

type challengeAnalysis = {
  width: int,
  height: int,
  fps: float,
  bounces: array<bounce>,
  paths: array<array<pathPoint>>, // per-shot ball paths, 30Hz, clip pixels
  // Every frame's real presentation time (s, frame 0 = 0) of the clip the server
  // analysed; with fps it maps analysis time (frame / fps) onto the video exactly
  // (FrameTimeline). Empty when the server could not read the timestamps.
  frameTimes: array<float>,
  kitchen?: array<kitchenHit>, // absent where the tracker sees no people (the cloud's)
}
type challengeGqlData = {challenge: challengeAnalysis}
type challengeGqlResponse = {
  data: Js.Nullable.t<challengeGqlData>,
  errors: Js.Nullable.t<array<gqlError>>,
}

let challengeAnalysis = async (video: string): result<challengeAnalysis, string> =>
  try {
    let query = "query($v: String!) { challenge(video: $v) { width height fps bounces { i t frame world pixel footprint } paths { t x y } frameTimes } }"
    let response = await fetch(
      base ++ "/graphql",
      {
        "method": "POST",
        "headers": {"Content-Type": "application/json"},
        "body": Js.Json.stringifyAny({"query": query, "variables": {"v": video}}),
      },
    )
    let payload: challengeGqlResponse = unsafeFromJson(await response->json)
    switch payload.errors->Js.Nullable.toOption {
    | Some(errors) if errors->Array.length > 0 => Error((errors->Array.getUnsafe(0)).message)
    | _ =>
      switch payload.data->Js.Nullable.toOption {
      | Some(data) => Ok(data.challenge)
      | None => Error("empty GraphQL response")
      }
    }
  } catch {
  | _ => Error("dinkhunt server unreachable at " ++ base)
  }

// The kiosk's one-call flow: spool the buffer clip, then analyze it.
let challengeBounces = async (blob: CaptureSession.blob): result<
  (clipUpload, challengeAnalysis),
  string,
> =>
  switch await uploadClip(blob) {
  | Error(message) => Error(message)
  | Ok(upload) =>
    switch await challengeAnalysis(upload.path) {
    | Ok(analysis) => Ok((upload, analysis))
    | Error(message) => Error(message)
    }
  }


// ── Court calibration ────────────────────────────────────────────────────────

// state: lib.kiosk_court.KIOSK_STATES — anchored | occluded | restored; absent = anchored.
type courtCorner = {name: string, x: float, y: float, state?: string}

// The solved camera (tools/graphql_server.KioskCamera), in the kiosk's own
// corner labelling, for reprojecting ANY court ground point onto the warped
// frame — see KioskCourtCalib.lensProject. Row-major 3x3s; `m` is
// world->camera and may be a reflection (the server folds a left/right
// relabel into it).
type kioskCamera = {
  k: array<float>, // pose intrinsics
  m: array<float>,
  t: array<float>,
  lensK: array<float>, // the lens model's intrinsics
  k1: float, // single radial term; 0 = no lens correction
  rmsPx: float, // anchor reprojection rms, raw pixels
}

type courtResult = {
  ok: bool,
  solved: bool,
  message: string,
  camera?: Js.Nullable.t<kioskCamera>, // absent/null when the solve failed
}

// Confirm asks only for the original fields so it keeps working against an
// analysis server that predates `camera` (the user restarts it on their own
// schedule); the preview asks for the camera.
let courtFields = "ok solved message"
let courtFieldsWithCamera = "ok solved message camera { k m t lensK k1 rmsPx }"

// Where the analysis crop sits in the camera's full frame. The server takes
// the full frame's centre as its optical-centre estimate: a crop's own centre
// is wherever the court happened to put it (2026-10-06: a crop hugging the top
// of a 1080p frame left the solve 30 px off every line).
type courtFrame = {nativeWidth: int, nativeHeight: int, offsetX: float, offsetY: float}

external anyToJson: 'a => Js.Json.t = "%identity"

// POST one calibration request and pull `field` out of `data`.
let courtRequestOnce = async (
  ~operation: string,
  ~field: string,
  ~fields: string,
  ~width: int,
  ~height: int,
  ~corners: array<courtCorner>,
  ~frame: option<courtFrame>,
): result<courtResult, string> =>
  try {
    let (declared, args, variables) = switch frame {
    | Some(f) => (
        ", $nw: Int, $nh: Int, $ox: Float, $oy: Float",
        ", nativeWidth: $nw, nativeHeight: $nh, offsetX: $ox, offsetY: $oy",
        anyToJson({
          "w": width,
          "h": height,
          "c": corners,
          "nw": f.nativeWidth,
          "nh": f.nativeHeight,
          "ox": f.offsetX,
          "oy": f.offsetY,
        }),
      )
    | None => ("", "", anyToJson({"w": width, "h": height, "c": corners}))
    }
    let query =
      operation ++
      "($w: Int!, $h: Int!, $c: [CornerInput!]!" ++
      declared ++
      ") { " ++
      field ++
      "(width: $w, height: $h, corners: $c" ++
      args ++
      ") { " ++
      fields ++ " } }"
    let response = await fetch(
      base ++ "/graphql",
      {
        "method": "POST",
        "headers": {"Content-Type": "application/json"},
        "body": Js.Json.stringifyAny({"query": query, "variables": variables}),
      },
    )
    let payload: gqlEnvelope = unsafeFromJson(await response->json)
    switch payload.errors->Js.Nullable.toOption {
    | Some(errors) if errors->Array.length > 0 => Error((errors->Array.getUnsafe(0)).message)
    | _ =>
      switch payload.data->Js.Nullable.toOption->Option.flatMap(data => data->Dict.get(field)) {
      | Some(result) => Ok(unsafeFromJson(result))
      | None => Error("empty GraphQL response")
      }
    }
  } catch {
  | _ => Error("dinkhunt server unreachable at " ++ base)
  }

// With the full-frame arguments first; an analysis server that predates them
// (the user restarts it on their own schedule) rejects them as unknown, and
// the request is repeated without — the older solve, not a broken kiosk.
let courtRequest = async (~operation, ~field, ~fields, ~width, ~height, ~corners, ~frame) =>
  switch await courtRequestOnce(~operation, ~field, ~fields, ~width, ~height, ~corners, ~frame) {
  | Error(message) if frame->Option.isSome && String.includes(message, "Unknown argument") =>
    await courtRequestOnce(~operation, ~field, ~fields, ~width, ~height, ~corners, ~frame=None)
  | outcome => outcome
  }

// Persist the kiosk camera's court corners on the analysis server (it writes
// the court pkl that gets attached to every spooled clip) and solve the pose
// immediately so bad drags fail loudly here, not hours later on a clip.
let setKioskCourt = (~width, ~height, ~corners, ~frame=?) =>
  courtRequest(
    ~operation="mutation",
    ~field="setKioskCourt",
    ~fields=courtFields,
    ~width,
    ~height,
    ~corners,
    ~frame,
  )

// The same solve WITHOUT saving: live feedback while the user drags (the
// kiosk reprojects the court through the returned lens-corrected camera).
let previewKioskCourt = (~width, ~height, ~corners, ~frame=?) =>
  courtRequest(
    ~operation="query",
    ~field="previewKioskCourt",
    ~fields=courtFieldsWithCamera,
    ~width,
    ~height,
    ~corners,
    ~frame,
  )

// The court calibration for a clip the kiosk SAVES locally: the confirmed
// anchors in that clip's own pixels, solved on the analysis server and returned
// as the `<clip>.court.pkl` the offline tools (tools/ball_trails.py,
// shotfinder.py) look for beside a video. `pklBase64` is null on failure.
type courtFile = {ok: bool, message: string, pklBase64: Js.Nullable.t<string>}

let kioskCourtFile = async (~width: int, ~height: int, ~corners: array<courtCorner>): result<
  courtFile,
  string,
> =>
  try {
    let response = await fetch(
      base ++ "/graphql",
      {
        "method": "POST",
        "headers": {"Content-Type": "application/json"},
        "body": Js.Json.stringifyAny({
          "query": "query($w: Int!, $h: Int!, $c: [CornerInput!]!) { kioskCourtFile(width: $w, height: $h, corners: $c) { ok message pklBase64 } }",
          "variables": {"w": width, "h": height, "c": corners},
        }),
      },
    )
    let payload: gqlEnvelope = unsafeFromJson(await response->json)
    switch payload.errors->Js.Nullable.toOption {
    | Some(errors) if errors->Array.length > 0 => Error((errors->Array.getUnsafe(0)).message)
    | _ =>
      switch payload.data
      ->Js.Nullable.toOption
      ->Option.flatMap(data => data->Dict.get("kioskCourtFile")) {
      | Some(result) => Ok(unsafeFromJson(result))
      | None => Error("empty GraphQL response")
      }
    }
  } catch {
  | _ => Error("dinkhunt server unreachable at " ++ base)
  }

// ── Test mode (fixed clip, no camera needed) ─────────────────────────────────

let testClipName = "test_challenge.mov"

// Pixel size of a blob-backed video, probed off-DOM; (0, 0) when unreadable.
let urlVideoSize: string => promise<(int, int)> = %raw(`(url) => new Promise((resolve) => {
  const v = document.createElement('video');
  v.preload = 'metadata';
  v.onloadedmetadata = () => resolve([v.videoWidth | 0, v.videoHeight | 0]);
  v.onerror = () => resolve([0, 0]);
  v.src = url;
})`)

// Duration of a blob-backed video, probed off-DOM.
let urlDuration: string => promise<float> = %raw(`(url) => new Promise((resolve) => {
  const v = document.createElement('video');
  v.preload = 'metadata';
  v.onloadedmetadata = () => resolve(isFinite(v.duration) ? v.duration : 0);
  v.onerror = () => resolve(0);
  v.src = url;
})`)

@send external blob: response => promise<CaptureSession.blob> = "blob"

// The fixed test clip the analysis server holds at its repo root — used by
// the kiosk's test mode when no live camera/buffer exists. Analysis runs
// server-side against the SAME file by name, so nothing is uploaded.
let fetchTestClip = async (): result<CaptureSession.blob, string> =>
  try {
    let response = await fetch(base ++ "/testclip", {"method": "GET"})
    if response->ok {
      Ok(await response->blob)
    } else {
      Error("No test clip on the server — put test_challenge.mov in the dinkhunt repo root.")
    }
  } catch {
  | _ => Error("dinkhunt server unreachable at " ++ base)
  }

let testChallengeAnalysis = (): promise<result<challengeAnalysis, string>> =>
  challengeAnalysis(testClipName)


// ── Live analysis stream (auto-clip + instant Challenge) ────────────────────
//   POST /stream   one ring segment (whole GOPs, native frames) with the
//                  session id, its first frame's stream time and the court
//                  crop; the server replies with the rally heat and, when a
//                  heated rally has died down, the span to clip.

type clipSpan = {start: float, end: float}
// The rally in play: when it started, its heat so far, and the span kept of it
// so far (a host holds that footage while it plays; absent from older servers).
type rallyInPlay = {start: float, heat: float, keep?: clipSpan}
// A rally that ended with this reply, scored whole: `hot` ones are auto-clips,
// every one is a Record-Rallies segment; `keep` is its padded span.
type endedRally = {start: float, end: float, heat: float, hot: bool, keep: clipSpan}
// A ground bounce that settled with this reply, and the span its review shows.
type bounceCall = {t: float, start: float, end: float}
type streamReply = {
  heat: float, // the rally in play's heat, 0..1 (0 in dead time)
  avg: float, // = heat (the rally is scored whole)
  threshold: float, // the heat a rally needs to be clipped (the sensitivity)
  phase: string, // "idle" | "rally" | "hot"
  exchanges: int,
  speed: Js.Nullable.t<float>, // m/s
  rally?: Js.Nullable.t<rallyInPlay>, // all stream-clock seconds
  rallies?: array<endedRally>,
  bounces?: array<bounceCall>,
  clip: Js.Nullable.t<clipSpan>, // the first hot ended rally's keep (servers before `rallies`)
  processing_s: float,
}
type streamError = {error: string}

let streamSegment = async (
  blob: CaptureSession.blob,
  ~session: string,
  ~t0: float,
  ~crop: option<ClipCrop.rect>,
  ~threshold: option<float>, // the auto-clip sensitivity; None: the server's
): result<streamReply, string> =>
  try {
    let cropParam = switch crop {
    | Some(r) =>
      "&crop=" ++ [r.x, r.y, r.width, r.height]->Array.map(v => Int.toString(v))->Array.join(",")
    | None => ""
    }
    let response = await fetch(
      base ++
      "/stream?session=" ++
      session ++
      "&t0=" ++
      t0->Float.toString ++
      cropParam ++
      threshold->Option.mapOr("", value => "&threshold=" ++ value->Float.toString),
      {"method": "POST", "headers": {"Content-Type": "video/mp4"}, "body": blob},
    )
    if response->ok {
      Ok(unsafeFromJson(await response->json))
    } else {
      let body: streamError = unsafeFromJson(await response->json)
      Error(body.error)
    }
  } catch {
  | _ => Error("dinkhunt server unreachable at " ++ base)
  }

type challengeStreamGqlData = {challengeStream: challengeAnalysis}
type challengeStreamGqlResponse = {
  data: Js.Nullable.t<challengeStreamGqlData>,
  errors: Js.Nullable.t<array<gqlError>>,
}

// A Challenge over [start, end] of the live stream (stream-clock seconds) —
// answered from detections already made, no upload or sweep. Result times are
// real seconds from ``start`` (frameTimes empty: identity timeline).
let challengeStreamAnalysis = async (~session: string, ~start: float, ~end_: float): result<
  challengeAnalysis,
  string,
> =>
  try {
    let query = "query($s: String!, $a: Float!, $b: Float!) { challengeStream(session: $s, start: $a, end: $b) { width height fps bounces { i t frame world pixel footprint } paths { t x y } frameTimes } }"
    let response = await fetch(
      base ++ "/graphql",
      {
        "method": "POST",
        "headers": {"Content-Type": "application/json"},
        "body": Js.Json.stringifyAny({"query": query, "variables": {"s": session, "a": start, "b": end_}}),
      },
    )
    let payload: challengeStreamGqlResponse = unsafeFromJson(await response->json)
    switch payload.errors->Js.Nullable.toOption {
    | Some(errors) if errors->Array.length > 0 => Error((errors->Array.getUnsafe(0)).message)
    | _ =>
      switch payload.data->Js.Nullable.toOption {
      | Some(data) => Ok(data.challengeStream)
      | None => Error("empty GraphQL response")
      }
    }
  } catch {
  | _ => Error("dinkhunt server unreachable at " ++ base)
  }

