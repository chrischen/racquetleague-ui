%%raw("import { t } from '@lingui/macro'")
open Lingui.Util

module Query = %relay(`
  query PkLocationPageQuery(
    $id: ID!
    $after: String
    $first: Int
    $before: String
    $afterDate: Datetime
    $availabilityFromDate: String!
    $availabilityToDate: String!
  ) {
    location(id: $id) {
      id
      name
      details
      address
      links
      playQueue { id }
      practiceQueue { id }
    }
    ...PkEventsListFragment @arguments(
      after: $after
      first: $first
      before: $before
      afterDate: $afterDate
      filters: { locationId: $id }
    )
    ...PkEventsAvailabilityDay_query @arguments(
      fromDate: $availabilityFromDate
      toDate: $availabilityToDate
      locationId: $id
      byLocation: true
    )
    events(after: $after, first: $first, before: $before, filters: { locationId: $id }, afterDate: $afterDate) {
      ...PinsMap_eventConnection
    }
  }
`)

type loaderData = PkLocationPageQuery_graphql.queryRef
@module("react-router-dom")
external useLoaderData: unit => WaitForMessages.data<loaderData> = "useLoaderData"

@react.component
let make = () => {
  let data = useLoaderData()
  let {fragmentRefs, location, events} = Query.usePreloaded(~queryRef=data.data)
  let (selectedLocationId, setSelectedLocationId) = React.useState((): option<string> => None)
  let onHoverLocation = (locationId: option<string>) => setSelectedLocationId(_ => locationId)

  <WaitForMessages>
    {() =>
      location
      ->Option.map(loc =>
        <div className="flex flex-col h-full overflow-y-auto">
          <div className="px-4 py-3 border-b border-gray-200 dark:border-[#2a2b30]">
            <h1 className="text-lg font-semibold text-gray-900 dark:text-white">
              {loc.name->Option.getOr("?")->React.string}
            </h1>
            {loc.details
            ->Option.map(d =>
              <p className="font-mono text-xs text-gray-500 dark:text-gray-400 mt-1">
                {d->React.string}
              </p>
            )
            ->Option.getOr(React.null)}
            {loc.address
            ->Option.map(addr => {
              let defaultLink = loc.links->Option.flatMap(links => links->Array.get(0))
              let mapsUrl = defaultLink->Option.getOr(`https://maps.google.com/?q=${addr}`)
              <a
                href=mapsUrl
                target="_blank"
                rel="noopener noreferrer"
                className="font-mono text-xs text-gray-500 dark:text-gray-400 mt-0.5 block hover:underline">
                {addr->React.string}
              </a>
            })
            ->Option.getOr(React.null)}
          </div>
          <div className="h-48 border-b border-gray-200 dark:border-[#2a2b30] flex-shrink-0">
            <PinsMap
              connection={events.fragmentRefs}
              onLocationClick={location => setSelectedLocationId(_ => Some(location.id))}
              selected=?selectedLocationId
            />
          </div>
          // The way to the venue's play queues, on the Matchmaking page;
          // nothing for a venue that has none.
          {loc.playQueue->Option.isSome || loc.practiceQueue->Option.isSome
            ? <div id="play-queue" className="flex-shrink-0 px-4 py-4">
                <LangProvider.Router.Link
                  to={MatchmakingLink.venuePath(loc.id)}
                  className="group flex items-center justify-between gap-4 rounded-xl border border-gray-800 bg-[#11151b] px-4 py-4 text-white transition-colors hover:border-lime-300 focus:outline-none focus-visible:ring-2 focus-visible:ring-lime-300 md:px-5">
                  <span className="flex min-w-0 items-center gap-3">
                    <span
                      className="flex h-11 w-11 flex-shrink-0 items-center justify-center rounded-lg border border-lime-300 bg-lime-300/10 text-lime-300">
                      <Lucide.Swords className="h-5 w-5" \"aria-hidden"="true" />
                    </span>
                    <span className="min-w-0">
                      <span
                        className="block font-mono text-[10px] font-bold uppercase tracking-[0.16em] text-lime-300">
                        {t`Matchmaking`}
                      </span>
                      <span className="block text-base font-extrabold">
                        {t`Find a game at this venue`}
                      </span>
                      <span className="mt-0.5 block text-xs text-gray-400">
                        {t`Pick a time and get matched with players near your level.`}
                      </span>
                    </span>
                  </span>
                  <span
                    className="inline-flex flex-shrink-0 items-center gap-1 rounded-md bg-lime-300 px-3 py-2 text-xs font-extrabold text-gray-950 transition-opacity group-hover:opacity-90">
                    {t`Open`}
                    <Lucide.ChevronRight size=14 \"aria-hidden"="true" />
                  </span>
                </LangProvider.Router.Link>
              </div>
            : React.null}
          <PkEventsList events=fragmentRefs onHoverLocation showInlineCourts=true />
        </div>
      )
      ->Option.getOr(<div className="p-6 text-gray-500"> {t`Location not found`} </div>)}
  </WaitForMessages>
}
