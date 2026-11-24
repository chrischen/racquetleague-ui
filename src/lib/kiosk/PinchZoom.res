// Pinch to zoom a picture in its box, and pan it while zoomed: a view is a
// scale (≥ 1) and a translation in box px, the picture's top-left origin
// scaled about. Pure view math, and the pointer gesture that drives it — two
// fingers pinch (about their midpoint, which also pans), one finger pans a
// zoomed picture, a double tap resets.

type view = {scale: float, x: float, y: float}

let identity = {scale: 1., x: 0., y: 0.}

let clampTo = (v, lo, hi) => Math.min(hi, Math.max(lo, v))

// The view kept inside its box (w × h): the picture still covers the box.
let clamp = (view: view, ~w: float, ~h: float, ~maxScale: float): view => {
  let scale = clampTo(view.scale, 1., maxScale)
  {scale, x: clampTo(view.x, w *. (1. -. scale), 0.), y: clampTo(view.y, h *. (1. -. scale), 0.)}
}

// Zoomed by `factor` about the box point (px, py): that point stays put.
let zoomAbout = (view: view, ~factor: float, ~px: float, ~py: float): view => {
  scale: view.scale *. factor,
  x: px -. (px -. view.x) *. factor,
  y: py -. (py -. view.y) *. factor,
}

let pan = (view: view, ~dx: float, ~dy: float): view => {...view, x: view.x +. dx, y: view.y +. dy}

let transform = (view: view) =>
  "translate(" ++
  view.x->Float.toFixed(~digits=2) ++
  "px, " ++
  view.y->Float.toFixed(~digits=2) ++
  "px) scale(" ++
  view.scale->Float.toFixed(~digits=4) ++ ")"

let zoomed = (view: view) => view.scale > 1.001

// The part of the picture the box shows, as fractions of the picture (0..1).
type visible = {left: float, top: float, width: float, height: float}
let visible = (view: view, ~w: float, ~h: float): visible => {
  left: -.view.x /. (w *. view.scale),
  top: -.view.y /. (h *. view.scale),
  width: 1. /. view.scale,
  height: 1. /. view.scale,
}

// The view that shows `part` of the picture in a w × h box.
let ofVisible = (part: visible, ~w: float, ~h: float): view => {
  let scale = 1. /. Math.max(part.width, 1e-6)
  {scale, x: -.part.left *. w *. scale, y: -.part.top *. h *. scale}
}

// ── The gesture ─────────────────────────────────────────────────────────────

type domRect = {left: float, top: float, width: float, height: float}
@send external getBoundingClientRect: Dom.element => domRect = "getBoundingClientRect"
let pointerId: ReactEvent.Pointer.t => int = %raw(`e => e.pointerId`)
let clientX: ReactEvent.Pointer.t => float = %raw(`e => e.clientX`)
let clientY: ReactEvent.Pointer.t => float = %raw(`e => e.clientY`)
let capture: ReactEvent.Pointer.t => unit = %raw(`e => {
  try { e.currentTarget.setPointerCapture(e.pointerId) } catch (_) {}
}`)
let currentTarget: ReactEvent.Pointer.t => Dom.element = %raw(`e => e.currentTarget`)
@val external now: unit => float = "Date.now"

// A pointer's point in the element it is on (px from its top left), and that element's size.
let boxPoint = e => {
  let rect = getBoundingClientRect(currentTarget(e))
  (clientX(e) -. rect.left, clientY(e) -. rect.top, rect.width, rect.height)
}

// How far a finger may move and still tap (px): further is a drag or a pinch.
let tapSlop = 2.

type handlers = {
  onPointerDown: ReactEvent.Pointer.t => unit,
  onPointerMove: ReactEvent.Pointer.t => unit,
  onPointerUp: ReactEvent.Pointer.t => unit,
  onPointerCancel: ReactEvent.Pointer.t => unit,
}

// The pointers down (box px), the view, and the last tap (double tap resets).
type gesture = {
  points: Dict.t<(float, float)>,
  mutable view: view,
  mutable lastTap: float,
  mutable moved: bool,
}

// Drives `view` from pointer events on the box element: `onChange` as it
// moves, `onEnd` when the last finger lifts (a gesture that moved the view),
// `onTap` for a single tap that did not (with its box point).
let use = (
  ~view: view,
  ~maxScale: float,
  ~onChange: view => unit,
  ~onEnd: view => unit=_ => (),
  ~onTap: (float, float) => unit=(_, _) => (),
): handlers => {
  let state = React.useRef({points: Dict.make(), view, lastTap: neg_infinity, moved: false})
  state.current.view = view
  let key = e => pointerId(e)->Int.toString
  // The pointer is captured only once a gesture moves, so a plain tap still
  // reaches what it landed on.
  let onPointerDown = e => {
    let (x, y, _, _) = boxPoint(e)
    if state.current.points->Dict.keysToArray->Array.length == 0 {
      state.current.moved = false
    }
    state.current.points->Dict.set(key(e), (x, y))
  }
  let onPointerMove = e =>
    switch state.current.points->Dict.get(key(e)) {
    | None => ()
    | Some((px, py)) => {
        let (x, y, w, h) = boxPoint(e)
        let others =
          state.current.points->Dict.toArray->Array.filter(((k, _)) => k != key(e))->Array.map(((_, p)) => p)
        let current = state.current.view
        let next = switch others->Array.get(0) {
        | Some((ox, oy)) => {
            // Two fingers: scale by their spread, about the midpoint, and
            // follow the midpoint.
            let before = Math.hypot(px -. ox, py -. oy)
            let after = Math.hypot(x -. ox, y -. oy)
            let factor = before > 1. ? after /. before : 1.
            current
            ->zoomAbout(~factor, ~px=(px +. ox) /. 2., ~py=(py +. oy) /. 2.)
            ->pan(~dx=(x -. px) /. 2., ~dy=(y -. py) /. 2.)
          }
        | None if zoomed(current) => current->pan(~dx=x -. px, ~dy=y -. py)
        | None => current
        }
        state.current.points->Dict.set(key(e), (x, y))
        if Math.hypot(x -. px, y -. py) > tapSlop || others->Array.length > 0 {
          if !state.current.moved {
            capture(e)
          }
          state.current.moved = true
        }
        let clamped = next->clamp(~w, ~h, ~maxScale)
        if clamped != current {
          state.current.view = clamped
          onChange(clamped)
        }
      }
    }
  let lift = e => {
    let (x, y, _, _) = boxPoint(e)
    state.current.points->Dict.delete(key(e))
    if state.current.points->Dict.keysToArray->Array.length == 0 {
      if state.current.moved {
        onEnd(state.current.view)
      } else if now() -. state.current.lastTap < 300. {
        // Double tap: back to the whole picture.
        state.current.lastTap = neg_infinity
        state.current.view = identity
        onChange(identity)
        onEnd(identity)
      } else {
        state.current.lastTap = now()
        onTap(x, y)
      }
    }
  }
  {onPointerDown, onPointerMove, onPointerUp: lift, onPointerCancel: lift}
}
