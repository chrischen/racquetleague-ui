%%raw("import { t } from '@lingui/macro'")
// Court calibration overlay for the kiosk — mirrors the python drag-to-fit UI
// (main.py court / lib.court_calib.manual_court_fit):
//
// - EVERY ground landmark is a draggable handle. Dragging one ANCHORS it;
//   the court fit re-solves live and the un-anchored handles plus the full
//   court wireframe ride the fit (python: "follows the fit; drag to anchor").
// - Any >= 4 anchors define a full perspective homography — so a court whose
//   baselines are cropped out of frame calibrates from the KITCHEN points
//   alone, exactly like the python picker (tpbt was calibrated that way).
//   With 1-3 anchors the default quad just translates (a cheap stand-in for
//   python's translate/similarity/affine ladder — full perspective needs 4).
// - Confirm sends only the ANCHORED points as seeds; the server solves the
//   pose with the same code path as `main.py court` accept.
//
// Coordinates are NATIVE video pixels throughout (the space clips are muxed
// in); the SVG carries a native-pixel viewBox over the letterboxed video, so
// drags map through one rect transform.

// The court model, fits, crop, payload, lens projection and stored corners
// (re-exported, so KioskCourtCalib.courtFit etc. keep working).
include KioskCourt

type domRect = {left: float, top: float, width: float, height: float}
@send external getBoundingClientRect: Dom.element => domRect = "getBoundingClientRect"

// ── Loupe + reticle plumbing (ported from the labeler's court annotator) ──────
// Handles are reticles (thin ring, four ticks that stop short of the centre,
// a 1 px dot) so the pixel being placed is never covered — and on a touch
// kiosk the finger covers it anyway, so selecting/dragging a handle opens a
// 240 px magnifier of the LIVE frame in a corner, with the fitted court lines,
// the native pixel outline and a gap crosshair at the exact sub-pixel point.

let loupeStorageKey = "kiosk.loupeZoom"
let loupeCss = 240. // CSS px, square — at most: a short screen gets a smaller one
// What the magnifier's panel adds below and around its square (its zoom row,
// its Keep/Hidden/Reset row, borders and the margins above and below): the
// square shrinks so the whole panel fits the frame's height (measured: on a
// phone held sideways the rows sat below the screen).
let loupeChrome = 104.
let loupeMin = 120.
let zoomSteps = [4., 6., 8., 12., 16.]

let loadZoom = () =>
  getStoredItem(loupeStorageKey)
  ->Nullable.toOption
  ->Option.flatMap(Float.fromString)
  ->Option.getOr(8.)

// The next/previous zoom step from the nearest step to `zoom`.
let stepZoom = (zoom: float, direction: int) => {
  let nearest = zoomSteps->Array.reduceWithIndex(0, (best, z, i) =>
    Math.abs(z -. zoom) < Math.abs(zoomSteps->Array.getUnsafe(best) -. zoom) ? i : best
  )
  let next = Math.Int.max(0, Math.Int.min(zoomSteps->Array.length - 1, nearest + direction))
  zoomSteps->Array.getUnsafe(next)
}

// ── Fine adjustment ───────────────────────────────────────────────────────────
// The labeler's steps (⇧arrow = 1 px, ⌥⇧arrow = ¼ px), here also as arrows on
// the loupe; and a drag inside the loupe, which pans the magnified frame under
// its fixed crosshair.

type nudge = Left | Right | Up | Down

let nudgeStep = (~fine: bool) => fine ? 0.25 : 1.

let nudgeDelta = (direction: nudge, step: float) =>
  switch direction {
  | Left => (-.step, 0.)
  | Right => (step, 0.)
  | Up => (0., -.step)
  | Down => (0., step)
  }

// The loupe shows `zoom` CSS px per native px and keeps its crosshair still:
// the frame follows the finger 1:1, so the point moves the other way by the
// finger's travel over the zoom.
let loupeDragDelta = ((dx, dy): (float, float), ~zoom: float) => (-.dx /. zoom, -.dy /. zoom)

// A handle put at (x, y) native px, kept inside the frame: anchored — a hidden
// one stays hidden — whether it was dragged, nudged or panned in the loupe.
let movedTo = (
  placed: array<placedAnchor>,
  name: string,
  (x, y): (float, float),
  ~nativeW: float,
  ~nativeH: float,
) => {
  let x = Math.max(0., Math.min(nativeW, x))
  let y = Math.max(0., Math.min(nativeH, y))
  switch placed->Array.find(a => a.name == name) {
  | Some(_) =>
    placed->Array.map(a =>
      a.name == name
        ? {...a, x, y, state: stateOf(a) == occludedState ? occludedState : anchoredState}
        : a
    )
  | None => placed->Array.concat([{name, x, y, state: anchoredState}])
  }
}

// A mark taken off: the handle goes back to riding the fit (the labeler's
// un-anchor).
let unanchored = (placed: array<placedAnchor>, name: string) => placed->Array.filter(a => a.name != name)

// A handle's drag moves it by the finger's travel (screen px; `scale` = native
// px per screen px) from where it was — never to where the finger landed on
// its generous touch target — and only once the finger has gone past a tap's
// slop, so a tap selects a handle without moving it.
let dragSlop = 8.
let pastSlop = ((dx, dy): (float, float)) => Math.hypot(dx, dy) >= dragSlop
let draggedTo = (~from as (x, y): (float, float), ~delta as (dx, dy): (float, float), ~scale: float) => (
  x +. dx *. scale,
  y +. dy *. scale,
)

// A handle moved by (dx, dy) from where it is: its placed position, else where
// the fit puts it (`from`).
let nudged = (
  placed: array<placedAnchor>,
  name: string,
  ~from: (float, float),
  (dx, dy): (float, float),
  ~nativeW: float,
  ~nativeH: float,
) => {
  let (x, y) = placed->Array.find(a => a.name == name)->Option.mapOr(from, a => (a.x, a.y))
  movedTo(placed, name, (x +. dx, y +. dy), ~nativeW, ~nativeH)
}

@val @scope("window") external devicePixelRatio: float = "devicePixelRatio"
@val external requestAnimationFrame: (float => unit) => int = "requestAnimationFrame"
@val external cancelAnimationFrame: int => unit = "cancelAnimationFrame"

type keyEvent = {key: string, altKey: bool}
@send external preventKeyDefault: keyEvent => unit = "preventDefault"
@val @scope("window")
external addKeyListener: (@as("keydown") _, keyEvent => unit) => unit = "addEventListener"
@val @scope("window")
external removeKeyListener: (@as("keydown") _, keyEvent => unit) => unit = "removeEventListener"
@val @scope("window")
external addResizeListener: (@as("resize") _, unit => unit) => unit = "addEventListener"
@val @scope("window")
external removeResizeListener: (@as("resize") _, unit => unit) => unit = "removeEventListener"

// Canvas 2D, only what the loupe needs.
type ctx2d
@send external getContext2d: (Dom.element, @as("2d") _) => Nullable.t<ctx2d> = "getContext"
@set external setCanvasWidth: (Dom.element, int) => unit = "width"
@set external setCanvasHeight: (Dom.element, int) => unit = "height"
@set external setImageSmoothing: (ctx2d, bool) => unit = "imageSmoothingEnabled"
@set external setFillStyle: (ctx2d, string) => unit = "fillStyle"
@set external setStrokeStyle: (ctx2d, string) => unit = "strokeStyle"
@set external setLineWidth: (ctx2d, float) => unit = "lineWidth"
@set external setFont: (ctx2d, string) => unit = "font"
@send external setLineDash: (ctx2d, array<float>) => unit = "setLineDash"
@send external fillRect: (ctx2d, float, float, float, float) => unit = "fillRect"
@send
external drawImageCrop: (
  ctx2d,
  Dom.element,
  float,
  float,
  float,
  float,
  float,
  float,
  float,
  float,
) => unit = "drawImage"
@send external beginPath: ctx2d => unit = "beginPath"
@send external ctxMoveTo: (ctx2d, float, float) => unit = "moveTo"
@send external ctxLineTo: (ctx2d, float, float) => unit = "lineTo"
@send external strokePath: ctx2d => unit = "stroke"
@send external fillPath: ctx2d => unit = "fill"
@send external arc: (ctx2d, float, float, float, float, float) => unit = "arc"
@send external fillText: (ctx2d, string, float, float) => unit = "fillText"

// The hidden live-frame source the loupe crops from.
@set external setMuted: (Dom.element, bool) => unit = "muted"
@set external setPlaysInline: (Dom.element, bool) => unit = "playsInline"
@send external playVideo: Dom.element => promise<unit> = "play"

let isSelfTarget: ReactEvent.Pointer.t => bool = %raw(`e => e.target === e.currentTarget`)
// Sub-pixel pointer position, and keeping a drag's pointer while it leaves the element.
let pointerX: ReactEvent.Pointer.t => float = %raw(`e => e.clientX`)
let pointerY: ReactEvent.Pointer.t => float = %raw(`e => e.clientY`)
let capturePointer: ReactEvent.Pointer.t => unit = %raw(`e => {
  try { e.currentTarget.setPointerCapture(e.pointerId) } catch (_) {}
}`)
// A click from the keyboard (Enter/Space), not a pointer.
let isKeyClick: ReactEvent.Mouse.t => bool = %raw(`e => e.detail === 0`)

// One JPEG of the live frame at the video's own size, for the court detector:
// waits (up to ~2 s of animation frames) for the element to have decoded a
// frame, then hands back null when it never does or encoding fails.
let grabFrame: (Dom.element, Nullable.t<Tails.frameBlob> => unit) => unit = %raw(`
  (video, done) => {
    let tries = 0;
    const go = () => {
      if (video.videoWidth > 0 && video.videoHeight > 0) {
        const canvas = document.createElement("canvas");
        canvas.width = video.videoWidth;
        canvas.height = video.videoHeight;
        canvas.getContext("2d").drawImage(video, 0, 0);
        canvas.toBlob((blob) => done(blob), "image/jpeg", 0.92);
      } else if (++tries < 120) {
        requestAnimationFrame(go);
      } else {
        done(null);
      }
    };
    go();
  }
`)

// The loupe's source element's picture size: a <video>'s decoded frame or an
// <img>'s loaded image (0 until there is one).
let sourceWidth: Dom.element => int = %raw(`el => el.videoWidth ?? el.naturalWidth ?? 0`)
let sourceHeight: Dom.element => int = %raw(`el => el.videoHeight ?? el.naturalHeight ?? 0`)

// What court setup calibrates: the page's own live feed, or a still the host
// captured (its preview is native: the page cannot read it).
type feed = Live(UserMedia.t) | Still(KioskHost.courtStill)
type grab = {name: string, start: (float, float), from: (float, float), mutable moving: bool}

type status = Idle | Saving | Failed(string)

// The live lens preview (the server's non-saving solve of the current
// anchors), tagged with the payload it was solved from.
type previewOutcome =
  | Solved(Tails.kioskCamera, string) // camera, server message
  | Rejected(string) // the server refused these anchors
  | Unavailable(string) // server down / too old / no camera
type preview = {key: string, offset: (float, float), outcome: previewOutcome}

// `toolbarHost` is where the instructions + Confirm/Reset/Skip render (via a
// portal): the page row ABOVE the video, so no control ever sits over the
// frame being calibrated. None renders no toolbar (the host mounts in the
// same commit, so that is only ever a pre-paint instant).
@react.component
let make = (
  ~feed: option<feed>,
  // The camera view this court belongs to (the kiosk camera or a saved video).
  ~view: view,
  ~toolbarHost: option<Dom.element>,
  ~onDone: unit => unit,
  // Told whether the picture must hold still: a point is in hand (selected —
  // the loupe up, a drag or a nudge) or the detector is looking at it. A feed
  // that refreshes (a host's stills) waits while it does.
  ~onHold: bool => unit=_ => (),
  // A host that follows the points as the camera moves: where they went in
  // this still, and — told the points as the user places them — it follows
  // them from there.
  ~tracked: option<array<KioskHost.trackedPoint>>=?,
  ~onPlaced: array<placedAnchor> => unit=_ => (),
) => {
  let host = KioskHostContext.use()
  let stream = switch feed {
  | Some(Live(s)) => Some(s)
  | Some(Still(_)) | None => None
  }
  let still = switch feed {
  | Some(Still(st)) => Some(st)
  | Some(Live(_)) | None => None
  }
  let (nativeW, nativeH) = switch (stream->Option.flatMap(UserMedia.videoSize), still) {
  | (Some((w, h)), _) => (w->Int.toFloat, h->Int.toFloat)
  | (None, Some(st)) => (st.width->Int.toFloat, st.height->Int.toFloat)
  | (None, None) => (1920., 1080.)
  }

  let (placed, setPlaced) = React.useState(() =>
    switch loadStoredPlaced(~view, ~width=nativeW->Float.toInt, ~height=nativeH->Float.toInt) {
    // The last confirmation, every corner unverified until dragged or kept.
    | Some(stored) => stored->Array.map(a => {...a, state: restoredState})
    | None => []
    }
  )
  let (dragging, setDragging) = React.useState(() => (None: option<string>))
  // The handle pressed: where the finger went down and where the point was;
  // `moving` once the finger has gone past a tap's slop.
  let grab: React.ref<option<grab>> = React.useRef(None)
  // A pan inside the loupe: where the finger went down and where the point was.
  let (loupeDrag, setLoupeDrag) = React.useState(() => (None: option<((float, float), (float, float))>))
  // The loupe's arrows step a quarter pixel instead of one.
  let (fine, setFine) = React.useState(() => false)
  // Ends an arrow's hold-to-repeat.
  let stopRepeat = React.useRef(() => ())
  // The keyboard reaches the selected handle through this (its listener is
  // made once per zoom; this is set each render).
  let keyNudge = React.useRef((_: nudge, ~fine as _: bool) => ())
  let keyRemove = React.useRef(() => ())
  let (saveStatus, setSaveStatus) = React.useState(() => Idle)
  // The court detector's pass: running, and what it said (shown in the
  // message slot; a silent pass says nothing when it finds no court).
  let (suggesting, setSuggesting) = React.useState(() => false)
  let (suggestNote, setSuggestNote) = React.useState(() => (None: option<string>))
  let containerRef = React.useRef(Nullable.null)
  // The handle under inspection: set on touch, kept after release so the
  // loupe stays up for fine adjustment; cleared by tapping empty court or ×.
  let (selected, setSelected) = React.useState(() => (None: option<string>))
  let (zoom, setZoomState) = React.useState(() => loadZoom())
  let setZoom = (z: float) => {
    let z = Math.max(4., Math.min(16., z))
    setZoomState(_ => z)
    setStoredItem(loupeStorageKey, Float.toString(z))
  }
  // Rendered px per native px: reticle geometry is specified in SCREEN px
  // (thin ring, 3 px tick gap) and the SVG lives in a native-px viewBox.
  let (screenScale, setScreenScale) = React.useState(() => 1.)
  let (containerH, setContainerH) = React.useState(() => 0.)
  let loupeSize = containerH > 0. ? Math.max(loupeMin, Math.min(loupeCss, containerH -. loupeChrome)) : loupeCss
  let loupeCanvasRef = React.useRef(Nullable.null)
  let loupeVideoRef = React.useRef(Nullable.null)

  // The staged fit (see courtFit): the court stays put until the anchors
  // actually determine it.
  let courtState = courtFit(placed, ~nativeW, ~nativeH)
  let fit = courtState.h

  // ── Tap to place ───────────────────────────────────────────────────────────
  // Until the anchors give the full fit there is no court to refine: points
  // are placed one at a time — picked on the court diagram, then tapped in
  // the picture. The point in hand is the one picked, else the next in order.
  let placing = courtState.stage != Perspective
  let (picked, setPicked) = React.useState(() => (None: option<string>))
  let current = placing ? picked->Option.orElse(nextToPlace(placed)) : None
  // The diagram sits on the left of the picture, or the right when the court's
  // points are under it there.
  let (diagramRight, setDiagramRight) = React.useState(() => false)
  // What is placed now, for the detector's quiet pass to see when it answers.
  let placedNow = React.useRef(placed)
  placedNow.current = placed

  // ── Live lens preview ──────────────────────────────────────────────────────
  // Once the full fit exists, each settled drag asks the analysis server to
  // solve pose + lens (without saving) and reprojects the court through the
  // result — the bent lines are the visual proof the correction fits.
  let payload = solvePayload(placed, ~nativeW=nativeW->Float.toInt, ~nativeH=nativeH->Float.toInt)
  let currentKey = payloadKey(payload)
  let (preview, setPreview) = React.useState(() => (None: option<preview>))
  let (previewPending, setPreviewPending) = React.useState(() => false)
  let isDragging = dragging->Option.isSome || loupeDrag->Option.isSome
  let holding = selected->Option.isSome || isDragging || suggesting
  React.useEffect1(() => {
    onHold(holding)
    None
  }, [holding])

  // ── Points followed as the camera moves ───────────────────────────────────
  // Where tracking last left the points: a change from these is the user's.
  // Points restored from a confirmed court count as followed from the start
  // (the host keeps following that court's marks; after a camera move they
  // arrive where it finds them): only a touch starts setup's own tracking.
  let followed = React.useRef(placed->Array.length > 0 ? Some(placed) : None)
  // The points tracking has carried since the user last placed them: they
  // still solve the court, but are not the user's marks on this frame.
  let (carried, setCarried) = React.useState(() => ([]: array<string>))
  // A still that says where the points went: they move there.
  React.useEffect1(() => {
    switch tracked {
    | Some(points) if points->Array.length > 0 && !holding => {
        // Only the points the host was asked to follow: what else it reports
        // under a point's name is another court's mark (the confirmed court's,
        // still followed while a suggestion waits to be checked).
        let at = (a: placedAnchor) => isFollowed(a) ? points->Array.find(p => p.name == a.name) : None
        let next = placed->Array.map(a => at(a)->Option.mapOr(a, p => {...a, x: p.x, y: p.y}))
        let moved =
          placed->Array.filterMap(a => at(a)->Option.flatMap(p => p.x != a.x || p.y != a.y ? Some(a.name) : None))
        followed.current = Some(next)
        setPlaced(_ => next)
        if moved->Array.length > 0 {
          setCarried(c => c->Array.concat(moved->Array.filter(n => !(c->Array.includes(n)))))
        }
      }
    | _ => ()
    }
    None
  }, [tracked])
  // The user's own changes, once nothing is in hand: followed from this still
  // on, and the points they touched are theirs again.
  React.useEffect2(() => {
    if !holding {
      switch followed.current {
      | Some(last) if last == placed => ()
      | before => {
          let was = before->Option.getOr([])
          let touched = placed->Array.filter(a => !(was->Array.some(b => b == a)))->Array.map(a => a.name)
          setCarried(c => c->Array.filter(n => !(touched->Array.includes(n))))
          followed.current = Some(placed)
          onPlaced(placed)
        }
      }
    }
    None
  }, (placed, holding))
  let wantsPreview = courtState.stage == Perspective && !isDragging
  React.useEffect3(() => {
    let upToDate = preview->Option.mapOr(false, p => p.key == currentKey)
    if wantsPreview && !upToDate {
      let cancelled = ref(false)
      setPreviewPending(_ => true)
      let requested = payload
      let key = currentKey
      // Debounced: settle on the anchors before spending a ~0.3 s solve.
      let timer = setTimeout(() => {
        let run = async () => {
          let outcome = switch await host.court.preview(
            ~width=requested.width,
            ~height=requested.height,
            ~corners=requested.corners,
            ~frame=Some(requested.frame),
          ) {
          | Ok(result) =>
            switch (result.ok, result.camera->Option.flatMap(Nullable.toOption)) {
            | (true, Some(camera)) => Solved(camera, result.message)
            | (true, None) => Unavailable("the analysis server sent no camera")
            | (false, _) => Rejected(result.message)
            }
          | Error(message) =>
            Unavailable(
              String.includes(message, "Cannot query field")
                ? "restart the analysis server to enable it"
                : message,
            )
          }
          if !cancelled.contents {
            setPreview(_ => Some({key, offset: requested.offset, outcome}))
            setPreviewPending(_ => false)
          }
        }
        run()->ignore
      }, 350)
      Some(
        () => {
          cancelled := true
          clearTimeout(timer)
          setPreviewPending(_ => false)
        },
      )
    } else {
      None
    }
  }, (currentKey, wantsPreview, courtState.stage))

  // The lens camera, only while it matches the anchors on screen.
  let lens = switch preview {
  | Some({key, offset, outcome: Solved(camera, _)}) if key == currentKey && !isDragging =>
    Some((camera, offset))
  | _ => None
  }
  let lensPoint = (name: string) =>
    lens->Option.flatMap(((camera, (ox, oy))) =>
      lensProject(camera, worldOf(name))->Option.map(((x, y)) => (x +. ox, y +. oy))
    )
  // Anchored handles sit where the user put them; inferred ones follow the
  // lens-corrected reprojection when there is one, else the straight fit.
  let positionOf = (name: string) =>
    switch (lens, placed->Array.some(a => a.name == name)) {
    | (Some(_), false) => lensPoint(name)
    | _ => handlePosition(courtState, placed, name)
    }
  // Court lines as polylines: lens-corrected curves when available.
  let courtPolylines = () =>
    switch lens {
    | Some((camera, offset)) =>
      segments->Array.flatMap(segment => lensPolylines(camera, ~offset, segment))
    | None =>
      segments->Array.filterMap(((wa, wb)) =>
        projectSegment(fit, wa, wb)->Option.map(((pa, pb)) => [pa, pb])
      )
    }
  let suggested = lensSuggestions(courtState, placed, ~nativeW, ~nativeH)

  let contentBox = (rect: domRect) => {
    let scale = Math.min(rect.width /. nativeW, rect.height /. nativeH)
    let w = nativeW *. scale
    let h = nativeH *. scale
    (rect.left +. (rect.width -. w) /. 2., rect.top +. (rect.height -. h) /. 2., w, h)
  }

  React.useEffect1(() => {
    let measure = () =>
      switch containerRef.current->Nullable.toOption {
      | Some(el) => {
          let rect = el->getBoundingClientRect
          let (_, _, w, _) = contentBox(rect)
          if w > 0. {
            setScreenScale(_ => w /. nativeW)
          }
          setContainerH(_ => rect.height)
        }
      | None => ()
      }
    measure()
    addResizeListener(measure)
    Some(() => removeResizeListener(measure))
  }, [nativeW])

  // The loupe's own copy of the camera feed (drawing from the visible player
  // would couple this overlay to its DOM); 1 px and transparent, but present
  // so every engine keeps decoding it.
  React.useEffect1(() => {
    switch (loupeVideoRef.current->Nullable.toOption, stream) {
    | (Some(video), Some(source)) => {
        video->setMuted(true)
        video->setPlaysInline(true)
        video->UserMedia.setSrcObject(Nullable.make(source))
        video->playVideo->Promise.catch(_ => Promise.resolve())->ignore
      }
    | _ => ()
    }
    None
  }, [stream])

  // Ask the court detector for this frame's court. Its points arrive in the
  // `auto` state (violet AI): each must be kept or dragged, like a restored
  // one. A quiet pass (the screen opening with nothing restored) shows no
  // message when nothing is found; the Suggest button always reports.
  let suggest = (~quiet: bool) =>
    switch loupeVideoRef.current->Nullable.toOption {
    | None => ()
    | Some(video) => {
        setSuggesting(_ => true)
        if !quiet {
          setSuggestNote(_ => Some(Lingui.UtilString.t`Detecting the court…`))
        }
        // A still is the host's own frame (and an asset-protocol image would
        // taint a canvas): the host runs the detector on it. A live feed's
        // frame is grabbed here.
        let grab = done => still->Option.isSome ? done(Nullable.null) : grabFrame(video, done)
        grab(blob => {
          let run = async () => {
            let outcome = switch (blob->Nullable.toOption, still) {
            | (Some(frame), _) => await host.court.suggest(Some(frame))
            | (None, Some(_)) => await host.court.suggest(None)
            | (None, None) => Error(Lingui.UtilString.t`No camera frame to detect on`)
            }
            switch outcome {
            // A quiet pass that answers after the user began placing points
            // leaves them be.
            | Ok(_) if quiet && placedNow.current->Array.length > 0 => ()
            | Ok(r) if r.ok && r.found && r.confidence != "low" => {
                // The detector saw the video's own frame; scale to the native
                // size the overlay works in should they ever differ.
                let sx = r.width > 0 ? nativeW /. Int.toFloat(r.width) : 1.
                let sy = r.height > 0 ? nativeH /. Int.toFloat(r.height) : 1.
                setPlaced(_ =>
                  r.points->Array.map(p => {name: p.name, x: p.x *. sx, y: p.y *. sy, state: autoState})
                )
                setSelected(_ => None)
                setSuggestNote(_ => Some(r.message))
              }
            | Ok(r) => setSuggestNote(_ => quiet ? None : Some(r.ok ? r.message : Lingui.UtilString.t`Court suggestion failed`))
            | Error(message) => setSuggestNote(_ => quiet ? None : Some(message))
            }
            setSuggesting(_ => false)
          }
          run()->ignore
        })
      }
    }

  // The initial suggested pass: a screen that opens with nothing restored
  // asks the detector once, quietly — on the first still, not on each
  // refreshed one. (Keyed by the stream and whether a still has come:
  // callers build `feed` afresh each render.)
  let hasStill = still->Option.isSome
  React.useEffect2(() => {
    if placed->Array.length == 0 && feed->Option.isSome {
      suggest(~quiet=true)
    }
    None
  }, (stream, hasStill))

  // [ and ] step the zoom (desktop) and the arrow keys nudge the selected
  // handle (⌥ for a quarter pixel); the loupe carries the same as buttons.
  React.useEffect1(() => {
    let arrow = (event: keyEvent, direction: nudge) => {
      preventKeyDefault(event)
      keyNudge.current(direction, ~fine=event.altKey)
    }
    let onKey = (event: keyEvent) =>
      switch event.key {
      | "[" => setZoom(stepZoom(zoom, -1))
      | "]" => setZoom(stepZoom(zoom, 1))
      | "ArrowLeft" => arrow(event, Left)
      | "ArrowRight" => arrow(event, Right)
      | "ArrowUp" => arrow(event, Up)
      | "ArrowDown" => arrow(event, Down)
      | "Backspace" | "Delete" => {
          preventKeyDefault(event)
          keyRemove.current()
        }
      | _ => ()
      }
    addKeyListener(onKey)
    Some(() => removeKeyListener(onKey))
  }, [zoom])

  // The pressed handle follows the finger's travel (once past the slop).
  let dragBy = (g: grab, clientX: float, clientY: float) =>
    switch containerRef.current->Nullable.toOption {
    | Some(el) => {
        let delta = (clientX -. fst(g.start), clientY -. snd(g.start))
        if g.moving || pastSlop(delta) {
          if !g.moving {
            g.moving = true
            setDragging(_ => Some(g.name))
          }
          let (_, _, bw, _) = contentBox(getBoundingClientRect(el))
          let point = draggedTo(~from=g.from, ~delta, ~scale=nativeW /. Math.max(bw, 1.))
          setPlaced(previous => previous->movedTo(g.name, point, ~nativeW, ~nativeH))
        }
      }
    | None => ()
    }
  let release = () => {
    grab.current = None
    setDragging(_ => None)
  }

  // A nudge anchors the handle where it lands, as a drag does.
  let nudge = (name: string, direction: nudge, ~fine: bool) =>
    positionOf(name)->Option.forEach(from =>
      setPlaced(previous =>
        previous->nudged(name, ~from, nudgeDelta(direction, nudgeStep(~fine)), ~nativeW, ~nativeH)
      )
    )
  // An arrow held down repeats (after a beat, ~14 steps a second).
  let startNudge = (name: string, direction: nudge) => {
    stopRepeat.current()
    nudge(name, direction, ~fine)
    let repeat = ref(None)
    let delay = setTimeout(() => repeat := Some(setInterval(() => nudge(name, direction, ~fine), 70)), 400)
    stopRepeat.current = () => {
      clearTimeout(delay)
      repeat.contents->Option.forEach(clearInterval)
    }
  }
  React.useEffect0(() => Some(() => stopRepeat.current()))
  keyNudge.current = (direction, ~fine) => selected->Option.forEach(name => nudge(name, direction, ~fine))
  // ⌫ / Delete takes the selected handle's mark off (the loupe's Reset).
  // Without the full fit left, the point goes back to the diagram to be placed
  // again: nothing to keep under the magnifier.
  let remove = (name: string) => {
    let next = placed->unanchored(name)
    setPlaced(_ => next)
    if courtFit(next, ~nativeW, ~nativeH).stage != Perspective {
      setSelected(_ => None)
    }
  }
  keyRemove.current = () => selected->Option.forEach(remove)

  let confirm = () => {
    setSaveStatus(_ => Saving)
    let run = async () => {
      // The same payload the live preview solves (see solvePayload), but a
      // point tracking carried is no mark of the user's on this frame: sent as
      // restored, it solves the court and makes no training label.
      let {width, height, corners, frame} = payload
      let corners = corners->Array.map(c =>
        switch c.state->Option.getOr(anchoredState) {
        | state if carried->Array.includes(c.name) && (state == anchoredState || state == occludedState) => {
            ...c,
            state: restoredState,
          }
        | _ => c
        }
      )
      switch await host.court.confirm(~width, ~height, ~corners, ~frame=Some(frame)) {
      | Ok(result) if result.ok => {
          storePlaced(~view, ~width=nativeW->Float.toInt, ~height=nativeH->Float.toInt, placed)
          setSaveStatus(_ => Idle)
          onDone()
        }
      | Ok(result) => setSaveStatus(_ => Failed(result.message))
      | Error(message) => setSaveStatus(_ => Failed(message))
      }
    }
    run()->ignore
  }

  // Draw one loupe frame: a pixelated crop of the live frame around (x, y),
  // the fitted court lines dashed through it, the native pixel the point
  // falls in, and a gap crosshair meeting at the exact sub-pixel position.
  let drawLoupe = (name: string, x: float, y: float) =>
    switch (loupeCanvasRef.current->Nullable.toOption, loupeVideoRef.current->Nullable.toOption) {
    | (Some(canvas), Some(video)) if video->sourceWidth > 0 => {
        let dpr = Math.min(2., devicePixelRatio)
        let cs = loupeSize *. dpr
        canvas->setCanvasWidth(Float.toInt(cs))
        canvas->setCanvasHeight(Float.toInt(cs))
        switch canvas->getContext2d->Nullable.toOption {
        | None => ()
        | Some(ctx) => {
            let z = zoom *. dpr // loupe px per native px
            let half = cs /. 2. /. z // native px from centre to edge
            let sx = x -. half
            let sy = y -. half
            // The source may report a different size than the calibration's
            // native frame; map native → source px.
            let kx = Int.toFloat(video->sourceWidth) /. nativeW
            let ky = Int.toFloat(video->sourceHeight) /. nativeH
            ctx->setFillStyle("#111")
            ctx->fillRect(0., 0., cs, cs)
            ctx->setImageSmoothing(false)
            ctx->drawImageCrop(video, sx *. kx, sy *. ky, 2. *. half *. kx, 2. *. half *. ky, 0., 0., cs, cs)
            let toLoupe = ((px, py): (float, float)) => ((px -. sx) *. z, (py -. sy) *. z)
            let line = (x1, y1, x2, y2) => {
              ctx->beginPath
              ctx->ctxMoveTo(x1, y1)
              ctx->ctxLineTo(x2, y2)
              ctx->strokePath
            }
            // The fitted court lines through this neighbourhood — only once
            // there IS a fit; the default court's lines would just mislead.
            // Lens-corrected curves when the preview has them (drawn solid —
            // they are what the analysis will use), else the straight fit.
            if courtState.stage != Unfitted {
              ctx->setStrokeStyle("rgba(190, 242, 100, 0.8)")
              ctx->setLineWidth(1. *. dpr)
              ctx->setLineDash(lens->Option.isSome ? [] : [4. *. dpr, 4. *. dpr])
              courtPolylines()->Array.forEach(polyline =>
                polyline->Array.forEachWithIndex((point, i) =>
                  if i > 0 {
                    let (x1, y1) = toLoupe(polyline->Array.getUnsafe(i - 1))
                    let (x2, y2) = toLoupe(point)
                    line(x1, y1, x2, y2)
                  }
                )
              )
              ctx->setLineDash([])
            }
            // The native pixel the point falls in, outlined.
            let (qx, qy) = toLoupe((Math.floor(x), Math.floor(y)))
            ctx->setStrokeStyle("rgba(255, 255, 255, 0.55)")
            ctx->setLineWidth(1. *. dpr)
            ctx->beginPath
            ctx->ctxMoveTo(qx, qy)
            ctx->ctxLineTo(qx +. z, qy)
            ctx->ctxLineTo(qx +. z, qy +. z)
            ctx->ctxLineTo(qx, qy +. z)
            ctx->ctxLineTo(qx, qy)
            ctx->strokePath
            // Gap crosshair (halo, then colour) and a 1 px dot at the point.
            let c = cs /. 2.
            let gap = 7. *. dpr
            ctx->setStrokeStyle("rgba(0, 0, 0, 0.65)")
            ctx->setLineWidth(3. *. dpr)
            line(0., c, c -. gap, c)
            line(c +. gap, c, cs, c)
            line(c, 0., c, c -. gap)
            line(c, c +. gap, c, cs)
            ctx->setStrokeStyle("#bef264")
            ctx->setLineWidth(1. *. dpr)
            line(0., c, c -. gap, c)
            line(c +. gap, c, cs, c)
            line(c, 0., c, c -. gap)
            line(c, c +. gap, c, cs)
            ctx->setFillStyle("#bef264")
            ctx->beginPath
            ctx->arc(c, c, 1. *. dpr, 0., Math.Constants.pi *. 2.)
            ctx->fillPath
            // Caption: landmark, coordinates to a tenth of a pixel, zoom.
            let caption =
              anchorLabel(name) ++
              "  " ++
              Float.toFixed(x, ~digits=1) ++
              ", " ++
              Float.toFixed(y, ~digits=1) ++
              "  ×" ++
              Float.toString(zoom)
            ctx->setFont(Float.toString(11. *. dpr) ++ "px ui-monospace, monospace")
            ctx->setFillStyle("rgba(0, 0, 0, 0.75)")
            ctx->fillRect(0., cs -. 18. *. dpr, cs, 18. *. dpr)
            ctx->setFillStyle("#eeeeee")
            ctx->fillText(caption, 6. *. dpr, cs -. 5. *. dpr)
          }
        }
      }
    | _ => ()
    }

  // The loupe follows the live feed: redraw every animation frame while a
  // handle is selected (placed/zoom/preview in the deps keep the closure
  // current — a lens preview arriving swaps in the corrected lines).
  let loupeTarget = selected->Option.flatMap(name => positionOf(name)->Option.map(p => (name, p)))
  React.useEffect6(() => {
    switch loupeTarget {
    | None => None
    | Some((name, (x, y))) => {
        let handle = ref(None)
        let rec frame = (_: float) => {
          drawLoupe(name, x, y)
          handle := Some(requestAnimationFrame(frame))
        }
        handle := Some(requestAnimationFrame(frame))
        Some(() => handle.contents->Option.forEach(cancelAnimationFrame))
      }
    }
  }, (selected, zoom, placed, preview, isDragging, loupeSize))

  let fmt = Float.toString
  let anchored = placed->Array.length
  // Reticle geometry in NATIVE px for a screen-constant look.
  let sc = screenScale > 0. ? screenScale : 1.
  let ringR = 11. /. sc
  let strokeW = 1.5 /. sc
  let tickGap = 3. /. sc // the centre pixel stays visible
  let tickTip = ringR +. 4. /. sc
  let hitR = 26. /. sc // generous touch target, invisible
  let dotR = 0.75 /. sc
  let crop = cropRegion(placed, nativeW->Float.toInt, nativeH->Float.toInt)
  // Baselines beyond the horizon = the fit is extrapolating wildly (typical:
  // a side-of-court camera with only the four kitchen corners anchored).
  // Measured with ±3px drag jitter: the extrapolated baseline corners move
  // 415px; anchoring the two VISIBLE baseline corners cuts that to 99px,
  // while centres/net posts only reach ~270px — reach along the court's
  // length is what stabilises it, not more points on the same lines.
  let unstable =
    courtState.stage == Perspective &&
      anchors->Array.some(((name, w)) =>
        String.includes(name, "baseline") &&
        !(placed->Array.some(a => a.name == name)) &&
        projectVisible(fit, w) == None
      )

  let restoredCount = placed->Array.filter(a => stateOf(a) == restoredState)->Array.length
  let autoCount = placed->Array.filter(a => stateOf(a) == autoState)->Array.length
  let (stageLabel, hint) = switch courtState.stage {
  | Unfitted => (
      Lingui.UtilString.t`TAP POINTS · ${anchored->Int.toString} OF 4`,
      Lingui.UtilString.t`Tap a point on the court diagram, then tap where it is in the picture — roughly is fine. After 4 points the court appears, to fine-tune.`,
    )
  | Affine => (
      Lingui.UtilString.t`ROUGH FIT`,
      Lingui.UtilString.t`Tap one more point (no 3 on one line) and the court appears, to fine-tune.`,
    )
  | Perspective => (
      switch lens {
      | Some((camera, _)) if camera.k1 != 0. => Lingui.UtilString.t`FULL FIT · LENS CORRECTED`
      | _ => Lingui.UtilString.t`FULL FIT`
      },
      Lingui.UtilString.t`Drag any point to refine. Use the kitchen (NK/FK) points when the baselines are out of frame.`,
    )
  }
  // Restored corners come first: the camera may have moved since they were set.
  // Then the detector's: a machine's guess until a person vouches for it.
  let hint =
    restoredCount == 1
      ? Lingui.UtilString.t`1 point restored from last time (blue ?) — tap it, check it in the magnifier, then Keep it or drag it onto its mark.`
      : restoredCount > 1
      ? Lingui.UtilString.t`${restoredCount->Int.toString} points restored from last time (blue ?) — tap each, check it in the magnifier, then Keep it or drag it onto its mark.`
      : autoCount == 1
      ? Lingui.UtilString.t`1 point suggested by the court detector (violet AI) — tap it, check it in the magnifier, then Keep it or drag it onto its mark.`
      : autoCount > 1
      ? Lingui.UtilString.t`${autoCount->Int.toString} points suggested by the court detector (violet AI) — tap each, check it in the magnifier, then Keep it or drag it onto its mark.`
      : hint
  // Lens guidance + feedback, once the full fit exists: how many more anchors
  // the lens estimate needs, then what the server's preview solve found.
  let lensStatus: option<(string, string)> = if courtState.stage != Perspective {
    None
  } else {
    let need = lensAnchorsNeeded - anchored
    let latest = preview->Option.flatMap(p => p.key == currentKey ? Some(p.outcome) : None)
    let fitPx = (camera: Tails.kioskCamera) => Float.toFixed(camera.rmsPx, ~digits=1) ++ " px"
    Some(
      switch (need > 0, isDragging || previewPending, latest) {
      | (true, _, _) => (
          "text-amber-300",
          Lingui.UtilString.t`Lens correction needs ${lensAnchorsNeeded->Int.toString} anchors (${anchored->Int.toString} so far): anchor ${need->Int.toString} more. The amber +LENS points, near the frame edges where the lens bends lines most, help most.`,
        )
      | (false, true, _) | (false, false, None) => ("text-kiosk-muted", Lingui.UtilString.t`Lens: solving…`)
      | (false, false, Some(Solved(camera, _))) if camera.k1 != 0. => (
          "text-kiosk-accent",
          Lingui.UtilString.t`Lens corrected (k1 ${Float.toFixed(camera.k1, ~digits=3)}, fit ${fitPx(camera)}). Solid lines are the corrected court; dashed white is the uncorrected fit.`,
        )
      | (false, false, Some(Solved(camera, _))) => (
          "text-kiosk-muted",
          Lingui.UtilString.t`Lens: no correction applied — it didn't predict your anchors better than a straight-line camera (fit ${fitPx(camera)}). Wide lens? Anchor 7+ points so its centre can be fitted too.`,
        )
      | (false, false, Some(Rejected(message))) => ("text-amber-300", Lingui.UtilString.t`Lens preview: ${message}`)
      | (false, false, Some(Unavailable(message))) => (
          "text-kiosk-muted",
          Lingui.UtilString.t`Lens preview unavailable — ${message}.`,
        )
      },
    )
  }
  let toolbar =
    <div
      className="flex flex-wrap items-center gap-x-4 gap-y-2 border-2 border-kiosk-border bg-kiosk-surface px-4 py-2">
      <div className="min-w-0 flex-1">
        <p className="flex flex-wrap items-baseline gap-x-3">
          <span className="font-extrabold text-white"> {React.string(Lingui.UtilString.t`Court setup`)} </span>
          <span
            className={"font-mono text-xs font-semibold " ++ (
              courtState.stage == Perspective ? "text-kiosk-accent" : "text-amber-300"
            )}>
            {React.string(stageLabel)}
          </span>
        </p>
        // FIXED-HEIGHT text slots: this toolbar sits above the video, so any
        // change in its height moves (and rescales) the frame — measured 20 px
        // mid-drag when the lens line swapped two lines for one, putting the
        // handle 17 px off under the finger. Hint and message each keep two
        // lines whatever they say; the message slot shows the most urgent of
        // save failure > unstable fit > lens status.
        <p className="line-clamp-2 min-h-[2.5rem] text-sm text-kiosk-muted" title=hint>
          {React.string(hint)}
        </p>
        {
          let (tone, message) = switch (saveStatus, suggestNote, unstable, lensStatus) {
          | (Failed(message), _, _, _) => ("text-red-300", message)
          | (_, Some(note), _, _) => ("text-violet-200", note)
          | (_, None, true, _) => (
              "text-amber-300",
              Lingui.UtilString.t`Fit is unstable — a baseline projects beyond the horizon. Anchor any baseline corners you can see (FAR L/R or NEAR L/R).`,
            )
          | (_, None, false, Some((tone, text))) => (tone, text)
          | (_, None, false, None) => ("text-kiosk-muted", "")
          }
          <p
            className={"mt-1 line-clamp-2 min-h-[2.5rem] text-sm font-semibold " ++ tone}
            title=message>
            {React.string(message)}
          </p>
        }
      </div>
      <div className="flex shrink-0 gap-2">
        <button
          type_="button"
          disabled={saveStatus == Saving || courtState.stage != Perspective}
          onClick={_ => confirm()}
          // Fixed width: its label changes as points are placed, and a width
          // change would re-wrap the text beside it (see the slots above).
          className="flex min-h-12 w-[19rem] items-center justify-center border-2 border-kiosk-accent bg-kiosk-accent px-3 font-extrabold text-kiosk-bg transition-[background-color,transform] duration-150 ease-out active:translate-y-1 active:bg-kiosk-accentDark disabled:opacity-50">
          <span className="truncate">
            {React.string(
              saveStatus == Saving
                ? Lingui.UtilString.t`Solving pose…`
                : courtState.stage == Perspective
                ? Lingui.UtilString.t`Confirm court (${anchored->Int.toString} anchored)`
                : anchored < 4
                ? Lingui.UtilString.t`Anchor ${(4 - anchored)->Int.toString} more`
                : Lingui.UtilString.t`Need 4 not on one line`,
            )}
          </span>
        </button>
        <button
          type_="button"
          disabled=suggesting
          onClick={_ => suggest(~quiet=false)}
          className="flex min-h-12 items-center justify-center border-2 border-violet-300/70 bg-kiosk-raised px-4 font-extrabold text-violet-100 active:bg-kiosk-border disabled:opacity-50">
          {React.string(suggesting ? Lingui.UtilString.t`Detecting…` : Lingui.UtilString.t`Suggest`)}
        </button>
        <button
          type_="button"
          onClick={_ => {
            setPlaced(_ => [])
            setPicked(_ => None)
            setSelected(_ => None)
            setSuggestNote(_ => None)
          }}
          className="flex min-h-12 items-center justify-center border-2 border-kiosk-border bg-kiosk-raised px-4 font-extrabold text-white active:bg-kiosk-border">
          {React.string(Lingui.UtilString.t`Clear all`)}
        </button>
        <button
          type_="button"
          onClick={_ => onDone()}
          className="flex min-h-12 items-center justify-center border-2 border-kiosk-border bg-kiosk-raised px-4 font-extrabold text-white active:bg-kiosk-border">
          {React.string(Lingui.UtilString.t`Skip`)}
        </button>
      </div>
    </div>

  <div
    ref={ReactDOM.Ref.domRef(containerRef)}
    className="absolute inset-0 z-20 touch-none select-none"
    onPointerMove={event =>
      switch grab.current {
      | Some(g) => dragBy(g, pointerX(event), pointerY(event))
      | None => ()
      }}
    onPointerUp={_ => release()}
    onPointerCancel={_ => release()}
    onPointerLeave={_ => release()}>
    {switch still {
    | Some(st) =>
      <img
        ref={ReactDOM.Ref.domRef(loupeVideoRef)}
        src=st.url
        alt=""
        className="pointer-events-none absolute left-0 top-0 h-px w-px opacity-0"
      />
    | None =>
      <video
        ref={ReactDOM.Ref.domRef(loupeVideoRef)}
        muted=true
        playsInline=true
        autoPlay=true
        className="pointer-events-none absolute left-0 top-0 h-px w-px opacity-0"
      />
    }}
    <svg
      className="absolute inset-0 h-full w-full"
      viewBox={"0 0 " ++ fmt(nativeW) ++ " " ++ fmt(nativeH)}
      preserveAspectRatio="xMidYMid meet"
      onPointerDown={event =>
        if isSelfTarget(event) {
          // A tap on the picture puts the point in hand there (and the finger
          // may go on dragging it); with a point under the magnifier, it
          // closes the magnifier first.
          switch (selected, current, containerRef.current->Nullable.toOption) {
          | (None, Some(name), Some(el)) => {
              let start = (pointerX(event), pointerY(event))
              pointInFrame(~box=contentBox(getBoundingClientRect(el)), ~nativeW, ~nativeH, start)->Option.forEach(
                point => {
                  setPlaced(previous => previous->movedTo(name, point, ~nativeW, ~nativeH))
                  grab.current = Some({name, start, from: point, moving: false})
                  setPicked(_ => None)
                },
              )
            }
          | _ => setSelected(_ => None)
          }
        }}>
      // Court wireframe, projected through the live fit. This SVG spans the
      // whole container, letterbox bars included, so the lines sit in a nested
      // viewport the size of the video frame, which clips what runs past it.
      <svg x="0" y="0" width={fmt(nativeW)} height={fmt(nativeH)} overflow="hidden">
        {segments
        ->Array.mapWithIndex((((wa, wb)), index) =>
          // No court is drawn until the points placed give one.
          switch courtState.stage == Unfitted ? None : projectSegment(fit, wa, wb) {
          | Some(((x1, y1), (x2, y2))) =>
            <line
              key={index->Int.toString}
              className="pointer-events-none"
              x1={fmt(x1)}
              y1={fmt(y1)}
              x2={fmt(x2)}
              y2={fmt(y2)}
              stroke={lens->Option.isSome ? "#ffffff" : "#bef264"}
              strokeWidth={lens->Option.isSome ? "2" : "3"}
              // Faint dashed guide while nothing is fitted (it is just the
              // default court); dashed while rough (affine); solid when full.
              // Once the lens-corrected court is drawn below, this straight
              // fit stays as a faint white reference: where the two part
              // (toward the frame edges) is the lens correction at work.
              strokeOpacity={switch (lens, courtState.stage) {
              | (Some(_), _) => "0.4"
              | (None, Unfitted) => "0.3"
              | (None, Affine) => "0.6"
              | (None, Perspective) => "0.8"
              }}
              strokeDasharray={lens->Option.isSome
                ? "10 10"
                : courtState.stage == Perspective
                ? ""
                : "14 10"}
            />
          | None => React.null
          }
        )
        ->React.array}
        {switch lens {
        | Some(_) =>
          courtPolylines()
          ->Array.mapWithIndex((polyline, index) =>
            <polyline
              key={"lens" ++ index->Int.toString}
              points={polyline
              ->Array.map(((x, y)) => fmt(x) ++ "," ++ fmt(y))
              ->Array.join(" ")}
              fill="none"
              stroke="#bef264"
              strokeWidth="3.5"
              strokeOpacity="0.95"
              strokeLinejoin="round"
              className="pointer-events-none"
            />
          )
          ->React.array
        | None => React.null
        }}
      </svg>
      // The analysis region: what a Challenge clip is cropped to.
      {switch crop {
      | Some(r) =>
        <g>
          <rect
            x={r.x->Int.toString}
            y={r.y->Int.toString}
            width={r.width->Int.toString}
            height={r.height->Int.toString}
            fill="none"
            stroke="#ffffff"
            strokeWidth="3"
            strokeDasharray="16 12"
            strokeOpacity="0.75"
          />
          <text
            x={(r.x + 14)->Int.toString}
            y={(r.y + r.height - 14)->Int.toString}
            fill="#ffffff"
            fillOpacity="0.85"
            fontSize="22"
            fontWeight="800"
            fontFamily="monospace">
            {React.string(Lingui.UtilString.t`ANALYSIS REGION`)}
          </text>
        </g>
      | None => React.null
      }}
      // Handles are reticles: a thin ring, four ticks that stop 3 screen px
      // short of the centre, a black halo so they read on white paint, and a
      // 1 px dot at the exact point. Solid = anchored, dashed = riding the fit.
      {anchors
      ->Array.map(((name, _)) =>
        // While points are being placed only the placed ones show: the rest
        // are on the diagram, and the picture stays clear to tap.
        switch placing && !(placed->Array.some(a => a.name == name)) ? None : positionOf(name) {
        | None => React.null
        | Some((x, y)) => {
            let isPlaced = placed->Array.some(a => a.name == name)
            let isSelected = selected == Some(name)
            let placedState = placed->Array.find(a => a.name == name)->Option.map(stateOf)
            let colour = switch placedState {
            | Some(s) if s == occludedState => "#fb923c"
            | Some(s) if s == restoredState => "#93c5fd"
            | Some(s) if s == autoState => "#c4b5fd"
            | _ => "#bef264"
            }
            let dash = switch placedState {
            | None => fmt(5. /. sc)
            | Some(s) if s == occludedState => fmt(2. /. sc)
            | Some(_) => ""
            }
            let tick = (dx: float, dy: float, key: string, halo: bool) =>
              <line
                key={key ++ (halo ? "h" : "")}
                x1={fmt(x +. dx *. tickGap)}
                y1={fmt(y +. dy *. tickGap)}
                x2={fmt(x +. dx *. tickTip)}
                y2={fmt(y +. dy *. tickTip)}
                stroke={halo ? "#000000" : colour}
                strokeWidth={fmt(halo ? strokeW *. 2.5 : strokeW)}
                opacity={halo ? "0.6" : "1"}
                className="pointer-events-none"
              />
            let isSuggested = suggested->Array.includes(name)
            <g key=name opacity={isPlaced ? "1" : "0.8"}>
              // Lens guidance: a pulsing amber ring on the visible points that
              // would help the lens estimate most (see lensSuggestions).
              {isSuggested
                ? <circle
                    cx={fmt(x)}
                    cy={fmt(y)}
                    r={fmt(ringR +. 10. /. sc)}
                    fill="none"
                    stroke="#fbbf24"
                    strokeWidth={fmt(strokeW *. 1.5)}
                    strokeDasharray={fmt(4. /. sc)}
                    className="pointer-events-none animate-pulse"
                  />
                : React.null}
              {isSelected
                ? <circle
                    cx={fmt(x)}
                    cy={fmt(y)}
                    r={fmt(ringR +. 5. /. sc)}
                    fill="none"
                    stroke="#ffffff"
                    strokeWidth={fmt(strokeW)}
                    className="pointer-events-none"
                  />
                : React.null}
              <circle
                cx={fmt(x)}
                cy={fmt(y)}
                r={fmt(ringR)}
                fill="none"
                stroke="#000000"
                strokeWidth={fmt(strokeW *. 2.5)}
                opacity="0.5"
                className="pointer-events-none"
              />
              <circle
                cx={fmt(x)}
                cy={fmt(y)}
                r={fmt(ringR)}
                fill="none"
                stroke=colour
                strokeWidth={fmt(strokeW)}
                strokeDasharray=dash
                className="pointer-events-none"
              />
              {tick(1., 0., "e", true)}
              {tick(-1., 0., "w", true)}
              {tick(0., 1., "s", true)}
              {tick(0., -1., "n", true)}
              {tick(1., 0., "e", false)}
              {tick(-1., 0., "w", false)}
              {tick(0., 1., "s", false)}
              {tick(0., -1., "n", false)}
              <circle
                cx={fmt(x)} cy={fmt(y)} r={fmt(dotR)} fill=colour stroke="none" className="pointer-events-none"
              />
              // The touch target: invisible and generous, so a fingertip can
              // grab the reticle without covering what it marks with ink.
              <circle
                cx={fmt(x)}
                cy={fmt(y)}
                r={fmt(hitR)}
                fill="transparent"
                stroke="none"
                className="cursor-grab"
                onPointerDown={event => {
                  ReactEvent.Pointer.preventDefault(event)
                  setSelected(_ => Some(name))
                  grab.current = Some({name, start: (pointerX(event), pointerY(event)), from: (x, y), moving: false})
                }}
              />
              <text
                x={fmt(x +. ringR +. 6. /. sc)}
                y={fmt(y -. ringR -. 2. /. sc)}
                fill={isPlaced ? "#ffffff" : isSuggested ? "#fbbf24" : "#d9f99d"}
                stroke="#000000"
                strokeWidth={fmt(3. /. sc)}
                paintOrder="stroke"
                fontSize={fmt(13. /. sc)}
                fontWeight="800"
                fontFamily="monospace"
                className="pointer-events-none select-none">
                {React.string(
                  anchorLabel(name) ++
                  (isSuggested ? " +LENS" : "") ++
                  switch placedState {
                  | Some(s) if s == restoredState => " ?"
                  | Some(s) if s == autoState => " AI"
                  | Some(s) if s == occludedState => " HIDDEN"
                  | _ => ""
                  },
                )}
              </text>
            </g>
          }
        }
      )
      ->React.array}
    </svg>
    // The court diagram (see KioskCourt's tap to place): pick a point here,
    // tap it in the picture. Away while the magnifier is up.
    {placing && selected == None
      ? {
          let height = Math.max(160., Math.min(320., (containerH > 0. ? containerH : 300.) -. 64.))
          let d = Float.toString
          let dot = name => diagramPoint(worldOf(name))
          <div
            className={"absolute top-2 z-30 flex flex-col border-2 border-white/70 bg-black/75 shadow-2xl " ++ (
              diagramRight ? "right-2" : "left-2"
            )}
            onPointerDown={event => ReactEvent.Pointer.stopPropagation(event)}>
            <div className="flex items-center justify-between gap-2 px-2 pt-1">
              <p className="min-w-0 text-[11px] font-semibold leading-tight text-kiosk-muted">
                {React.string(
                  current->Option.isSome
                    ? Lingui.UtilString.t`Tap in the picture:`
                    : Lingui.UtilString.t`Every point is placed`,
                )}
                <span className="block font-mono text-sm font-extrabold text-kiosk-accent">
                  {React.string(current->Option.mapOr("", anchorLabel))}
                </span>
              </p>
              <button
                type_="button"
                ariaLabel={Lingui.UtilString.t`Move the court diagram to the other side`}
                onClick={_ => setDiagramRight(right => !right)}
                className="flex h-9 w-9 shrink-0 items-center justify-center border border-white/30 text-white active:bg-white/10">
                <Lucide.ArrowLeftRight \"aria-hidden"="true" size=16 />
              </button>
            </div>
            <svg
              role="group"
              ariaLabel={Lingui.UtilString.t`Court diagram`}
              viewBox="-0.55 -0.6 3.1 5.2"
              style={ReactDOM.Style.make(
                ~height=d(height) ++ "px",
                ~width=d(height *. 3.1 /. 5.2) ++ "px",
                ~display="block",
                (),
              )}>
              {segments
              ->Array.mapWithIndex(((wa, wb), index) => {
                let ((x1, y1), (x2, y2)) = (diagramPoint(wa), diagramPoint(wb))
                let net = snd(wa) == 0. && snd(wb) == 0.
                <line
                  key={index->Int.toString}
                  x1={d(x1)}
                  y1={d(y1)}
                  x2={d(x2)}
                  y2={d(y2)}
                  stroke="#ffffff"
                  strokeOpacity={net ? "0.9" : "0.55"}
                  strokeWidth={net ? "0.06" : "0.035"}
                  strokeDasharray={net ? "0.12 0.08" : ""}
                />
              })
              ->React.array}
              {[(Lingui.UtilString.t`FAR`, -0.3), (Lingui.UtilString.t`NEAR`, 4.48)]
              ->Array.map(((label, y)) =>
                <text
                  key=label
                  x="1"
                  y={d(y)}
                  textAnchor="middle"
                  fill="#ffffff"
                  fillOpacity="0.7"
                  fontSize="0.24"
                  fontWeight="800"
                  fontFamily="monospace">
                  {React.string(label)}
                </text>
              )
              ->React.array}
              {anchors
              ->Array.map(((name, _)) => {
                let (x, y) = dot(name)
                let isCurrent = current == Some(name)
                let isPlaced = placed->Array.some(a => a.name == name)
                <g key=name>
                  {isCurrent
                    ? <circle
                        cx={d(x)}
                        cy={d(y)}
                        r="0.3"
                        fill="none"
                        stroke="#bef264"
                        strokeWidth="0.05"
                        className="pointer-events-none animate-pulse"
                      />
                    : React.null}
                  <circle
                    cx={d(x)}
                    cy={d(y)}
                    r={isCurrent ? "0.18" : "0.14"}
                    fill={isCurrent ? "#bef264" : isPlaced ? "#ffffff" : "#111111"}
                    stroke={isCurrent ? "#bef264" : "#ffffff"}
                    strokeWidth="0.04"
                    className="pointer-events-none"
                  />
                  {isPlaced && !isCurrent
                    ? <path
                        d={"M " ++ d(x -. 0.07) ++ " " ++ d(y) ++ " l 0.05 0.05 l 0.09 -0.1"}
                        fill="none"
                        stroke="#111111"
                        strokeWidth="0.04"
                        className="pointer-events-none"
                      />
                    : React.null}
                  // The touch target: the points are a unit apart at most.
                  <circle
                    role="button"
                    ariaLabel={anchorLabel(name)}
                    ariaPressed={isCurrent ? #"true" : #"false"}
                    cx={d(x)}
                    cy={d(y)}
                    r="0.42"
                    fill="transparent"
                    className="cursor-pointer"
                    onClick={_ => setPicked(_ => Some(name))}
                  />
                </g>
              })
              ->React.array}
            </svg>
          </div>
        }
      : React.null}
    {switch loupeTarget {
    | Some((loupeName, (x, y))) => {
        // Keep the loupe out from under the handle it magnifies: top-left
        // unless the handle is there, then top-right.
        let (offX, offY) = switch containerRef.current->Nullable.toOption {
        | Some(el) => {
            let rect = el->getBoundingClientRect
            let (left, top, _, _) = contentBox(rect)
            (left -. rect.left, top -. rect.top)
          }
        | None => (0., 0.)
        }
        let hx = offX +. x *. sc
        let hy = offY +. y *. sc
        let onLeft = !(hx < loupeSize +. 24. && hy < loupeSize +. 64.)
        <div
          className={"pointer-events-none absolute top-2 z-30 flex flex-col border-2 border-white/70 bg-black shadow-2xl " ++ (
            onLeft ? "left-2" : "right-2"
          )}>
          // Drag here to pan the frame under the crosshair; the arrows step
          // the point (on the edges, clear of the crosshair at the centre).
          <div
            className="pointer-events-auto relative touch-none cursor-move"
            onPointerDown={event => {
              ReactEvent.Pointer.preventDefault(event)
              ReactEvent.Pointer.stopPropagation(event)
              capturePointer(event)
              positionOf(loupeName)->Option.forEach(point =>
                setLoupeDrag(_ => Some(((pointerX(event), pointerY(event)), point)))
              )
            }}
            onPointerMove={event =>
              switch loupeDrag {
              | Some(((x0, y0), (px, py))) => {
                  ReactEvent.Pointer.stopPropagation(event)
                  let (dx, dy) = loupeDragDelta((pointerX(event) -. x0, pointerY(event) -. y0), ~zoom)
                  setPlaced(previous =>
                    previous->movedTo(loupeName, (px +. dx, py +. dy), ~nativeW, ~nativeH)
                  )
                }
              | None => ()
              }}
            onPointerUp={_ => setLoupeDrag(_ => None)}
            onPointerCancel={_ => setLoupeDrag(_ => None)}>
            <canvas
              ref={ReactDOM.Ref.domRef(loupeCanvasRef)}
              style={ReactDOM.Style.make(
                ~width=Float.toString(loupeSize) ++ "px",
                ~height=Float.toString(loupeSize) ++ "px",
                ~display="block",
                (),
              )}
            />
            {[
              (Up, Lingui.UtilString.t`Nudge up`, <Lucide.ChevronUp \"aria-hidden"="true" size=22 />, "left-1/2 top-1 -translate-x-1/2"),
              (Down, Lingui.UtilString.t`Nudge down`, <Lucide.ChevronDown \"aria-hidden"="true" size=22 />, "bottom-6 left-1/2 -translate-x-1/2"),
              (Left, Lingui.UtilString.t`Nudge left`, <Lucide.ChevronLeft \"aria-hidden"="true" size=22 />, "left-1 top-1/2 -translate-y-1/2"),
              (Right, Lingui.UtilString.t`Nudge right`, <Lucide.ChevronRight \"aria-hidden"="true" size=22 />, "right-1 top-1/2 -translate-y-1/2"),
            ]
            ->Array.map(((direction, label, icon, place)) =>
              <button
                key=label
                type_="button"
                ariaLabel=label
                onPointerDown={event => {
                  ReactEvent.Pointer.preventDefault(event)
                  ReactEvent.Pointer.stopPropagation(event)
                  startNudge(loupeName, direction)
                }}
                onPointerUp={_ => stopRepeat.current()}
                onPointerLeave={_ => stopRepeat.current()}
                onPointerCancel={_ => stopRepeat.current()}
                // Keyboard activation (a pointer press already nudged on its way down).
                onClick={event =>
                  if isKeyClick(event) {
                    nudge(loupeName, direction, ~fine)
                  }}
                className={"absolute flex h-11 w-11 items-center justify-center rounded-full border border-white/40 bg-black/60 text-white active:bg-white/25 " ++ place}>
                icon
              </button>
            )
            ->React.array}
          </div>
          <div className="pointer-events-auto flex items-center justify-between gap-1 bg-black/90 px-1 py-1">
            <button
              type_="button"
              ariaLabel={Lingui.UtilString.t`Zoom out`}
              onClick={_ => setZoom(stepZoom(zoom, -1))}
              className="flex h-9 w-9 items-center justify-center border border-white/30 text-base font-extrabold text-white active:bg-white/10">
              {React.string("−")}
            </button>
            <span className="font-mono text-xs font-semibold text-white">
              {React.string("×" ++ Float.toString(zoom))}
            </span>
            <button
              type_="button"
              ariaLabel={Lingui.UtilString.t`Zoom in`}
              onClick={_ => setZoom(stepZoom(zoom, 1))}
              className="flex h-9 w-9 items-center justify-center border border-white/30 text-base font-extrabold text-white active:bg-white/10">
              {React.string("+")}
            </button>
            <button
              type_="button"
              ariaLabel={Lingui.UtilString.t`Quarter-pixel steps`}
              ariaPressed={fine ? #"true" : #"false"}
              onClick={_ => setFine(on => !on)}
              className={"flex h-9 min-w-9 items-center justify-center border px-1 font-mono text-xs font-extrabold active:bg-white/10 " ++ (
                fine ? "border-kiosk-accent bg-kiosk-accent/20 text-kiosk-accent" : "border-white/30 text-white"
              )}>
              {React.string(fine ? "¼px" : "1px")}
            </button>
            <button
              type_="button"
              ariaLabel={Lingui.UtilString.t`Close magnifier`}
              onClick={_ => setSelected(_ => None)}
              className="flex h-9 w-9 items-center justify-center border border-white/30 text-white active:bg-white/10">
              <Lucide.X \"aria-hidden"="true" size=16 />
            </button>
          </div>
          // What this corner IS — only a placed corner has a state to set.
          // Keep vouches for a restored corner as it stands; Hidden marks a
          // corner a player covers (it still feeds the fit); Reset takes the
          // mark off (⌫): the corner is inferred from the others again.
          {switch placed->Array.find(a => a.name == loupeName)->Option.map(stateOf) {
          | Some(state) =>
            <div className="pointer-events-auto flex gap-1 bg-black/90 px-1 pb-1">
              {state == restoredState || state == autoState
                ? <button
                    type_="button"
                    ariaLabel={Lingui.UtilString.t`Keep: this corner is on its painted mark`}
                    onClick={_ => setPlaced(p => withState(p, loupeName, anchoredState))}
                    className="flex h-9 flex-1 items-center justify-center gap-1 border border-sky-300/70 text-sm font-extrabold text-sky-200 active:bg-white/10">
                    <Lucide.Check \"aria-hidden"="true" size=16 />
                    {React.string(Lingui.UtilString.t`Keep`)}
                  </button>
                : React.null}
              <button
                type_="button"
                ariaLabel={Lingui.UtilString.t`Hidden: a player covers this mark`}
                ariaPressed={state == occludedState ? #"true" : #"false"}
                onClick={_ =>
                  setPlaced(p =>
                    withState(p, loupeName, state == occludedState ? anchoredState : occludedState)
                  )}
                className={"flex h-9 flex-1 items-center justify-center gap-1 border text-sm font-extrabold active:bg-white/10 " ++ (
                  state == occludedState ? "border-orange-400 bg-orange-400/20 text-orange-200" : "border-white/30 text-white"
                )}>
                <Lucide.EyeOff \"aria-hidden"="true" size=16 />
                {React.string(Lingui.UtilString.t`Hidden`)}
              </button>
              <button
                type_="button"
                ariaLabel={Lingui.UtilString.t`Reset: this corner is inferred from the others again`}
                onClick={_ => remove(loupeName)}
                className="flex h-9 flex-1 items-center justify-center gap-1 border border-red-400/60 text-sm font-extrabold text-red-200 active:bg-white/10">
                <Lucide.RotateCcw \"aria-hidden"="true" size=16 />
                {React.string(Lingui.UtilString.t`Reset`)}
              </button>
            </div>
          | None => React.null
          }}
        </div>
      }
    | None => React.null
    }}
    // The toolbar lives OUTSIDE the video (see toolbarHost) so it never
    // covers the landmarks. Portals still bubble React events to this root,
    // which only uses them to end drags — harmless.
    {switch toolbarHost {
    | Some(host) => ReactDOM.createPortal(toolbar, host)
    | None => React.null
    }}
  </div>
}
