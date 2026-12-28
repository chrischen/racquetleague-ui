/* Where the Matchmaking page is: the play queues of a region's venues. The
   queues are pickleball's, so the page sits in that sport. */
let path = "/e/pickleball/matchmaking"
let venueParam = "venue"
/* What `venue` is for the region's own queues: playing at any venue. */
let anywhere = "tokyo"
let regionPath = path ++ "?" ++ venueParam ++ "=" ++ anywhere
/* The page with a venue's queues open (a Location's id). */
let venuePath = (locationId: string): string =>
  path ++ "?" ++ venueParam ++ "=" ++ encodeURIComponent(locationId)
