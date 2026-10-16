// The numbers the event manager shows beside its players (#1, #2, ...).
//
// A player is numbered by when they joined the event, so the number an
// organiser calls out at the desk stays theirs all evening: a rating sync, a
// switch to club ratings or a late RSVP no longer reshuffles everyone. The
// numbers are worked out afresh on every load from what the server and the
// local store already hold, rather than kept in a map of their own.
//
// THE ORDER. RSVPs by join time, then by their database sequence (rsvpId) when
// two share a time. The server lists them in that order too, so an RSVP with
// no time (mock data) keeps its place in the list it came in. Walk-ins join
// when the organiser adds them, and that time slots them in among the RSVPs: an
// RSVP made after a walk-in arrived takes the next number rather than pushing
// the walk-in down. Walk-ins added before those times were recorded come last,
// in the order they were added.
//
// Only the numbers depend on this. The manager keeps its players sorted by
// rating, the order the solver takes them in.
open Rating

type joinKey = {
  id: string,
  // When they joined, epoch ms: the RSVP's join time, or for a walk-in the
  // moment it was added. None for an RSVP the server sent without one, and for
  // a walk-in added before times were kept.
  joinedAt: option<float>,
  // The RSVP's database sequence, for a tie on time. None for walk-ins.
  rsvpId: option<int>,
}

// Who the manager lists: the going list (waitlist overflow included) and
// pending requests. Invited players (listType 2) have not said they are
// coming, cancelled ones (3, kept by the server for their payment) have left,
// and declined ones (4) said no, so all three are left out.
let isListed = (listType: option<int>) =>
  switch listType {
  | Some(2) | Some(3) | Some(4) => false
  | _ => true
  }

type entry = {
  key: joinKey,
  // A walk-in with no recorded time: after everyone else.
  late: bool,
  // Position in the input, RSVPs first: the last word, so the order is total.
  position: int,
}

let compareEntries = (a: entry, b: entry): Ordering.t =>
  if a.late != b.late {
    a.late ? 1. : -1.
  } else {
    switch (a.key.joinedAt, b.key.joinedAt) {
    // A timeless RSVP counts as joining before any recorded time.
    | (None, Some(_)) => -1.
    | (Some(_), None) => 1.
    | (Some(x), Some(y)) if x != y => x < y ? -1. : 1.
    | _ =>
      switch (a.key.rsvpId, b.key.rsvpId) {
      | (Some(x), Some(y)) if x != y => x < y ? -1. : 1.
      | (Some(_), None) => -1.
      | (None, Some(_)) => 1.
      | _ => Int.toFloat(a.position - b.position)
      }
    }
  }

// Player id -> number, 1..N in join order. `rsvps` in the order the connection
// lists them, `guests` in the order they were saved. An id met twice keeps its
// first number.
let assign = (~rsvps: array<joinKey>, ~guests: array<joinKey>): Js.Dict.t<int> => {
  let offset = rsvps->Array.length
  let entries =
    rsvps
    ->Array.mapWithIndex((key, position) => {key, late: false, position})
    ->Array.concat(
      guests->Array.mapWithIndex((key, i) => {
        key: {...key, rsvpId: None},
        late: key.joinedAt->Option.isNone,
        position: offset + i,
      }),
    )
  let numbers = Js.Dict.empty()
  let next = ref(1)
  entries
  ->Array.toSorted(compareEntries)
  ->Array.forEach(({key}) =>
    if numbers->Js.Dict.get(key.id)->Option.isNone {
      numbers->Js.Dict.set(key.id, next.contents)
      next := next.contents + 1
    }
  )
  numbers
}

// Puts the players' current numbers on the players a set of rounds carries.
// Every match holds a snapshot of its players, numbers included, taken on the
// device and at the moment it was drawn (or exported), so stored and imported
// rounds would otherwise show numbers the check-in list no longer agrees with.
// A player the list no longer has keeps the number they were drawn with.
// Matches with nothing to change come back as they were.
let restamp = (
  rounds: array<array<CompletedMatchEntity.t<'a>>>,
  ~players: array<Player.t<'b>>,
): array<array<CompletedMatchEntity.t<'a>>> => {
  let numbers = players->Array.map(p => (p.id, p.intId))->Js.Dict.fromArray
  let numberOf = (p: Player.t<'a>) => numbers->Js.Dict.get(p.id)->Option.getOr(p.intId)
  let stamp = (team: array<Player.t<'a>>) =>
    team->Array.some(p => numberOf(p) != p.intId)
      ? team->Array.map(p => {...p, intId: numberOf(p)})
      : team
  rounds->Array.map(round =>
    round->Array.map(m => {
      let (team1, team2) = m.match
      let (stamped1, stamped2) = (stamp(team1), stamp(team2))
      stamped1 === team1 && stamped2 === team2 ? m : {...m, match: (stamped1, stamped2)}
    })
  )
}
