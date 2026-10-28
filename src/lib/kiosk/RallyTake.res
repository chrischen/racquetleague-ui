// What a host keeps of play while the tracker streams (apps/PROTOCOL.md §4):
// the rally in play's footage from where its kept span starts — taken off the
// ring GOP by GOP as it plays, so a rally longer than the ring still clips and
// records whole — handed on with each rally as it ends.

// The rally in play's GOPs so far, oldest first.
type t = {held: array<CaptureSession.gop>}

let empty = {held: []}

let us = seconds => seconds *. 1_000_000.

// The reply's rallies: the one in play (its kept span so far) and those that ended.
type rallies = {
  inPlay: option<DinkHunt.clipSpan>,
  ended: array<DinkHunt.endedRally>,
}

let ofReply = (reply: DinkHunt.streamReply): rallies => {
  inPlay: reply.rally
  ->Option.flatMap(rally => rally->Js.Nullable.toOption)
  ->Option.flatMap(rally => rally.keep),
  ended: reply.rallies->Option.getOr([]),
}

// What to take off the ring for them: the closed GOPs reaching past `fromUs`
// whose keyframe is after `afterUs` (the newest held). None: nothing wanted.
type want = {fromUs: float, afterUs: float}

let want = (take: t, rallies: rallies): option<want> =>
  rallies.ended
  ->Array.map(rally => rally.keep.start)
  ->Array.concat(rallies.inPlay->Option.mapOr([], keep => [keep.start]))
  ->Array.reduce(None, (least, start) =>
    Some(least->Option.mapOr(start, least => Math.min(least, start)))
  )
  ->Option.map(start => {
    fromUs: us(start),
    afterUs: take.held->Array.last->Option.mapOr(neg_infinity, gop => gop.startUs),
  })

let overlaps = (gop: CaptureSession.gop, span: DinkHunt.clipSpan) =>
  gop.endUs > us(span.start) && gop.startUs < us(span.end)

// A rally that ended, with its footage.
type ended = {rally: DinkHunt.endedRally, gops: array<CaptureSession.gop>}

// Fold the GOPs taken for a reply: each ended rally gets the footage of its
// kept span; the rally in play's stays held.
let step = (take: t, rallies: rallies, ~taken: array<CaptureSession.gop>): (t, array<ended>) => {
  let pool = take.held->Array.concat(taken)
  let ended = rallies.ended->Array.map(rally => {
    rally,
    gops: pool->Array.filter(gop => overlaps(gop, rally.keep)),
  })
  let held = switch rallies.inPlay {
  | Some(keep) => pool->Array.filter(gop => gop.endUs > us(keep.start))
  | None => []
  }
  ({held: held}, ended)
}
