// Storybook support for LeagueRatingCard.stories.tsx; the app never imports
// this. LeagueRatingCard is the league rating on LeaguePlayerPage: the ordinal
// the standings sort by (mu − 3σ), on a DUPR 2.0–8.0 track beside mu and the
// floor inactivity can push the ordinal back down to. `dupr` links a DUPR
// account: 3.62 doubles (established) with a provisional 3.41 singles, or a
// provisional 3.18 doubles and no singles.

@genType @react.component
let make = (
  ~player: [#newPlayer | #belowScale | #regular | #established | #elite]=#regular,
  ~pickleball=true,
  ~dupr: [#notLinked | #synced | #provisional]=#notLinked,
) => {
  let (mu, sigma) = switch player {
  // Unrated: the default rating, so the ordinal already sits on the floor.
  | #newPlayer => (25.0, Rating.Rating.makeDefault().sigma)
  // A losing start: the ordinal is below DUPR 2.0 and pins to the track's start.
  | #belowScale => (5.0, 7.6)
  | #regular => (31.4, 5.3)
  | #established => (48.6, 3.6)
  // DUPR 7.6: the labels near the right end stay inside the track.
  | #elite => (131.0, 2.8)
  }
  <div className="max-w-3xl p-4">
    <LeagueRatingCard
      mu
      sigma
      estimatedDupr=?{pickleball ? Some(Rating.guessDupr(mu)) : None}
      officialDupr=?{switch dupr {
      | #notLinked => None
      | #synced =>
        Some({doubles: Some(3.62), doublesReliable: true, singles: Some(3.41), singlesReliable: false})
      | #provisional =>
        Some({doubles: Some(3.18), doublesReliable: false, singles: None, singlesReliable: false})
      }}
    />
  </div>
}
