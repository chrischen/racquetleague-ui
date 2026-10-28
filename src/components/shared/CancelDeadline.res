// When a player may still leave an event, as the server decides it (the
// backend's Event Workflow.removeRsvp): before the event's cancellation
// deadline, anyone; after it, a player who holds a place only within the
// first 30 minutes after joining. A waitlisted or pending player may always
// leave. The join time is the RSVP's own (Rsvp.joinTime, epoch ms), so a
// join mutation has to select it for the grace to show right away.

let graceMinutes = 30.

// The minutes left of the grace a recent join gets, if any.
let graceMinutesLeft = (~joinTime: option<float>): option<float> =>
  joinTime->Option.flatMap(joinTime => {
    let left =
      graceMinutes -. DateFns.differenceInMinutes(Js.Date.make(), Js.Date.fromFloat(joinTime))
    left > 0. ? Some(left) : None
  })

// Whether Leave is refused: the deadline has passed, the player holds a place,
// and their grace (if they had one) is over.
let leaveLocked = (~deadlinePassed: bool, ~holdsSpot: bool, ~joinTime: option<float>): bool =>
  deadlinePassed && holdsSpot && graceMinutesLeft(~joinTime)->Option.isNone
