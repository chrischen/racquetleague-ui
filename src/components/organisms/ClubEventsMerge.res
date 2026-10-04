%%raw("import { t } from '@lingui/macro'")

/* The club events page's Merge, for the club's owner and full members. In
   select mode (ClubEventsList) they tick events; this bar shows how many,
   and Merge makes a new event from them at once - asking first only which
   one's title and settings it takes, when their titles differ. The merged
   event covers all their times, and its capacity is the most in use at once
   (events at the same time add up; back-to-back ones don't). Everyone moves
   onto it, details are combined, and the others' pages lead to it; their
   chat stays with them. A merge is easy to take back: the page then shows
   Undo (Undo below), as the merged event's page does (EventMergeNotes).

   The rules the API applies (src/rl/event/Merge.re) are checked here first,
   so Merge is greyed out with the reason: one venue, one sport, and times
   that overlap or meet with no gap. Everyone's place is copied onto the
   merged event (with a card they attached), the originals staying on the
   hidden events; a copy from an event other than the basis is placed as a
   new RSVP (its level, Smart RSVP, its price), so those it wouldn't admit
   go on its pending list. Events where the organizer has charged someone
   can't be merged until it's refunded (COLLECTED_PAYMENTS). */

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
  ~onMerged: (~eventId: string, ~count: int) => unit,
) => {
  open Lingui.Util
  let ts = Lingui.UtilString.t
  let intl = ReactIntl.useIntl()
  let (commit, merging) = Mutation.use()
  let (dialogOpen, setDialogOpen) = React.useState(() => false)
  let (basisId, setBasisId) = React.useState(() => None)
  let (error, setError) = React.useState(() => None)

  let ordered = selected->Array.toSorted(byStart)
  let problem = problemOf(selected)
  // The earliest event's, unless another is chosen.
  let defaultBasis = ordered[0]->Option.map(e => e.id)
  let basis = basisId->Option.orElse(defaultBasis)
  // Only a real choice is asked about: events titled alike merge at once.
  let titles = ordered->Array.reduce([], (acc, e) => acc->Array.includes(e.title) ? acc : acc->Array.concat([e.title]))
  let needsChoice = titles->Array.length > 1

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
    | "COLLECTED_PAYMENTS" =>
      ts`Someone has been charged for one of these events. Refund the charge first, then merge.`
    | "TWIN_EXISTS" =>
      ts`Its host already has an event just like the merged one would be. Take another event's title, or cancel that one first.`
    | _ => ts`Something went wrong. Please try again.`
    }

  let merge = (basisEventId: string) => {
    setError(_ => None)
    commit(
      ~variables={input: {eventIds: selected->Array.map(e => e.id), basisEventId}},
      ~onCompleted=(res, _) =>
        switch (res.mergeEvents.errors->Option.flatMap(errs => errs[0]), res.mergeEvents.event) {
        | (Some(e), _) => setError(_ => Some(errorCopy(e.message)))
        | (None, Some(event)) =>
          setDialogOpen(_ => false)
          setBasisId(_ => None)
          onMerged(~eventId=event.id, ~count=selected->Array.length)
        | (None, None) => setError(_ => Some(errorCopy("")))
        },
      ~onError=_ => setError(_ => Some(errorCopy(""))),
    )->RescriptRelay.Disposable.ignore
  }
  let onMerge = () =>
    switch (needsChoice, defaultBasis) {
    | (true, _) =>
      setError(_ => None)
      setBasisId(_ => None)
      setDialogOpen(_ => true)
    | (false, Some(id)) => merge(id)
    | (false, None) => ()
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
          {switch (dialogOpen, error) {
          | (false, Some(message)) =>
            <span className="block text-xs text-red-600 dark:text-red-400">
              {message->React.string}
            </span>
          | _ => React.null
          }}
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
            disabled={problem->Option.isSome || merging}
            onClick={_ => onMerge()}
            className="rounded-lg bg-[#a3e635] px-3 py-2 text-sm font-bold text-gray-900 hover:bg-[#84cc16] disabled:opacity-50">
            {t`Merge`}
          </button>
        </div>
      </div>
    </div>
    <Dialog.Dialog
      open_=dialogOpen onClose={_ => setDialogOpen(_ => false)} size=#lg>
      <Dialog.DialogTitle> {t`Which title and settings?`} </Dialog.DialogTitle>
      <Dialog.DialogDescription>
        {t`The merged event takes one event's title, host and settings; everyone moves onto it. You can undo it afterwards.`}
      </Dialog.DialogDescription>
      <Dialog.DialogBody>
        <fieldset className="space-y-2">
          <legend className="sr-only"> {t`Take the title and settings from`} </legend>
          {ordered
          ->Array.map(e =>
            <label
              key=e.id
              className="flex cursor-pointer items-start gap-2 rounded-lg border border-gray-200 px-3 py-2 text-sm dark:border-[#2a2b30]">
              <input
                type_="radio"
                name="basisEvent"
                className="mt-1"
                checked={basis == Some(e.id)}
                onChange={_ => setBasisId(_ => Some(e.id))}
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
          disabled={merging || basis->Option.isNone}
          onClick={_ => basis->Option.forEach(merge)}
          className="rounded-lg bg-[#a3e635] px-3 py-2 text-sm font-bold text-gray-900 hover:bg-[#84cc16] disabled:opacity-50">
          {t`Merge`}
        </button>
      </Dialog.DialogActions>
    </Dialog.Dialog>
  </>
}

/* After a merge: "Merged N events" with Undo, at the foot of the page, until
   it is dismissed or a while has passed. Undoing brings the events back;
   when the API refuses (the merged event was used meanwhile), says why. */
module Undo = {
  @react.component
  let make = (
    ~eventId: string,
    ~count: int,
    ~onClose: unit => unit,
    ~onUndone: unit => unit,
  ) => {
    open Lingui.Util
    let ts = Lingui.UtilString.t
    let (undo, undoing) = EventUnmerge.use()
    let (error, setError) = React.useState(() => None)
    // Goes by itself after a while, unless it has something to say.
    React.useEffect2(() =>
      switch error {
      | Some(_) => None
      | None =>
        let timer = setTimeout(() => onClose(), 12000)
        Some(() => clearTimeout(timer))
      }
    , (eventId, error))
    <div
      role="status"
      className="sticky bottom-0 z-40 border-t border-gray-200 bg-gray-900 px-4 py-3 text-white dark:border-[#2a2b30] dark:bg-[#2a2b30]">
      <div className="mx-auto flex max-w-3xl flex-wrap items-center justify-between gap-2">
        <div className="min-w-0 text-sm">
          <span className="font-semibold">
            {ts`Merged ${count->Int.toString} events`->React.string}
          </span>
          {error
          ->Option.map(message =>
            <span className="block text-xs text-red-300"> {message->React.string} </span>
          )
          ->Option.getOr(React.null)}
        </div>
        <div className="flex items-center gap-2">
          {error->Option.isNone
            ? <button
                type_="button"
                disabled=undoing
                onClick={_ =>
                  undo(
                    ~eventId,
                    ~onDone=_ => {
                      onUndone()
                      onClose()
                    },
                    ~onFailed=message => setError(_ => Some(message)),
                  )}
                className="rounded-lg bg-[#a3e635] px-3 py-1.5 text-sm font-bold text-gray-900 hover:bg-[#84cc16] disabled:opacity-50">
                {t`Undo`}
              </button>
            : React.null}
          <button
            type_="button"
            onClick={_ => onClose()}
            ariaLabel={ts`Dismiss`}
            className="rounded-lg p-1.5 text-gray-300 hover:bg-white/10 hover:text-white">
            <Lucide.X size=16 \"aria-hidden"="true" />
          </button>
        </div>
      </div>
    </div>
  }
}
