%%raw("import { t } from '@lingui/macro'")

/* What a merge (the club events page's Merge, or court bookings grouped from
   emails) left on an event, as a quiet disclosure under the event's tags —
   collapsed by default, since it is background information. Opened, it
   lists the events:
   - on the merged event, each event merged into it, with a link to that
     event's own page (`?stay`, since it normally redirects here), where its
     chat history is;
   - on an event merged into another, the merged event.
   It closes again when the page moves to another event. */

module Fragment = %relay(`
  fragment EventMergeNotes_event on Event {
    id
    timezone
    mergedInto {
      id
      title
      startDate
      endDate
    }
    mergedFrom {
      id
      title
      startDate
      endDate
    }
  }
`)

type linked = {
  id: string,
  title: option<string>,
  startDate: option<Util.Datetime.t>,
  endDate: option<Util.Datetime.t>,
  to: string,
}

@react.component
let make = (~event) => {
  let ts = Lingui.UtilString.t
  let data = Fragment.use(event)
  let intl = ReactIntl.useIntl()
  let (expanded, setExpanded) = React.useState(() => false)
  React.useEffect1(() => {
    setExpanded(_ => false)
    None
  }, [data.id])
  let day = (d: Util.Datetime.t) =>
    intl->ReactIntl.Intl.formatDateWithOptions(
      d->Util.Datetime.toDate,
      ReactIntl.dateTimeFormatOptions(
        ~weekday=#short,
        ~month=#short,
        ~day=#numeric,
        ~timeZone=?data.timezone,
        (),
      ),
    )
  let time = (d: Util.Datetime.t) =>
    intl->ReactIntl.Intl.formatTimeWithOptions(
      d->Util.Datetime.toDate,
      ReactIntl.dateTimeFormatOptions(~hour=#"2-digit", ~minute=#"2-digit", ~timeZone=?data.timezone, ()),
    )
  let when_ = (e: linked) =>
    switch (e.startDate, e.endDate) {
    | (Some(s), Some(en)) => day(s) ++ " · " ++ time(s) ++ "–" ++ time(en)
    | (Some(s), None) => day(s) ++ " · " ++ time(s)
    | _ => ""
    }
  let (label, linked) =
    switch data.mergedInto {
    | Some(into) => (
        ts`Merged into another event`,
        [{id: into.id, title: into.title, startDate: into.startDate, endDate: into.endDate, to: "/events/" ++ into.id}],
      )
    | None =>
      let rows = data.mergedFrom->Array.map(e => {
        id: e.id,
        title: e.title,
        startDate: e.startDate,
        endDate: e.endDate,
        to: "/events/" ++ e.id ++ "?stay=1",
      })
      let count = rows->Array.length->Int.toString
      (rows->Array.length == 1 ? ts`Combined with another event` : ts`Combined with ${count} other events`, rows)
    }
  switch linked {
  | [] => React.null
  | rows =>
    <div className="mt-3 border-t border-gray-100 pt-2 dark:border-[#2a2b30]">
      <button
        type_="button"
        onClick={_ => setExpanded(current => !current)}
        ariaExpanded=expanded
        className="flex w-full items-center gap-2 py-1 text-left text-gray-500 transition-colors hover:text-gray-900 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:text-gray-400 dark:hover:text-gray-100">
        <Lucide.Layers size=13 \"aria-hidden"="true" />
        <span className="min-w-0 flex-1 text-xs font-medium"> {label->React.string} </span>
        <Lucide.ChevronRight
          size=13
          className={"flex-shrink-0 text-gray-400 transition-transform duration-200" ++ (
            expanded ? " rotate-90" : ""
          )}
          \"aria-hidden"="true"
        />
      </button>
      {expanded
        ? <div className="ml-5 mt-2 space-y-1.5">
            {rows
            ->Array.map(e =>
              <div
                key=e.id
                className="flex items-center gap-2.5 rounded-lg bg-gray-50 px-3 py-2.5 dark:bg-[#242529]">
                <div className="min-w-0 flex-1">
                  <p className="truncate text-xs font-semibold text-gray-800 dark:text-gray-100">
                    {e.title->Option.getOr("")->React.string}
                  </p>
                  <p className="mt-0.5 font-mono text-[10px] text-gray-400 dark:text-gray-500">
                    {when_(e)->React.string}
                  </p>
                </div>
                <LangProvider.Router.Link
                  to=e.to
                  className="inline-flex flex-shrink-0 items-center gap-1 rounded-md px-2 py-1 text-xs font-semibold text-[#5b8218] transition-colors hover:bg-[#bdf25d]/20 hover:text-[#3f5d0f] focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:text-[#bdf25d]">
                  {ts`View event`->React.string}
                  <Lucide.ChevronRight size=12 \"aria-hidden"="true" />
                </LangProvider.Router.Link>
              </div>
            )
            ->React.array}
          </div>
        : React.null}
    </div>
  }
}
