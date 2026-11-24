// A tap on the Check call replay's picture: which bounce mark it is on.
//
// A mark is what the overlay draws for a bounce — its ground ring at the
// contact pixel and its label under it — all in the clip's frame pixels.
// A finger is wider than a ring, so a tap counts within `reach` of the mark
// (the caller's touch radius, in the same pixels); of several, the nearest.

type mark = {
  index: int,
  // The contact pixel, and the ring's half width around it.
  x: float,
  y: float,
  half: float,
  // The label's baseline, under the ring.
  labelY: float,
}

// How far a point is from a mark: 0 anywhere on the ring's width from the
// contact down to the label.
let distance = (mark: mark, ~x: float, ~y: float) => {
  let dx = Math.max(Math.abs(x -. mark.x) -. mark.half, 0.)
  let dy = y < mark.y ? mark.y -. y : y > mark.labelY ? y -. mark.labelY : 0.
  Math.hypot(dx, dy)
}

let pick = (marks: array<mark>, ~x: float, ~y: float, ~reach: float): option<int> =>
  marks
  ->Array.map(mark => (mark.index, distance(mark, ~x, ~y)))
  ->Array.filter(((_, d)) => d <= reach)
  ->Array.reduce(None, (best, (index, d)) =>
    switch best {
    | Some((_, nearest)) if nearest <= d => best
    | _ => Some((index, d))
    }
  )
  ->Option.map(fst)
