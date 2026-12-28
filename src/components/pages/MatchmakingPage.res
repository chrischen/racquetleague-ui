%%raw("import { t } from '@lingui/macro'")
open Lingui.Util

/* Matchmaking: where a player goes to queue. The page is a region's (Tokyo,
   the only one yet): first the region itself, to play at any of its venues,
   then its venues, the busiest first; and under them the queues of whichever
   is chosen (PlayQueueCard).

   What is chosen is in the URL (`?venue=`: a venue's id, or the region's
   name), so a link opens the page on it. With none, the page goes to what
   was last opened here, else the region. */

module Query = %relay(`
  query MatchmakingPageQuery($venue: ID!, $hasVenue: Boolean!) {
    playQueueRegion {
      id
      waiting
      playQueue { id }
      practiceQueue { id }
      ...PlayQueueCard_region
      venues {
        waiting
        location { id name }
      }
    }
    location(id: $venue) @include(if: $hasVenue) {
      id
      name
      playQueue { id }
      practiceQueue { id }
      ...PlayQueueCard_location
    }
    viewer {
      user { id }
      ...PlayQueueCard_viewer
    }
  }
`)

type loaderData = MatchmakingPageQuery_graphql.queryRef
@module("react-router-dom")
external useLoaderData: unit => WaitForMessages.data<loaderData> = "useLoaderData"

/* The venue last opened on this page, kept by the browser. */
let lastVenueKey = "pkuru:matchmaking-venue"
let lastVenue = (): option<string> =>
  try {
    Dom.Storage2.localStorage->Dom.Storage2.getItem(lastVenueKey)
  } catch {
  | _ => None
  }
let rememberVenue = (id: string) =>
  try {
    Dom.Storage2.localStorage->Dom.Storage2.setItem(lastVenueKey, id)
  } catch {
  | _ => ()
  }

let waitingText = (n: int): string => {
  let ts = Lingui.UtilString.t
  let count = n->Int.toString
  n == 1 ? ts`1 player waiting` : ts`${count} players waiting`
}

type venue = {id: string, name: string, waiting: int}

@react.component
let make = () => {
  let ts = Lingui.UtilString.t
  let data = useLoaderData()
  let {playQueueRegion: region, location, viewer} = Query.usePreloaded(~queryRef=data.data)
  let navigate = LangProvider.Router.useNavigate()
  let signedIn = viewer->Option.flatMap(v => v.user)->Option.isSome

  let listed: array<venue> = region.venues->Array.map(v => {
    id: v.location.id,
    name: v.location.name->Option.getOr("?"),
    waiting: v.waiting,
  })
  // The venue that is open is always on the list, also with nobody waiting.
  let venues = switch location {
  | Some(loc) if !(listed->Array.some(v => v.id == loc.id)) =>
    Array.concat(listed, [{id: loc.id, name: loc.name->Option.getOr("?"), waiting: 0}])
  | _ => listed
  }
  let openId = location->Option.map(l => l.id)
  let {search} = LangProvider.Router.useLocation()
  let chosen = Router.SearchParams.make(search)->Router.SearchParams.get(MatchmakingLink.venueParam)
  let anywhere = chosen == Some(MatchmakingLink.anywhere)
  let hasRegionQueue = region.playQueue->Option.isSome || region.practiceQueue->Option.isSome

  // With nothing chosen in the URL: what was last opened here, else the
  // region.
  React.useEffect1(() => {
    switch chosen {
    | Some(what) => rememberVenue(what)
    | None =>
      navigate(
        switch lastVenue() {
        | Some(id) if id != MatchmakingLink.anywhere => MatchmakingLink.venuePath(id)
        | _ => MatchmakingLink.regionPath
        },
        Some({replace: true}),
      )
    }
    None
  }, [chosen])

  <WaitForMessages>
    {() =>
      <div className="h-full flex-1 overflow-y-auto bg-gray-50 dark:bg-[#18191c]">
        <header className="border-b border-gray-200 bg-white dark:border-[#2a2b30] dark:bg-[#222326]">
          <div className="mx-auto max-w-6xl px-4 py-4 md:px-6">
            <h1 className="text-2xl font-semibold text-gray-950 dark:text-white"> {t`Matchmaking`} </h1>
            <p className="mt-1 text-sm text-gray-500 dark:text-gray-400">
              {t`Pick a venue and a time, and get matched into a competitive or practice game.`}
            </p>
          </div>
        </header>
        <main className="mx-auto max-w-6xl px-4 py-5 pb-24 md:px-6 md:pb-10">
          <section ariaLabelledby="matchmaking-region">
            <LangProvider.Router.Link
              to=MatchmakingLink.regionPath
              className={"flex flex-wrap items-center justify-between gap-x-4 gap-y-2 rounded-xl border-2 bg-[#11151b] px-4 py-4 text-white transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-lime-300 md:px-5 " ++ (
                anywhere ? "border-lime-300" : "border-gray-800 hover:border-gray-500"
              )}>
              <div className="flex min-w-0 items-center gap-3">
                <span
                  className="flex h-11 w-11 flex-shrink-0 items-center justify-center rounded-lg border border-lime-300 bg-lime-300/10 text-lime-300">
                  <Lucide.Map size=20 \"aria-hidden"="true" />
                </span>
                <div className="min-w-0">
                  <p className="font-mono text-[10px] font-bold uppercase tracking-[0.16em] text-lime-300">
                    {t`Region`}
                  </p>
                  <h2 id="matchmaking-region" className="truncate text-xl font-extrabold">
                    {t`Tokyo`}
                  </h2>
                  <p className="mt-0.5 text-xs text-gray-400">
                    {t`Play at any venue: matched with players and open events across the region.`}
                  </p>
                </div>
              </div>
              <div className="flex items-center gap-2 text-gray-200">
                <Lucide.Users size=18 className="text-lime-300" \"aria-hidden"="true" />
                <span className="text-lg font-extrabold"> {waitingText(region.waiting)->React.string} </span>
              </div>
            </LangProvider.Router.Link>
            <h3
              className="mb-2 mt-5 font-mono text-[10px] font-bold uppercase tracking-[0.14em] text-gray-500 dark:text-gray-400">
              {t`Venues`}
            </h3>
            {venues->Array.length == 0
              ? <p
                  className="rounded-lg border border-dashed border-gray-300 px-4 py-6 text-center text-sm text-gray-500 dark:border-[#3a3b40] dark:text-gray-400">
                  {t`Nobody is in a queue yet. Open a venue's page to start its queue.`}
                  {" "->React.string}
                  <LangProvider.Router.Link
                    to="/e/pickleball/map"
                    className="font-semibold text-gray-900 underline-offset-2 hover:underline dark:text-gray-100">
                    {t`Find a venue`}
                  </LangProvider.Router.Link>
                </p>
              : <ul className="grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
                  {venues
                  ->Array.map(v => {
                    let selected = Some(v.id) == openId
                    <li key=v.id>
                      <LangProvider.Router.Link
                        to={MatchmakingLink.venuePath(v.id)}
                        className={"flex h-full items-center justify-between gap-3 rounded-lg border px-4 py-3 transition-colors focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] " ++ (
                          selected
                            ? "border-[#94c93a] bg-[#bdf25d]/20 dark:border-[#bdf25d] dark:bg-[#bdf25d]/10"
                            : "border-gray-200 bg-white hover:border-gray-400 dark:border-[#2a2b30] dark:bg-[#222326] dark:hover:border-gray-500"
                        )}>
                        <span className="min-w-0">
                          <span className="block truncate text-sm font-semibold text-gray-900 dark:text-gray-100">
                            {v.name->React.string}
                          </span>
                          <span className="mt-0.5 block font-mono text-[11px] text-gray-500 dark:text-gray-400">
                            {(v.waiting == 0 ? ts`No one waiting` : waitingText(v.waiting))->React.string}
                          </span>
                        </span>
                        <span
                          className={"flex h-8 min-w-[2rem] flex-shrink-0 items-center justify-center rounded-full px-2 font-mono text-sm font-bold " ++ (
                            v.waiting > 0
                              ? "bg-[#bdf25d] text-gray-950"
                              : "bg-gray-100 text-gray-400 dark:bg-[#2a2b30] dark:text-gray-500"
                          )}
                          ariaHidden=true>
                          {v.waiting->Int.toString->React.string}
                        </span>
                      </LangProvider.Router.Link>
                    </li>
                  })
                  ->React.array}
                </ul>}
          </section>
          {switch location {
          | None if anywhere =>
            <section className="mt-6" ariaLabel={ts`Tokyo`}>
              {if !hasRegionQueue {
                <p
                  className="rounded-lg border border-dashed border-gray-300 px-4 py-6 text-center text-sm text-gray-500 dark:border-[#3a3b40] dark:text-gray-400">
                  {t`This venue has no play queue yet.`}
                </p>
              } else if !signedIn {
                <p
                  className="rounded-lg border border-dashed border-gray-300 px-4 py-6 text-center text-sm text-gray-500 dark:border-[#3a3b40] dark:text-gray-400">
                  {t`Sign in to join a queue.`}
                </p>
              } else {
                <PlayQueueCard
                  key=MatchmakingLink.anywhere
                  region=region.fragmentRefs
                  viewer={viewer->Option.map(v => v.fragmentRefs)}
                />
              }}
            </section>
          | None => React.null
          | Some(loc) =>
            <section className="mt-6" ariaLabel={loc.name->Option.getOr("")}>
              {if loc.playQueue->Option.isNone && loc.practiceQueue->Option.isNone {
                <p
                  className="rounded-lg border border-dashed border-gray-300 px-4 py-6 text-center text-sm text-gray-500 dark:border-[#3a3b40] dark:text-gray-400">
                  {t`This venue has no play queue yet.`}
                </p>
              } else if !signedIn {
                <p
                  className="rounded-lg border border-dashed border-gray-300 px-4 py-6 text-center text-sm text-gray-500 dark:border-[#3a3b40] dark:text-gray-400">
                  {t`Sign in to join a queue.`}
                </p>
              } else {
                // Keyed by venue: what was ticked for one is not another's.
                <PlayQueueCard
                  key=loc.id
                  location=loc.fragmentRefs
                  viewer={viewer->Option.map(v => v.fragmentRefs)}
                />
              }}
            </section>
          }}
        </main>
      </div>}
  </WaitForMessages>
}
