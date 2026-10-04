%%raw("import { t } from '@lingui/macro'")

/* The club events page's Merge, for the club's owner and full members. In
   select mode (ClubEventsList) they tick events; this bar shows how many,
   and Merge opens a dialog to choose which event's title, settings and host
   to keep. The merged event covers all their times, and its capacity is the
   most in use at once (events at the same time add up; back-to-back ones
   don't). Everyone moves onto it, details are combined, and the others'
   pages lead to it; their chat stays with them.

   The rules the API applies (src/rl/event/Merge.re) are checked here first,
   so Merge is greyed out with the reason: one venue, one sport, and times
   that overlap or meet with no gap. The kept event places whoever moves
   onto it as a new RSVP (its level, Smart RSVP, its price), so those it
   wouldn't admit go on its pending list; the dialog says so. */

module Mutation = %relay(`
  mutation ClubEventsMergeMutation($input: MergeEventsInput!) {
    mergeEvents(input: $input) {
      event {
        id
        title
        startDate
        endDate
        maxRsvps
        details
      }
      errors {
        message
      }
    }
  }
`)

type candidate = {
  id: string,
  title: string,
  startDate: Js.Date.t,
  endDate: Js.Date.t,
  timezone: option<string>,
  maxRsvps: option<int>,
  locationId: option<string>,
  activityId: option<string>,
}

type problem =
  | TooFew
  | DifferentVenue
  | DifferentSport
  | Gap

let ms = Js.Date.getTime

let byStart = (a: candidate, b: candidate) => ms(a.startDate) -. ms(b.startDate)

/* Sorted by start, each begins no later than the latest end so far. */
let contiguous = (events: array<candidate>) => {
  let sorted = events->Array.toSorted(byStart)
  let (ok, _) = sorted->Array.reduce((true, None), ((ok, latestEnd), e) =>
    switch latestEnd {
    | None => (ok, Some(ms(e.endDate)))
    | Some(end_) => (ok && ms(e.startDate) <= end_, Some(Math.max(end_, ms(e.endDate))))
    }
  )
  ok
}

let problemOf = (events: array<candidate>): option<problem> => {
  let same = key =>
    switch events[0] {
    | None => true
    | Some(first) => events->Array.every(e => key(e) == key(first))
    }
  if events->Array.length < 2 {
    Some(TooFew)
  } else if !same(e => e.locationId) {
    Some(DifferentVenue)
  } else if !same(e => e.activityId) {
    Some(DifferentSport)
  } else if !contiguous(events) {
    Some(Gap)
  } else {
    None
  }
}

/* The largest total capacity in use at any one moment; None, no limit, if
   any event has none. */
let peakCapacity = (events: array<candidate>): option<int> =>
  if events->Array.some(e => e.maxRsvps->Option.isNone) {
    None
  } else {
    let points =
      events->Array.flatMap(e => {
        let c = e.maxRsvps->Option.getOr(0)
        [(ms(e.startDate), c), (ms(e.endDate), -c)]
      })
    // At the same moment, ends before starts: back-to-back events don't add.
    let sorted = points->Array.toSorted(((t1, d1), (t2, d2)) =>
      t1 == t2 ? Int.toFloat(d1 - d2) : t1 -. t2
    )
    let (_, peak) = sorted->Array.reduce((0, 0), ((running, peak), (_, d)) => {
      let running = running + d
      (running, Math.Int.max(peak, running))
    })
    Some(peak)
  }

@react.component
let make = (
  ~selected: array<candidate>,
  ~onCancel: unit => unit,
  ~onMerged: unit => unit,
) => {
  open Lingui.Util
  let ts = Lingui.UtilString.t
  let intl = ReactIntl.useIntl()
  let (commit, merging) = Mutation.use()
  let (dialogOpen, setDialogOpen) = React.useState(() => false)
  let (keepId, setKeepId) = React.useState(() => None)
  let (error, setError) = React.useState(() => None)

  let ordered = selected->Array.toSorted(byStart)
  let problem = problemOf(selected)
  // The earliest event: its start doesn't move, so it can't come to
  // duplicate another of its host's.
  let defaultKeep = ordered[0]->Option.map(e => e.id)

  let openDialog = () => {
    setError(_ => None)
    setKeepId(_ => None)
    setDialogOpen(_ => true)
  }
  let keep = keepId->Option.orElse(defaultKeep)

  let timeZone = ordered[0]->Option.flatMap(e => e.timezone)
  let dayTime = (d: Js.Date.t) =>
    intl->ReactIntl.Intl.formatDateWithOptions(
      d,
      ReactIntl.dateTimeFormatOptions(
        ~month=#short,
        ~day=#numeric,
        ~hour=#"2-digit",
        ~minute=#"2-digit",
        ~timeZone?,
        (),
      ),
    )
  let time = (d: Js.Date.t) =>
    intl->ReactIntl.Intl.formatTimeWithOptions(
      d,
      ReactIntl.dateTimeFormatOptions(~hour=#"2-digit", ~minute=#"2-digit", ~timeZone?, ()),
    )

  let problemCopy = problem =>
    switch problem {
    | TooFew => ts`Select at least two events to merge.`
    | DifferentVenue => ts`These events are at different venues.`
    | DifferentSport => ts`These events are for different sports.`
    | Gap => ts`There's a gap between these events. Only events that overlap or follow on directly can be merged.`
    }

  let errorCopy = (code: string) =>
    switch code {
    | "NOT_ALLOWED" => ts`Only the club's owner and full members can merge its events.`
    | "TOO_FEW" => ts`Select at least two events to merge.`
    | "DIFFERENT_CLUB" => ts`These events don't all belong to this club.`
    | "DIFFERENT_VENUE" => ts`These events are at different venues.`
    | "DIFFERENT_SPORT" => ts`These events are for different sports.`
    | "NOT_CONTIGUOUS" =>
      ts`There's a gap between these events. Only events that overlap or follow on directly can be merged.`
    | "UNAVAILABLE" => ts`One of these events was cancelled or already merged. Refresh and try again.`
    | "PAYMENT_CONFLICT" =>
      ts`Someone has paid for more than one of these events, so they can't be merged.`
    | "OWNER_CONFLICT" =>
      ts`The host of the event you're keeping has another just like it in this selection. Keep the earlier one instead.`
    | _ => ts`Something went wrong. Please try again.`
    }

  let merge = () =>
    switch keep {
    | None => ()
    | Some(keepEventId) =>
      setError(_ => None)
      commit(
        ~variables={input: {eventIds: selected->Array.map(e => e.id), keepEventId}},
        ~onCompleted=(res, _) =>
          switch res.mergeEvents.errors->Option.flatMap(errs => errs[0]) {
          | Some(e) => setError(_ => Some(errorCopy(e.message)))
          | None =>
            setDialogOpen(_ => false)
            setKeepId(_ => None)
            onMerged()
          },
        ~onError=_ => setError(_ => Some(errorCopy(""))),
      )->RescriptRelay.Disposable.ignore
    }

  // `ordered` is by start, so the first starts earliest.
  let span =
    ordered[0]->Option.map(first => (
      first.startDate,
      ordered->Array.reduce(first.endDate, (latest, e) =>
        ms(e.endDate) > ms(latest) ? e.endDate : latest
      ),
    ))

  <>
    // Sticky at the foot of the page's scrolling area, so it sits above the
    // phone's tab bar; hidden while the dialog is open.
    <div
      hidden=dialogOpen
      className="sticky bottom-0 z-40 border-t border-gray-200 bg-white/95 px-4 py-3 backdrop-blur dark:border-[#2a2b30] dark:bg-[#1e1f23]/95">
      <div className="mx-auto flex max-w-3xl flex-wrap items-center justify-between gap-2">
        <div className="min-w-0 text-sm text-gray-700 dark:text-gray-300">
          <span className="font-semibold">
            {ts`Selected: ${selected->Array.length->Int.toString}`->React.string}
          </span>
          {problem
          ->Option.filter(p => p != TooFew)
          ->Option.map(p =>
            <span className="block text-xs text-amber-700 dark:text-amber-300">
              {problemCopy(p)->React.string}
            </span>
          )
          ->Option.getOr(React.null)}
        </div>
        <div className="flex items-center gap-2">
          <button
            type_="button"
            onClick={_ => onCancel()}
            className="rounded-lg border border-gray-300 px-3 py-2 text-sm font-semibold text-gray-800 hover:bg-gray-50 dark:border-gray-700 dark:text-gray-200 dark:hover:bg-[#2a2b30]">
            {t`Cancel`}
          </button>
          <button
            type_="button"
            disabled={problem->Option.isSome}
            onClick={_ => openDialog()}
            className="rounded-lg bg-[#a3e635] px-3 py-2 text-sm font-bold text-gray-900 hover:bg-[#84cc16] disabled:opacity-50">
            {t`Merge`}
          </button>
        </div>
      </div>
    </div>
    <Dialog.Dialog
      open_=dialogOpen onClose={_ => setDialogOpen(_ => false)} size=#lg>
      <Dialog.DialogTitle> {t`Merge these events?`} </Dialog.DialogTitle>
      <Dialog.DialogDescription>
        {t`Everyone moves to the merged event, and their details are combined. The other events' pages will lead to it; their chat stays on them.`}
        {" "->React.string}
        {t`Players the event you're keeping wouldn't admit as new RSVPs (its level, Smart RSVP, its price) go on its pending list.`}
      </Dialog.DialogDescription>
      <Dialog.DialogBody>
        <fieldset className="space-y-2">
          <legend className="mb-1 text-sm font-semibold text-gray-900 dark:text-gray-100">
            {t`Keep the title and settings from`}
          </legend>
          {ordered
          ->Array.map(e =>
            <label
              key=e.id
              className="flex cursor-pointer items-start gap-2 rounded-lg border border-gray-200 px-3 py-2 text-sm dark:border-[#2a2b30]">
              <input
                type_="radio"
                name="keepEvent"
                className="mt-1"
                checked={keep == Some(e.id)}
                onChange={_ => setKeepId(_ => Some(e.id))}
              />
              <span className="min-w-0">
                <span className="block font-medium text-gray-900 dark:text-gray-100">
                  {e.title->React.string}
                </span>
                <span className="block font-mono text-xs text-gray-500 dark:text-gray-400">
                  {(dayTime(e.startDate) ++ "–" ++ time(e.endDate))->React.string}
                </span>
              </span>
            </label>
          )
          ->React.array}
        </fieldset>
        {span
        ->Option.map(((start, end_)) =>
          <dl
            className="mt-4 grid grid-cols-[auto_1fr] gap-x-4 gap-y-1 rounded-lg bg-gray-50 px-3 py-2 text-sm dark:bg-[#2a2b30]">
            <dt className="text-gray-500 dark:text-gray-400"> {t`Time`} </dt>
            <dd className="font-mono text-gray-900 dark:text-gray-100">
              {(dayTime(start) ++ "–" ++ time(end_))->React.string}
            </dd>
            <dt className="text-gray-500 dark:text-gray-400"> {t`Capacity`} </dt>
            <dd className="font-mono text-gray-900 dark:text-gray-100">
              {switch peakCapacity(selected) {
              | Some(n) => n->Int.toString->React.string
              | None => t`No limit`
              }}
            </dd>
          </dl>
        )
        ->Option.getOr(React.null)}
        {error
        ->Option.map(message =>
          <p className="mt-3 text-sm text-red-600 dark:text-red-400"> {message->React.string} </p>
        )
        ->Option.getOr(React.null)}
      </Dialog.DialogBody>
      <Dialog.DialogActions>
        <button
          type_="button"
          onClick={_ => setDialogOpen(_ => false)}
          className="rounded-lg border border-gray-300 px-3 py-2 text-sm font-semibold text-gray-800 hover:bg-gray-50 dark:border-gray-700 dark:text-gray-200 dark:hover:bg-[#2a2b30]">
          {t`Cancel`}
        </button>
        <button
          type_="button"
          disabled={merging || keep->Option.isNone}
          onClick={_ => merge()}
          className="rounded-lg bg-[#a3e635] px-3 py-2 text-sm font-bold text-gray-900 hover:bg-[#84cc16] disabled:opacity-50">
          {t`Merge`}
        </button>
      </Dialog.DialogActions>
    </Dialog.Dialog>
  </>
}
