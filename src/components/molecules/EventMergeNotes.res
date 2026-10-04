%%raw("import { t } from '@lingui/macro'")

/* What a merge (the club events page's Merge, or court bookings grouped from
   emails) left on an event, as "Combined with" rows under the event's tags:
   - on the merged event, one row per event merged into it, opening that
     event's own page (`?stay`, since it normally redirects here), where its
     chat history is;
   - on an event merged into another, a row opening the merged event. */

module Fragment = %relay(`
  fragment EventMergeNotes_event on Event {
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
  let linked =
    switch data.mergedInto {
    | Some(into) => [{id: into.id, title: into.title, startDate: into.startDate, endDate: into.endDate, to: "/events/" ++ into.id}]
    | None =>
      data.mergedFrom->Array.map(e => {
        id: e.id,
        title: e.title,
        startDate: e.startDate,
        endDate: e.endDate,
        to: "/events/" ++ e.id ++ "?stay=1",
      })
    }
  switch linked {
  | [] => React.null
  | rows =>
    <div className="mt-3 border-t border-gray-100 pt-3 dark:border-[#2a2b30]">
      {rows
      ->Array.map(e =>
        <LangProvider.Router.Link
          key=e.id
          to=e.to
          className="flex w-full items-center gap-2.5 py-1 text-left transition-colors hover:text-[#5b8218] focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:hover:text-[#bdf25d]">
          <span
            className="flex h-8 w-8 flex-shrink-0 items-center justify-center rounded-md bg-gray-100 text-gray-500 dark:bg-[#2a2b30] dark:text-gray-400">
            <Lucide.Layers size=15 \"aria-hidden"="true" />
          </span>
          <span className="min-w-0 flex-1">
            <span
              className="block font-mono text-[9px] uppercase tracking-wider text-gray-400 dark:text-gray-500">
              {ts`Combined with`->React.string}
            </span>
            <span className="block truncate text-xs font-semibold text-gray-700 dark:text-gray-200">
              {e.title->Option.getOr("")->React.string}
            </span>
            <span className="block font-mono text-[10px] text-gray-400 dark:text-gray-500">
              {when_(e)->React.string}
            </span>
          </span>
          <Lucide.ChevronRight size=14 className="flex-shrink-0 text-gray-400" \"aria-hidden"="true" />
        </LangProvider.Router.Link>
      )
      ->React.array}
    </div>
  }
}
