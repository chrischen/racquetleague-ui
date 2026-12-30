// The kiosk court: the court model, the drag-to-fit geometry (homography,
// affine and translate fits, handle positions), the analysis crop, the solve
// payload, the lens projection of the server's solved camera, and the
// confirmed corners kept in localStorage. Pure except for that storage — the
// court setup screen (KioskCourtCalib, which includes this module) and the
// browser kiosk host (BrowserHost) both build on it.

@val @scope("localStorage") external getStoredItem: string => Nullable.t<string> = "getItem"
@val @scope("localStorage") external setStoredItem: (string, string) => unit = "setItem"

let cornersStorageKey = "kiosk.courtAnchors"

// ── Court model (lib/court.py constants; metres, +Y toward the near side) ────

let halfWid = 3.05 // COURT_WIDTH 6.10 / 2
let halfLen = 6.705 // COURT_LENGTH 13.41 / 2
let kitchenDepth = 2.13

// The draggable anchor catalog: name -> ground-plane world position.
let anchors: array<(string, (float, float))> = [
  ("near_baseline_left", (-.halfWid, halfLen)),
  ("near_baseline_right", (halfWid, halfLen)),
  ("far_baseline_left", (-.halfWid, -.halfLen)),
  ("far_baseline_right", (halfWid, -.halfLen)),
  ("near_kitchen_left", (-.halfWid, kitchenDepth)),
  ("near_kitchen_right", (halfWid, kitchenDepth)),
  ("far_kitchen_left", (-.halfWid, -.kitchenDepth)),
  ("far_kitchen_right", (halfWid, -.kitchenDepth)),
  ("near_kitchen_centre", (0., kitchenDepth)),
  ("far_kitchen_centre", (0., -.kitchenDepth)),
  // Baseline mid-points: where the centreline meets each baseline (a painted
  // T, so precise). lib/court.py knows them as the same names.
  ("near_baseline_centre", (0., halfLen)),
  ("far_baseline_centre", (0., -.halfLen)),
  // Net post bases: precise, visible in any side-of-court framing.
  ("net_left", (-.halfWid, 0.)),
  ("net_right", (halfWid, 0.)),
]

let worldOf = (name: string): (float, float) =>
  anchors
  ->Array.find(((n, _)) => n == name)
  ->Option.map(((_, w)) => w)
  ->Option.getOr((0., 0.))

let anchorLabel = name =>
  switch name {
  | "near_baseline_left" => "NEAR L"
  | "near_baseline_right" => "NEAR R"
  | "far_baseline_left" => "FAR L"
  | "far_baseline_right" => "FAR R"
  | "near_kitchen_left" => "NK L"
  | "near_kitchen_right" => "NK R"
  | "far_kitchen_left" => "FK L"
  | "far_kitchen_right" => "FK R"
  | "near_kitchen_centre" => "NK C"
  | "far_kitchen_centre" => "FK C"
  | "near_baseline_centre" => "NEAR C"
  | "far_baseline_centre" => "FAR C"
  | "net_left" => "NET L"
  | "net_right" => "NET R"
  | _ => name
  }

// The wireframe drawn from the live fit: court outline, kitchen lines, net
// line, and the two centre lines (kitchen line to baseline on each side).
let segments: array<((float, float), (float, float))> = [
  ((-.halfWid, halfLen), (halfWid, halfLen)), // near baseline
  ((-.halfWid, -.halfLen), (halfWid, -.halfLen)), // far baseline
  ((-.halfWid, halfLen), (-.halfWid, -.halfLen)), // left sideline
  ((halfWid, halfLen), (halfWid, -.halfLen)), // right sideline
  ((-.halfWid, kitchenDepth), (halfWid, kitchenDepth)), // near kitchen line
  ((-.halfWid, -.kitchenDepth), (halfWid, -.kitchenDepth)), // far kitchen line
  ((-.halfWid, 0.), (halfWid, 0.)), // net (ground projection)
  ((0., kitchenDepth), (0., halfLen)), // near centre line
  ((0., -.kitchenDepth), (0., -.halfLen)), // far centre line
]

// ── Homography (world ground plane -> image px), least-squares DLT ───────────

// Solve the 8x8 normal equations of the standard DLT system with partial-pivot
// Gaussian elimination. Returns the 3x3 H as a flat 9-array (h22 = 1).
let solveHomography = (pairs: array<((float, float), (float, float))>): option<array<float>> =>
  if pairs->Array.length < 4 {
    None
  } else {
    // A^T A (8x8) and A^T b (8), accumulated per correspondence.
    let ata = Array.make(~length=64, 0.)
    let atb = Array.make(~length=8, 0.)
    let addRow = (row: array<float>, b: float) => {
      for i in 0 to 7 {
        let ri = row->Array.getUnsafe(i)
        atb->Array.setUnsafe(i, atb->Array.getUnsafe(i) +. ri *. b)
        for j in 0 to 7 {
          ata->Array.setUnsafe(
            i * 8 + j,
            ata->Array.getUnsafe(i * 8 + j) +. ri *. row->Array.getUnsafe(j),
          )
        }
      }
    }
    pairs->Array.forEach((((wx, wy), (px, py))) => {
      addRow([wx, wy, 1., 0., 0., 0., -.px *. wx, -.px *. wy], px)
      addRow([0., 0., 0., wx, wy, 1., -.py *. wx, -.py *. wy], py)
    })
    // Gaussian elimination with partial pivoting on [ata | atb].
    let singular = ref(false)
    for col in 0 to 7 {
      let pivot = ref(col)
      for r in col + 1 to 7 {
        if (
          Math.abs(ata->Array.getUnsafe(r * 8 + col)) >
            Math.abs(ata->Array.getUnsafe(pivot.contents * 8 + col))
        ) {
          pivot := r
        }
      }
      if Math.abs(ata->Array.getUnsafe(pivot.contents * 8 + col)) < 1e-9 {
        singular := true
      } else {
        if pivot.contents != col {
          for j in 0 to 7 {
            let tmp = ata->Array.getUnsafe(col * 8 + j)
            ata->Array.setUnsafe(col * 8 + j, ata->Array.getUnsafe(pivot.contents * 8 + j))
            ata->Array.setUnsafe(pivot.contents * 8 + j, tmp)
          }
          let tmp = atb->Array.getUnsafe(col)
          atb->Array.setUnsafe(col, atb->Array.getUnsafe(pivot.contents))
          atb->Array.setUnsafe(pivot.contents, tmp)
        }
        for r in col + 1 to 7 {
          let factor = ata->Array.getUnsafe(r * 8 + col) /. ata->Array.getUnsafe(col * 8 + col)
          if factor != 0. {
            for j in col to 7 {
              ata->Array.setUnsafe(
                r * 8 + j,
                ata->Array.getUnsafe(r * 8 + j) -. factor *. ata->Array.getUnsafe(col * 8 + j),
              )
            }
            atb->Array.setUnsafe(r, atb->Array.getUnsafe(r) -. factor *. atb->Array.getUnsafe(col))
          }
        }
      }
    }
    if singular.contents {
      None
    } else {
      let h = Array.make(~length=9, 0.)
      h->Array.setUnsafe(8, 1.)
      for i in 0 to 7 {
        let row = 7 - i
        let acc = ref(atb->Array.getUnsafe(row))
        for j in row + 1 to 7 {
          acc :=
            acc.contents -. ata->Array.getUnsafe(row * 8 + j) *. h->Array.getUnsafe(j)
        }
        h->Array.setUnsafe(row, acc.contents /. ata->Array.getUnsafe(row * 8 + row))
      }
      Some(h)
    }
  }

// Homogeneous projection (x, y, w) — NOT yet divided. w <= 0 means the world
// point is behind the camera / beyond the horizon, and a plain divide draws
// it FLIPPED: from a side-of-court camera the out-of-frame baselines rendered
// as lines across the top of the image. With h22 fixed to 1 by the solver,
// the net centre (world origin) has w = 1, so the sign is meaningful for any
// camera that can see the net.
let projectHomogeneous = (h: array<float>, (wx, wy): (float, float)): (float, float, float) => (
  h->Array.getUnsafe(0) *. wx +. h->Array.getUnsafe(1) *. wy +. h->Array.getUnsafe(2),
  h->Array.getUnsafe(3) *. wx +. h->Array.getUnsafe(4) *. wy +. h->Array.getUnsafe(5),
  h->Array.getUnsafe(6) *. wx +. h->Array.getUnsafe(7) *. wy +. h->Array.getUnsafe(8),
)

// Points closer to the horizon than this are treated as invisible. 0.01 of
// the origin's w puts them ~100x outside the frame — the SVG viewport clips
// the line at its true angle, without the flip.
let wEps = 0.01

// Visible pixel position, or None when the point is beyond the horizon.
let projectVisible = (h: array<float>, w: (float, float)): option<(float, float)> => {
  let (x, y, d) = projectHomogeneous(h, w)
  d > wEps ? Some((x /. d, y /. d)) : None
}

// A world segment clipped to the visible half-space (w > wEps) BEFORE the
// divide. Interpolation is linear in homogeneous coordinates, which is exact
// for a projective map of a straight line.
let projectSegment = (
  h: array<float>,
  wa: (float, float),
  wb: (float, float),
): option<((float, float), (float, float))> => {
  let (xa, ya, da) = projectHomogeneous(h, wa)
  let (xb, yb, db) = projectHomogeneous(h, wb)
  if da <= wEps && db <= wEps {
    None
  } else {
    let clip = (xv, yv, dv, xh, yh, dh) => {
      // from the visible end (v) toward the hidden end (h): where w hits wEps
      let t = (dv -. wEps) /. (dv -. dh)
      (xv +. (xh -. xv) *. t, yv +. (yh -. yv) *. t, wEps)
    }
    let (xa2, ya2, da2) = da <= wEps ? clip(xb, yb, db, xa, ya, da) : (xa, ya, da)
    let (xb2, yb2, db2) = db <= wEps ? clip(xa, ya, da, xb, yb, db) : (xb, yb, db)
    Some(((xa2 /. da2, ya2 /. da2), (xb2 /. db2, yb2 /. db2)))
  }
}

// Kept for the fit's own use (mean-offset translation of the default quad),
// where the points are the visible default corners.
let projectWith = (h: array<float>, w: (float, float)): (float, float) =>
  switch projectVisible(h, w) {
  | Some(p) => p
  | None => {
      let (x, y, d) = projectHomogeneous(h, w)
      let d = Math.abs(d) < 1e-9 ? 1e-9 : d
      (x /. d, y /. d)
    }
  }

// ── Persistence ──────────────────────────────────────────────────────────────

// ``state`` says what the corner IS (lib.kiosk_court.KIOSK_STATES): dragged
// onto the paint (anchored), dragged under a player (occluded), or restored
// from the last confirmation and not re-checked this session (restored — the
// camera may have moved since; it feeds the solve but never becomes a
// training label).  Absent (entries stored before states) = anchored.
type placedAnchor = {name: string, x: float, y: float, state?: string}

let anchoredState = "anchored"
let occludedState = "occluded"
let restoredState = "restored"
// Placed by the court detector's suggestion (Tails.suggestCourt) and not
// re-checked: feeds the solve, labels as derived, until kept or dragged.
let autoState = "auto"
let stateOf = (a: placedAnchor) => a.state->Option.getOr(anchoredState)
// Whether a host follows the point as the camera moves: only marks the user
// has checked. A suggested point not yet kept may sit on a player or bare
// floor (measured: a misdetected court's points rode the players, 68 px
// jumps), and a hidden mark's look is whatever hides it — those stay put
// until they are kept or dragged.
let isFollowed = (a: placedAnchor) => {
  let state = stateOf(a)
  state == anchoredState || state == restoredState
}
let withState = (placed: array<placedAnchor>, name: string, state: string) =>
  placed->Array.map(a => a.name == name ? {...a, state} : a)

// Which camera view a court belongs to. Anchors only mean something on the
// view they were placed on: each camera view — a lens at a zoom, keyed by the
// host — and each saved video (by file name) gets its own, so calibrating one
// never replaces another's court.
// - `CameraView(key)`: a camera that stays put when the device moves (a USB
//   camera on its mount): its court is kept across sessions. `CameraView("")`
//   is the kiosk camera's original storage key, which a keyed view falls back
//   to until it has its own.
// - `DeviceView(key)`: a camera built into the device, which moves with it (a
//   phone set up afresh for each game): its court lasts the session (kept in
//   memory, and forgotten when the device moves).
// - `VideoView(name)`: a saved video's, kept.
type view = CameraView(string) | DeviceView(string) | VideoView(string)

let storageKey = view =>
  switch view {
  | CameraView("") => cornersStorageKey
  | CameraView(key) => cornersStorageKey ++ ":camera:" ++ key
  | DeviceView(key) => cornersStorageKey ++ ":device:" ++ key
  | VideoView(name) => cornersStorageKey ++ ":video:" ++ name
  }

// The built-in cameras' courts of this page's life, by storage key.
let deviceCourts: Dict.t<string> = Dict.make()

// A camera view's key: the host's lens id, and the zoom when it is not 1×
// (a zoomed view is another view).
let cameraViewKey = (~lens: string, ~zoom: float) =>
  zoom == 1. ? lens : lens ++ "@" ++ zoom->Float.toFixed(~digits=2) ++ "x"

// The stored entry for a view: its own, else (an unzoomed camera view) the
// original key's — courts confirmed before views were keyed.
let storedRaw = view =>
  switch view {
  | DeviceView(_) => deviceCourts->Dict.get(storageKey(view))
  | _ =>
    switch (getStoredItem(storageKey(view))->Nullable.toOption, view) {
    | (Some(raw), _) => Some(raw)
    | (None, CameraView(key)) if key != "" && !(key->String.includes("@")) =>
      getStoredItem(cornersStorageKey)->Nullable.toOption
    | (None, _) => None
    }
  }

// Anchors are native pixels, so they are only meaningful on the frame size
// they were dragged on: the set is stored with that size and ignored on any
// other (a camera mode change — e.g. the 640x480 browser default giving way
// to 1080p — would otherwise replay a stale set at the wrong scale).  A
// pre-stamp entry (bare array) fails the size match and is dropped too.
type storedAnchors = {width?: int, height?: int, placed?: array<placedAnchor>}

external storedFromJson: Js.Json.t => storedAnchors = "%identity"

// The frame size the court on file was confirmed for (None: no court yet).
let storedFrameSize = (~view: view): option<(int, int)> =>
  switch storedRaw(view) {
  | Some(raw) =>
    try {
      switch storedFromJson(Js.Json.parseExn(raw)) {
      | {width: ?Some(w), height: ?Some(h), placed: ?Some(placed)} if placed->Array.length >= 4 => Some((w, h))
      | _ => None
      }
    } catch {
    | _ => None
    }
  | None => None
  }

let loadStoredPlaced = (~view: view, ~width: int, ~height: int): option<array<placedAnchor>> =>
  switch storedRaw(view) {
  | Some(raw) =>
    try {
      let stored = storedFromJson(Js.Json.parseExn(raw))
      switch (stored.width, stored.height, stored.placed) {
      | (Some(w), Some(h), Some(placed)) if w == width && h == height && placed->Array.length >= 4 =>
        Some(placed)
      | _ => None
      }
    } catch {
    | _ => None
    }
  | None => None
  }

let storePlaced = (~view: view, ~width: int, ~height: int, placed: array<placedAnchor>) =>
  switch (Js.Json.stringifyAny({width, height, placed}), view) {
  | (Some(raw), DeviceView(_)) => deviceCourts->Dict.set(storageKey(view), raw)
  | (Some(raw), _) => setStoredItem(storageKey(view), raw)
  | (None, _) => ()
  }

// The device moved: its built-in cameras' courts no longer hold. The court of
// the view on screen (`keep`) stays to set up again from — each mark where
// `move` takes it (the host follows the marks in the picture), restored for
// the user to check like any court on file; the other views' are forgotten
// (their marks are of views not seen since: a new setup there starts from
// the court detector, as a session's first does).
let deviceMoved = (~keep: option<view>, ~move: placedAnchor => placedAnchor) => {
  let kept = switch keep {
  | Some(DeviceView(_) as view) =>
    switch storedRaw(view) {
    | Some(raw) =>
      try {
        switch storedFromJson(Js.Json.parseExn(raw)) {
        | {width: ?Some(width), height: ?Some(height), placed: ?Some(placed)} => Some((view, width, height, placed))
        | _ => None
        }
      } catch {
      | _ => None
      }
    | None => None
    }
  | _ => None
  }
  deviceCourts->Dict.keysToArray->Array.forEach(key => deviceCourts->Dict.delete(key))
  kept->Option.forEach(((view, width, height, placed)) =>
    storePlaced(~view, ~width, ~height, placed->Array.map(move))
  )
}

// ── Analysis crop ────────────────────────────────────────────────────────────
// The part of the frame worth analysing: the fitted court's columns with a
// margin each side, the frame's full height — the courts to tell ours from are
// beside it, and the ball flies above and lands below whatever the lines span,
// so the top and the bottom are never cut. Challenge clips are cropped to it
// before upload — the server's detector resizes whatever it gets to 512x288,
// so the court lands on more detector pixels while the periphery beside it
// (the next courts) is gone. The calibration is sent to the server in this
// rectangle's coordinates so the court pkl matches the cropped clips' frame
// size.

let sideFrac = 0.12 // beside the court's projected extent
let minCropFrac = 0.15 // never crop tighter than this fraction of an axis

// ── Staged court fit ─────────────────────────────────────────────────────────
// The court only follows the anchors once they actually determine it.
// Shifting the default quad by the anchors' mean offset (the old 1-3 anchor
// behaviour) dragged the whole court around — often pushing other handles off
// screen — while the user was still placing the first points. Now:
//   Unfitted     fewer than 3 usable anchors: only dragged handles move; the
//                rest stay on the default court.
//   Affine       3+ anchors including a triple NOT on one court line (and not
//                squashed onto a line in the image): a least-squares affine
//                fit moves the rest roughly into place.
//   Perspective  4+ anchors including a quad with no 3 on a line: the full
//                homography. Only this stage can be confirmed (the server's
//                pose solve needs 4 points in general position).

type fitStage = Unfitted | Affine | Perspective
type courtFit = {stage: fitStage, h: array<float>}

// The default fit: a plausible perspective trapezoid of the baseline quad.
let defaultPairs = (nativeW: float, nativeH: float): array<
  ((float, float), (float, float)),
> => [
  ((-.halfWid, halfLen), (0.18 *. nativeW, 0.86 *. nativeH)),
  ((halfWid, halfLen), (0.82 *. nativeW, 0.86 *. nativeH)),
  ((halfWid, -.halfLen), (0.68 *. nativeW, 0.34 *. nativeH)),
  ((-.halfWid, -.halfLen), (0.32 *. nativeW, 0.34 *. nativeH)),
]

let defaultFit = (nativeW: float, nativeH: float) =>
  solveHomography(defaultPairs(nativeW, nativeH))->Option.getExn // fixed quad: never singular

// Twice the signed area of a triangle.
let area2 = ((ax, ay): (float, float), (bx, by): (float, float), (cx, cy): (float, float)) =>
  (bx -. ax) *. (cy -. ay) -. (by -. ay) *. (cx -. ax)

// Court triangles that are not colinear are >= ~6.5 m² (2x area) — e.g.
// NET L, NK L, NK C — while colinear landmarks are exactly 0.
let worldMinArea2 = 1.0
// Image shape: 2x area / longest side² (0 = on a line, ~0.87 = equilateral).
let imageMinShape = 0.04
let imageMinSpanPx = 8.

// The triple's orientation sign when it can anchor a fit, 0 when it cannot.
let tripleSign = (a: placedAnchor, b: placedAnchor, c: placedAnchor): float => {
  let w = area2(worldOf(a.name), worldOf(b.name), worldOf(c.name))
  let pa = (a.x, a.y)
  let pb = (b.x, b.y)
  let pc = (c.x, c.y)
  let i = area2(pa, pb, pc)
  let d2 = ((x1, y1), (x2, y2)) => (x2 -. x1) *. (x2 -. x1) +. (y2 -. y1) *. (y2 -. y1)
  let longest = Math.max(d2(pa, pb), Math.max(d2(pb, pc), d2(pa, pc)))
  let usable =
    Math.abs(w) >= worldMinArea2 &&
    longest >= imageMinSpanPx *. imageMinSpanPx &&
    Math.abs(i) /. longest >= imageMinShape
  // Positive when the image keeps the court's orientation, negative when
  // mirrored; a homography's four triples must all agree.
  usable ? w *. i > 0. ? 1. : -1. : 0.
}

let hasAffineBasis = (placed: array<placedAnchor>): bool => {
  let n = placed->Array.length
  let found = ref(false)
  for i in 0 to n - 3 {
    for j in i + 1 to n - 2 {
      for k in j + 1 to n - 1 {
        if !found.contents {
          let g = Array.getUnsafe(placed, _)
          found := tripleSign(g(i), g(j), g(k)) != 0.
        }
      }
    }
  }
  found.contents
}

// Some 4 anchors with no 3 on a line and a consistent orientation.
let hasPerspectiveBasis = (placed: array<placedAnchor>): bool => {
  let n = placed->Array.length
  let found = ref(false)
  let g = Array.getUnsafe(placed, _)
  for i in 0 to n - 4 {
    for j in i + 1 to n - 3 {
      for k in j + 1 to n - 2 {
        for l in k + 1 to n - 1 {
          if !found.contents {
            let s = [
              tripleSign(g(i), g(j), g(k)),
              tripleSign(g(i), g(j), g(l)),
              tripleSign(g(i), g(k), g(l)),
              tripleSign(g(j), g(k), g(l)),
            ]
            found :=
              s->Array.every(v => v == 1.) || s->Array.every(v => v == -1.)
          }
        }
      }
    }
  }
  found.contents
}

// Least-squares affine map world -> image, as a 3x3 with bottom row 0 0 1
// (so every point is "in front": w = 1).
let solveAffine = (pairs: array<((float, float), (float, float))>): option<array<float>> => {
  // Normal equations: M * [a b c] = rx and M * [d e f] = ry.
  let m = Array.make(~length=9, 0.)
  let rx = Array.make(~length=3, 0.)
  let ry = Array.make(~length=3, 0.)
  pairs->Array.forEach((((wx, wy), (px, py))) => {
    let v = [wx, wy, 1.]
    for r in 0 to 2 {
      let vr = v->Array.getUnsafe(r)
      rx->Array.setUnsafe(r, rx->Array.getUnsafe(r) +. vr *. px)
      ry->Array.setUnsafe(r, ry->Array.getUnsafe(r) +. vr *. py)
      for c in 0 to 2 {
        m->Array.setUnsafe(r * 3 + c, m->Array.getUnsafe(r * 3 + c) +. vr *. v->Array.getUnsafe(c))
      }
    }
  })
  let at = (r, c) => m->Array.getUnsafe(r * 3 + c)
  let det3 = (c0: array<float>, c1: array<float>, c2: array<float>) => {
    let e = (col: array<float>, r) => col->Array.getUnsafe(r)
    e(c0, 0) *. (e(c1, 1) *. e(c2, 2) -. e(c2, 1) *. e(c1, 2)) -.
    e(c1, 0) *. (e(c0, 1) *. e(c2, 2) -. e(c2, 1) *. e(c0, 2)) +.
    e(c2, 0) *. (e(c0, 1) *. e(c1, 2) -. e(c1, 1) *. e(c0, 2))
  }
  let col = c => [at(0, c), at(1, c), at(2, c)]
  let d = det3(col(0), col(1), col(2))
  if Math.abs(d) < 1e-9 {
    None
  } else {
    // Cramer's rule.
    let solve = rhs => (
      det3(rhs, col(1), col(2)) /. d,
      det3(col(0), rhs, col(2)) /. d,
      det3(col(0), col(1), rhs) /. d,
    )
    let (a, b, c) = solve(rx)
    let (dd, e, f) = solve(ry)
    Some([a, b, c, dd, e, f, 0., 0., 1.])
  }
}

let courtFit = (placed: array<placedAnchor>, ~nativeW: float, ~nativeH: float): courtFit => {
  let pairs = placed->Array.map(a => (worldOf(a.name), (a.x, a.y)))
  let perspective =
    placed->Array.length >= 4 && hasPerspectiveBasis(placed) ? solveHomography(pairs) : None
  switch perspective {
  | Some(h) => {stage: Perspective, h}
  | None =>
    switch hasAffineBasis(placed) ? solveAffine(pairs) : None {
    | Some(h) => {stage: Affine, h}
    | None => {stage: Unfitted, h: defaultFit(nativeW, nativeH)}
    }
  }
}

// Where a handle is drawn: anchored handles sit where the user put them;
// the rest ride the fit (the untouched default court while Unfitted) and
// vanish when the fit puts them beyond the horizon.
let handlePosition = (fit: courtFit, placed: array<placedAnchor>, name: string): option<(
  float,
  float,
)> =>
  switch placed->Array.find(a => a.name == name) {
  | Some(a) => Some((a.x, a.y))
  | None => projectVisible(fit.h, worldOf(name))
  }

let cropRegion = (placed: array<placedAnchor>, nativeW: int, nativeH: int): option<ClipCrop.rect> => {
  let fit = courtFit(placed, ~nativeW=Int.toFloat(nativeW), ~nativeH=Int.toFloat(nativeH))
  switch fit.stage == Perspective ? Some(fit.h) : None {
  | None => None
  | Some(h) => {
      let fw = Int.toFloat(nativeW)
      let fh = Int.toFloat(nativeH)
      let clampX = v => Math.max(0., Math.min(fw, v))
      let clampY = v => Math.max(0., Math.min(fh, v))
      // Every court landmark the fit can place in front of the horizon,
      // clamped into the frame (off-frame baselines just pull to the edge).
      let points =
        anchors
        ->Array.filterMap(((_, w)) => projectVisible(h, w))
        ->Array.map(((x, y)) => (clampX(x), clampY(y)))
      if points->Array.length < 4 {
        None
      } else {
        let minX = points->Array.reduce(fw, (acc, (x, _)) => Math.min(acc, x))
        let maxX = points->Array.reduce(0., (acc, (x, _)) => Math.max(acc, x))
        let w = maxX -. minX
        if w < 1. {
          None
        } else {
          let floorEven = v => {
            let i = Math.floor(Math.max(0., v))->Float.toInt
            i - mod(i, 2)
          }
          let x0 = floorEven(clampX(minX -. sideFrac *. w))
          let x1 = clampX(maxX +. sideFrac *. w)
          let cw = floorEven(x1 -. Int.toFloat(x0))
          // Never the top or the bottom: the courts to tell ours from are
          // beside it, and the ball flies above and lands below whatever the
          // lines span.
          if Int.toFloat(cw) < minCropFrac *. fw {
            None
          } else if cw >= nativeW - 2 {
            None // the court spans the frame: nothing to gain
          } else {
            Some({ClipCrop.x: x0, y: 0, width: cw, height: floorEven(fh)})
          }
        }
      }
    }
  }
}

// ── Solve payload ────────────────────────────────────────────────────────────
// Exactly what Confirm persists — and what the live preview solves, so the
// preview shows the calibration the analysis will actually use. Challenge
// clips are cropped to the analysis region before upload, so the server's
// court pkl must live in that region's pixel space (it is matched to clips
// by frame size); `offset` maps that space back onto the native frame.

type solvePayload = {
  width: int,
  height: int,
  corners: array<Tails.courtCorner>,
  offset: (float, float),
  // the crop's place in the full frame: the server's optical-centre estimate
  frame: Tails.courtFrame,
}

let solvePayload = (placed: array<placedAnchor>, ~nativeW: int, ~nativeH: int): solvePayload => {
  let corners =
    placed->Array.map((a): Tails.courtCorner => {name: a.name, x: a.x, y: a.y, state: stateOf(a)})
  switch cropRegion(placed, nativeW, nativeH) {
  | Some(r) => {
      width: r.width,
      height: r.height,
      corners: corners->Array.map(c => {
        ...c,
        x: c.x -. Int.toFloat(r.x),
        y: c.y -. Int.toFloat(r.y),
      }),
      offset: (Int.toFloat(r.x), Int.toFloat(r.y)),
      frame: {
        nativeWidth: nativeW,
        nativeHeight: nativeH,
        offsetX: Int.toFloat(r.x),
        offsetY: Int.toFloat(r.y),
      },
    }
  | None => {
      width: nativeW,
      height: nativeH,
      corners,
      offset: (0., 0.),
      frame: {nativeWidth: nativeW, nativeHeight: nativeH, offsetX: 0., offsetY: 0.},
    }
  }
}

// Identity of a payload (to 0.1 px): a preview is only shown for the exact
// anchors it was solved from.
let payloadKey = (p: solvePayload) =>
  p.width->Int.toString ++
  "x" ++
  p.height->Int.toString ++
  "+" ++
  Float.toFixed(p.frame.offsetX, ~digits=0) ++
  "," ++
  Float.toFixed(p.frame.offsetY, ~digits=0) ++
  "/" ++
  p.frame.nativeWidth->Int.toString ++
  "x" ++
  p.frame.nativeHeight->Int.toString ++
  p.corners
  ->Array.map(c => c.name ++ "@" ++ Float.toFixed(c.x, ~digits=1) ++ "," ++ Float.toFixed(c.y, ~digits=1))
  ->Array.join(";")

// ── Lens-corrected reprojection ──────────────────────────────────────────────
// The server's solved camera (Tails.kioskCamera) projects any court point
// onto the WARPED frame — the same model tools/graphql_server.KioskCamera
// documents and lib.lens.distort_points applies:
//   c = M·(x, y, 0) + t;  u = K·c / c_z;  warped = distort(u; lensK, k1)
// Unlike the kiosk's own straight-line fit, this bends court lines the way a
// wide lens does, so it is the visual proof that the correction fits.

let lensAnchorsNeeded = 6 // lib.lens: fewer anchors pin k1 to 0

let mat3 = (m: array<float>, (x, y, z): (float, float, float)): (float, float, float) => {
  let e = Array.getUnsafe(m, _)
  (
    e(0) *. x +. e(1) *. y +. e(2) *. z,
    e(3) *. x +. e(4) *. y +. e(5) *. z,
    e(6) *. x +. e(7) *. y +. e(8) *. z,
  )
}

// Court ground point -> warped pixel in the payload's space, or None when it
// is behind the camera or beyond the lens model's valid range. For barrel
// warp (k1 < 0) r·(1 + k1·r²) turns back past r² = 1/(3|k1|): points out
// there "fold" INTO the frame at wrong positions — exactly the clipped
// off-screen corners — so they are reported as not visible.
let lensProject = (cam: Tails.kioskCamera, (wx, wy): (float, float)): option<(float, float)> => {
  let (cx, cy, cz) = mat3(cam.m, (wx, wy, 0.))
  let t = Array.getUnsafe(cam.t, _)
  let (cx, cy, cz) = (cx +. t(0), cy +. t(1), cz +. t(2))
  if cz <= 1e-6 {
    None
  } else {
    let (ux, uy, uw) = mat3(cam.k, (cx, cy, cz))
    let (ux, uy) = (ux /. uw, uy /. uw)
    let l = Array.getUnsafe(cam.lensK, _)
    let (fx, fy, lcx, lcy) = (l(0), l(4), l(2), l(5))
    let xn = (ux -. lcx) /. fx
    let yn = (uy -. lcy) /. fy
    let r2 = xn *. xn +. yn *. yn
    if cam.k1 < 0. && 1. +. 3. *. cam.k1 *. r2 <= 0. {
      None
    } else {
      let factor = 1. +. cam.k1 *. r2
      Some((xn *. factor *. fx +. lcx, yn *. factor *. fy +. lcy))
    }
  }
}

// A court segment as warped-pixel polylines (split where points leave the
// model's valid range), shifted by `offset` into the native frame.
let lensPolylines = (
  cam: Tails.kioskCamera,
  ~offset: (float, float),
  (wa, wb): ((float, float), (float, float)),
): array<array<(float, float)>> => {
  let samples = 40
  let (ox, oy) = offset
  let ((ax, ay), (bx, by)) = (wa, wb)
  let runs = []
  let current = ref([])
  for i in 0 to samples {
    let f = Int.toFloat(i) /. Int.toFloat(samples)
    switch lensProject(cam, (ax +. (bx -. ax) *. f, ay +. (by -. ay) *. f)) {
    | Some((x, y)) => current.contents->Array.push((x +. ox, y +. oy))
    | None =>
      if current.contents->Array.length >= 2 {
        runs->Array.push(current.contents)
      }
      current := []
    }
  }
  if current.contents->Array.length >= 2 {
    runs->Array.push(current.contents)
  }
  runs
}

// Which un-anchored handles would help the lens estimate most: ones the user
// can actually see (inside the frame, clear of the edges — a clipped corner
// dragged to the edge is wrong data), farthest from the frame centre, where
// a wide lens bends lines the most.
let lensSuggestions = (
  fit: courtFit,
  placed: array<placedAnchor>,
  ~nativeW: float,
  ~nativeH: float,
): array<string> => {
  let missing = lensAnchorsNeeded - placed->Array.length
  if fit.stage != Perspective || missing <= 0 {
    []
  } else {
    let margin = 0.04
    anchors
    ->Array.filterMap(((name, _)) =>
      if placed->Array.some(a => a.name == name) {
        None
      } else {
        handlePosition(fit, placed, name)->Option.flatMap(((x, y)) => {
          let (u, v) = (x /. nativeW, y /. nativeH)
          if u < margin || u > 1. -. margin || v < margin || v > 1. -. margin {
            None
          } else {
            let (du, dv) = (u -. 0.5, (v -. 0.5) *. nativeH /. nativeW)
            Some((name, du *. du +. dv *. dv))
          }
        })
      }
    )
    ->Array.toSorted(((_, a), (_, b)) => b -. a)
    ->Array.slice(~start=0, ~end=missing)
    ->Array.map(((name, _)) => name)
  }
}

// ── Tap to place ─────────────────────────────────────────────────────────────
// Until the anchors give the full fit, the court is placed point by point: a
// point is picked on a small court diagram and then tapped in the picture —
// which works whichever way the court lies in the frame, where dragging a
// default court's handles across it does not.

// The order points are offered in (any may be picked instead): the far
// baseline and the near kitchen line first — the long quad a camera behind a
// baseline sees whole — then the rest, corners before centres.
let placeOrder = [
  "far_baseline_left",
  "far_baseline_right",
  "near_kitchen_right",
  "near_kitchen_left",
  "near_baseline_left",
  "near_baseline_right",
  "far_kitchen_left",
  "far_kitchen_right",
  "net_left",
  "net_right",
  "near_kitchen_centre",
  "far_kitchen_centre",
  "near_baseline_centre",
  "far_baseline_centre",
]

// The next point to place: the first in the order with no mark yet.
let nextToPlace = (placed: array<placedAnchor>): option<string> =>
  placeOrder->Array.find(name => !(placed->Array.some(a => a.name == name)))

// A point of the screen (client px) in the frame's native px; None outside the
// frame. `box` is the frame's rectangle on screen (left, top, width, height).
let pointInFrame = (
  ~box as (left, top, w, h): (float, float, float, float),
  ~nativeW: float,
  ~nativeH: float,
  (cx, cy): (float, float),
): option<(float, float)> =>
  w > 0. && h > 0. && cx >= left && cx <= left +. w && cy >= top && cy <= top +. h
    ? Some(((cx -. left) /. w *. nativeW, (cy -. top) /. h *. nativeH))
    : None

// The court diagram: a schematic, not to scale — three columns a unit apart
// and the five lines across (far baseline at 0, net at 2, near baseline at 4)
// spread so every point is a fingertip from the next (to scale, the kitchen
// lines sit a third as far from the net as the baselines do).
let diagramKitchen = 0.85
let diagramPoint = ((wx, wy): (float, float)): (float, float) => {
  let depth = Math.abs(wy)
  let row =
    depth <= kitchenDepth
      ? depth /. kitchenDepth *. diagramKitchen
      : diagramKitchen +. (depth -. kitchenDepth) /. (halfLen -. kitchenDepth) *. (2. -. diagramKitchen)
  (wx /. halfWid +. 1., 2. +. (wy < 0. ? -.row : row))
}
