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
      ...PlayQueueCard_location
    }
    viewer {
      ...PlayQueueCard_viewer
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
  let {fragmentRefs, location, events, viewer} = Query.usePreloaded(~queryRef=data.data)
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
          // The venue's play queues; nothing for a venue that has none.
          <div className="flex-shrink-0 px-4 py-4 empty:hidden">
            <PlayQueueCard
              location=Some(loc.fragmentRefs) viewer={viewer->Option.map(v => v.fragmentRefs)}
            />
          </div>
          <PkEventsList events=fragmentRefs onHoverLocation showInlineCourts=true />
        </div>
      )
      ->Option.getOr(<div className="p-6 text-gray-500"> {t`Location not found`} </div>)}
  </WaitForMessages>
}
