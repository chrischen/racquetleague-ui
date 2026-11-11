// Which rounds of a session are mixed doubles.
//
// The organizer can make any round mixed (or not) with its reset buttons; that
// choice is pinned to the round. Every other round is decided automatically
// when the event's automatic mixed rounds are on, from the women checked in for
// that round:
//
//   - enough women to mix every court in play (two per court): every 2nd round;
//   - at least two, enough to mix the top court: every 3rd round;
//   - fewer than two: never.
//
// "Every 2nd round" counts from the last mixed round, whatever made it mixed: a
// round is due once that many rounds minus one have gone by unmixed. The first
// due round of a session is round 2 or 3. A due round that can't be mixed well
// is drawn as usual, and the next round is due again.
//
// The two kinds of mixed round do different things (SolverRounds):
//
//   - Forced (the reset button): every court the women allow is mixed, from
//     court 1 down.
//   - Automatic: the point is to promote women, who tend to be rated lower, to
//     the top court now and then. The round is drawn as usual, then the two
//     strongest women among those playing join the two strongest men on court
//     1, if that makes an even game. Nobody plays who wouldn't have, and the
//     other courts are a regular draw.

open Rating

type format =
  | Unmixed
  | Forced
  | Automatic

type supply =
  | NoMixing
  | TopCourts
  | EveryCourt

let women = (players: array<Player.t<'a>>): int =>
  players->Array.filter(p => p.gender == Gender.Female)->Array.length

let courtsInPlay = (~playerCount: int, ~courtCount: int): int =>
  Js.Math.min_int(courtCount, playerCount / 4)

let supply = (~players: array<Player.t<'a>>, ~courtCount: int): supply => {
  let women = women(players)
  let courts = courtsInPlay(~playerCount=players->Array.length, ~courtCount)
  if women < 2 || courts == 0 {
    NoMixing
  } else if women >= 2 * courts {
    EveryCourt
  } else {
    TopCourts
  }
}

// Rounds from one mixed round to the next.
let interval = (supply: supply): option<int> =>
  switch supply {
  | EveryCourt => Some(2)
  | TopCourts => Some(3)
  | NoMixing => None
  }

// Unmixed rounds since the last mixed one, from each earlier round's format in
// order (or since the session started).
let roundsSinceMixed = (mixedBefore: array<bool>): int => {
  let rec count = (i, n) =>
    if i < 0 || mixedBefore->Array.getUnsafe(i) {
      n
    } else {
      count(i - 1, n + 1)
    }
  count(mixedBefore->Array.length - 1, 0)
}

// How a round is drawn. `pinned` is the organizer's choice for this round, if
// they made one; `mixedBefore` is whether each earlier round came out mixed, in
// order.
let decide = (
  ~pinned: option<bool>,
  ~automatic: bool,
  ~mixedBefore: array<bool>,
  ~players: array<Player.t<'a>>,
  ~courtCount: int,
): format =>
  switch pinned {
  | Some(true) => Forced
  | Some(false) => Unmixed
  | None =>
    let due =
      automatic &&
      switch supply(~players, ~courtCount)->interval {
      | Some(interval) => roundsSinceMixed(mixedBefore) >= interval - 1
      | None => false
      }
    due ? Automatic : Unmixed
  }
