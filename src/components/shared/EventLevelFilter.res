// The events lists' level filter, as the `level` URL param carries it, and as
// the server's EventFilters takes it.
//
//   - AnyLevel (no param): every event.
//   - AllLevelTag ("all"): events the organizer tagged "all level".
//   - AtLeast(dupr) (a number): events whose measured level, the average
//     rating of their top court (Event.topCourtDupr), is at or above it.
//     Level tags don't count: it measures who is going.
type t =
  | AnyLevel
  | AllLevelTag
  | AtLeast(float)

let paramKey = "level"
let allLevelParam = "all"

let ofParam = (param: option<string>): t =>
  switch param {
  | Some(value) if value == allLevelParam => AllLevelTag
  | Some(value) => value->Float.fromString->Option.mapOr(AnyLevel, dupr => AtLeast(dupr))
  | None => AnyLevel
  }

let toParam = (t: t): option<string> =>
  switch t {
  | AnyLevel => None
  | AllLevelTag => Some(allLevelParam)
  | AtLeast(dupr) => Some(dupr->Js.Float.toString)
  }

// EventFilters.level and EventFilters.allLevel.
let level = (t: t): option<float> =>
  switch t {
  | AtLeast(dupr) => Some(dupr)
  | AnyLevel | AllLevelTag => None
  }

let allLevel = (t: t): option<bool> =>
  switch t {
  | AllLevelTag => Some(true)
  | AnyLevel | AtLeast(_) => None
  }

let fromSearchParams = (params: Router.SearchParams.t): t =>
  params->Router.SearchParams.get(paramKey)->ofParam

// Writes the filter into a list's search params, removing the param for any
// level so the default URL stays clean.
let write = (params: Router.SearchParams.t, t: t): Router.SearchParams.t => {
  switch t->toParam {
  | Some(value) => params->Router.SearchParams.set(paramKey, value)
  | None => params->Router.SearchParams.delete(paramKey)
  }
  params
}
