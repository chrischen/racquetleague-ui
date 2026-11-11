%%raw("import { t } from '@lingui/macro'")

/* The court bookings an event was made from (imported booking emails), in the
   event page's Location section: `Summary` is the collapsed header's line
   ("2 court reservations"), `make` the block the expanded section opens
   with, one row per booking with its court, times, reservation number, who
   booked it and a link to it on the booking site. A booking cancelled while
   the event goes on is struck through. The API lists bookings only to the
   event's participants; for anyone else both render nothing. `Forward`
   follows them with the club's forwarding address (<slug>@), where a full
   member forwards a court they booked for the event so it's added here. */

module Fragment = %relay(`
  fragment EventBookings_event on Event {
    timezone
    endDate
    deleted
    # The API answers it only to the club's owner and full members, the
    # people a forward to it is posted for.
    club {
      eventsForwardingAddress
    }
    bookings {
      court
      startDate
      endDate
      provider
      reference
      url
      cancelled
      bookedBy {
        id
        lineUsername
      }
    }
  }
`)

let confirmed = (data: Fragment.Types.fragment) => data.bookings->Array.filter(b => !b.cancelled)

module Summary = {
  @react.component
  let make = (~event) => {
    let ts = Lingui.UtilString.t
    let data = Fragment.use(event)
    switch confirmed(data)->Array.length {
    | 0 => React.null
    | 1 =>
      <span className="block font-mono text-[10px] text-gray-400 dark:text-gray-500">
        {ts`1 court reservation`->React.string}
      </span>
    | n =>
      <span className="block font-mono text-[10px] text-gray-400 dark:text-gray-500">
        {ts`${n->Int.toString} court reservations`->React.string}
      </span>
    }
  }
}

@react.component
let make = (~event) => {
  let ts = Lingui.UtilString.t
  let data = Fragment.use(event)
  let intl = ReactIntl.useIntl()
  let time = (d: Util.Datetime.t) =>
    intl->ReactIntl.Intl.formatTimeWithOptions(
      d->Util.Datetime.toDate,
      ReactIntl.dateTimeFormatOptions(
        ~hour=#"2-digit",
        ~minute=#"2-digit",
        ~timeZone=?data.timezone,
        (),
      ),
    )
  switch data.bookings {
  | [] => React.null
  | bookings =>
    let live = confirmed(data)->Array.length
    <div className="mb-4">
      <div className="mb-2 flex items-center justify-between gap-3">
        <h3 className="text-sm font-semibold text-gray-900 dark:text-gray-100">
          {(Array.length(bookings) > 1 ? ts`Court reservations` : ts`Court reservation`)->React.string}
        </h3>
        <span className="font-mono text-[10px] text-gray-400 dark:text-gray-500">
          {(live == 1 && Array.length(bookings) == 1
            ? ts`Confirmed`
            : ts`${live->Int.toString} confirmed`)->React.string}
        </span>
      </div>
      <div
        className="divide-y divide-gray-100 overflow-hidden rounded-lg border border-gray-200 dark:divide-[#34353a] dark:border-[#34353a]">
        {bookings
        ->Array.mapWithIndex((b, i) => {
          let court = b.court->Option.getOr(ts`Court`)
          <div
            key={Int.toString(i)}
            className={Util.cx([
              "flex items-center gap-2.5 bg-gray-50 px-3 py-2.5 dark:bg-[#222326]",
              b.cancelled ? "line-through opacity-60" : "",
            ])}>
            <IsometricPickleballCourtIcon
              className="h-7 w-8 flex-shrink-0 text-gray-400 dark:text-gray-500"
            />
            <div className="min-w-0 flex-1">
              <div className="flex flex-wrap items-baseline gap-x-2 gap-y-0.5">
                <span className="text-xs font-semibold text-gray-900 dark:text-gray-100">
                  {court->React.string}
                </span>
                <span className="font-mono text-[10px] text-gray-500 dark:text-gray-400">
                  {(time(b.startDate) ++ "–" ++ time(b.endDate))->React.string}
                </span>
              </div>
              <p className="mt-0.5 truncate font-mono text-[9px] text-gray-400 dark:text-gray-500">
                {b.reference->Option.getOr("")->React.string}
                {b.bookedBy
                ->Option.flatMap(u => u.lineUsername)
                ->Option.map(name =>
                  ((b.reference->Option.isSome ? " · " : "") ++ ts`booked by` ++ " " ++ name)->React.string
                )
                ->Option.getOr(React.null)}
              </p>
            </div>
            {b.url
            ->Option.map(url =>
              <a
                href=url
                target="_blank"
                rel="noopener noreferrer"
                onClick={e =>
                  if InstallPwa.openInSystemSafari(url) {
                    ReactEvent.Mouse.preventDefault(e)
                  }}
                ariaLabel={ts`Open on ${Util.externalSource(url)}`}
                className="inline-flex h-8 w-8 flex-shrink-0 items-center justify-center rounded-md text-gray-400 transition-colors hover:bg-white hover:text-gray-900 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:hover:bg-[#2a2b30] dark:hover:text-gray-100">
                <Lucide.ExternalLink size=13 \"aria-hidden"="true" />
              </a>
            )
            ->Option.getOr(React.null)}
          </div>
        })
        ->React.array}
      </div>
    </div>
  }
}

@val @scope(("navigator", "clipboard"))
external writeText: string => promise<unit> = "writeText"

/* Where to forward this event's court reservations: the club's forwarding
   address. A booking forwarded there from a full member's own email joins the
   club's event at the same venue, sport and time, with them as its booker, so
   it's offered only while the event is on and still to come. */
module Forward = {
  @react.component
  let make = (~event) => {
    let ts = Lingui.UtilString.t
    let data = Fragment.use(event)
    let (copied, setCopied) = React.useState(() => false)
    React.useEffect(() =>
      copied
        ? {
            let timer = setTimeout(() => setCopied(_ => false), 1600)
            Some(() => clearTimeout(timer))
          }
        : None
    , [copied])
    let upcoming =
      data.endDate
      ->Option.map(d => d->Util.Datetime.toDate->Js.Date.getTime > Js.Date.now())
      ->Option.getOr(false)
    switch (data.club->Option.flatMap(c => c.eventsForwardingAddress), data.deleted, upcoming) {
    | (Some(address), None, true) =>
      let copy = async () =>
        try {
          await writeText(address)
          setCopied(_ => true)
        } catch {
        | _ => setCopied(_ => false)
        }
      <div
        className="mb-4 flex items-start gap-2.5 rounded-lg border border-dashed border-gray-200 px-3 py-2.5 dark:border-[#34353a]">
        <Lucide.Forward
          size=14
          className="mt-0.5 flex-shrink-0 text-gray-400 dark:text-gray-500"
          \"aria-hidden"="true"
        />
        <div className="min-w-0 flex-1">
          <p className="text-xs leading-relaxed text-gray-600 dark:text-gray-300">
            {ts`Booked a court for this event? Forward its reservation email to this address from your own email, and the court is added here with you as its booker.`->React.string}
          </p>
          <div className="mt-1.5 flex min-w-0 items-center gap-1">
            <code
              title=address
              className="min-w-0 select-all truncate rounded bg-gray-100 px-1.5 py-0.5 font-mono text-xs font-semibold text-gray-800 dark:bg-[#191a1d] dark:text-gray-100">
              {address->React.string}
            </code>
            <button
              type_="button"
              onClick={_ => copy()->ignore}
              ariaLabel={ts`Copy the forwarding address`}
              className="inline-flex h-7 w-7 flex-shrink-0 items-center justify-center rounded-md text-gray-500 transition-colors hover:bg-gray-100 hover:text-gray-900 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:hover:bg-[#34353a] dark:hover:text-white">
              {copied
                ? <Lucide.Check size=14 \"aria-hidden"="true" />
                : <Lucide.Copy size=14 \"aria-hidden"="true" />}
            </button>
            {copied
              ? <span className="font-mono text-[10px] text-gray-500 dark:text-gray-400" role="status">
                  {ts`Copied!`->React.string}
                </span>
              : React.null}
          </div>
        </div>
      </div>
    | _ => React.null
    }
  }
}
