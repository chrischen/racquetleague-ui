%%raw("import { t } from '@lingui/macro'")

/* What a merge (the club events page's Merge, or court bookings grouped from
   emails) left on an event, as a quiet disclosure under the event's tags —
   collapsed by default, since it is background information. Opened, it
   lists the events:
   - on the merged event, each event it was made from, with a link to that
     event's own page (`?stay`, since it normally redirects here), where its
     chat history is; and, for those who manage it, Undo merge, which brings
     them back (EventUnmerge) and opens the first;
   - on an event merged into another, the merged event.
   An event merged in place, before merges made new events, lists what was
   merged into it and can't be undone. The disclosure closes again when the
   page moves to another event. */

module Fragment = %relay(`
  fragment EventMergeNotes_event on Event {
    id
    timezone
    viewerIsAdmin
    mergedAt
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
  let navigate = LangProvider.Router.useNavigate()
  let (undo, undoing) = EventUnmerge.use()
  let (expanded, setExpanded) = React.useState(() => false)
  let (undoError, setUndoError) = React.useState(() => None)
  React.useEffect1(() => {
    setExpanded(_ => false)
    setUndoError(_ => None)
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
      let label = switch (data.mergedAt, rows->Array.length) {
      // Made by a merge: its parts are all of them.
      | (Some(_), _) => ts`Merged from ${count} events`
      // Merged in place: what was merged into it.
      | (None, 1) => ts`Combined with another event`
      | (None, _) => ts`Combined with ${count} other events`
      }
      (label, rows)
    }
  let canUndo = data.mergedAt->Option.isSome && data.viewerIsAdmin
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
            {canUndo
              ? <div className="flex flex-wrap items-center gap-2 pt-1">
                  <button
                    type_="button"
                    disabled=undoing
                    onClick={_ => {
                      setUndoError(_ => None)
                      undo(
                        ~eventId=data.id,
                        ~onDone=ids =>
                          ids[0]->Option.forEach(first =>
                            navigate("/events/" ++ first, Some({replace: true}))
                          ),
                        ~onFailed=message => setUndoError(_ => Some(message)),
                      )
                    }}
                    className="inline-flex items-center gap-1 rounded-md border border-gray-200 px-2 py-1 text-xs font-semibold text-gray-700 transition-colors hover:bg-gray-50 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] disabled:opacity-50 dark:border-[#3a3b40] dark:text-gray-200 dark:hover:bg-[#2a2b30]">
                    <Lucide.RotateCcw size=12 \"aria-hidden"="true" />
                    {ts`Undo merge`->React.string}
                  </button>
                  {undoError
                  ->Option.map(message =>
                    <p className="w-full text-xs text-red-600 dark:text-red-400">
                      {message->React.string}
                    </p>
                  )
                  ->Option.getOr(React.null)}
                </div>
              : React.null}
          </div>
        : React.null}
    </div>
  }
}
