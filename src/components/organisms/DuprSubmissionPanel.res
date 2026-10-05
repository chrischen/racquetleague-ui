%%raw("import { t } from '@lingui/macro'")

/* The round-robin tool's view of a DUPR event's results: which matches DUPR
   has, which were held back and why, and a way to resend or withdraw.

   Sending is idempotent on the server — only new, edited or deleted matches
   are acted on — so the tool sends after every successful score sync
   (`sendRequest` ticks) and the button can be pressed again at any time.
   Only the event's owner or its club's owner gets data here, and only they
   may send: a club's full members sync results to pkuru, but DUPR results
   are the owners'. Anyone else gets a note instead, and sends nothing: they
   sync, then export the history for an owner, who imports it and sends. An
   owner's send covers every synced match, whoever synced it. */

module Fragment = %relay(`
  fragment DuprSubmissionPanel_event on Event {
    id
    duprSubmissions {
      identifier
      status
      error
      winners
      losers
      score
    }
  }
`)

module SubmitMutation = %relay(`
  mutation DuprSubmissionPanelSubmitMutation($eventId: ID!) {
    submitEventMatchesToDupr(eventId: $eventId) {
      summary {
        created
        updated
        withdrawn
        blocked
        failed
        unchanged
      }
      submissions {
        identifier
        status
        error
        winners
        losers
        score
      }
      errors {
        message
      }
    }
  }
`)

module WithdrawMutation = %relay(`
  mutation DuprSubmissionPanelWithdrawMutation($eventId: ID!, $identifier: String!) {
    withdrawDuprMatch(eventId: $eventId, identifier: $identifier) {
      submissions {
        identifier
        status
        error
        winners
        losers
        score
      }
      errors {
        message
      }
    }
  }
`)

type status = Submitted | Failed | Blocked | Withdrawn

/* The three queries return the same fields under three generated types, so
   they meet in one local shape. */
type row = {
  identifier: string,
  status: status,
  error: option<string>,
  winners: array<string>,
  losers: array<string>,
  score: option<array<float>>,
}

let statusOf = (s: RelaySchemaAssets_graphql.enum_DuprSubmissionStatus) =>
  switch s {
  | Submitted => Submitted
  | Failed => Failed
  | Withdrawn => Withdrawn
  | Blocked | FutureAddedValue(_) => Blocked
  }

type phase = Idle | Sending | Sent(string) | Refused(string)

@react.component
let make = (
  ~event,
  ~sendRequest: int=0,
  // The tool's history export, offered to those who can't send themselves.
  ~onExport: option<unit => unit>=?,
  ~canExport: bool=true,
  // The tool's history import, offered to those who can send.
  ~onImport: option<unit => unit>=?,
) => {
  open Lingui.Util
  let ts = Lingui.UtilString.t
  let data = Fragment.use(event)
  let (commitSubmit, _) = SubmitMutation.use()
  let (commitWithdraw, withdrawing) = WithdrawMutation.use()
  let (phase, setPhase) = React.useState(() => Idle)
  /* The latest answer from a mutation; the fragment is not refetched, since
     the mutation already returns every row. */
  let (latest, setLatest) = React.useState(() => None)
  /* The dialog drives its own open flag (it may be handed a plain boolean
     by the underlying Alert), so the row it is about is kept alongside. */
  let (confirmOpen, setConfirmOpen) = React.useState(() => false)
  let (confirming, setConfirming) = React.useState((): option<row> => None)

  let fromFragment =
    data.duprSubmissions->Option.map(rows =>
      rows->Array.map(r => {
        identifier: r.identifier,
        status: statusOf(r.status),
        error: r.error,
        winners: r.winners,
        losers: r.losers,
        score: r.score,
      })
    )
  let rows = switch latest {
  | Some(rows) => Some(rows)
  | None => fromFragment
  }

  let codeCopy = (code: string) =>
    switch code {
    | "DUPR_NOT_CONFIGURED" => ts`Sending results to DUPR isn't set up yet.`
    | "NOT_EVENT_OWNER" => ts`Only the event's owner or its club's owner can send its results to DUPR.`
    | "EVENT_NOT_DUPR" => ts`This event isn't marked as a DUPR event.`
    | "EVENT_NOT_FOUND" | "SUBMISSION_NOT_FOUND" => ts`Something changed. Reload and try again.`
    | other => other
    }

  let send = () => {
    setPhase(_ => Sending)
    commitSubmit(
      ~variables={eventId: data.id},
      ~onCompleted=(response, _) => {
        let r = response.submitEventMatchesToDupr
        r.submissions->Option.forEach(subs =>
          setLatest(_ => Some(
            subs->Array.map(s => {
              identifier: s.identifier,
              status: statusOf(s.status),
              error: s.error,
              winners: s.winners,
              losers: s.losers,
              score: s.score,
            }),
          ))
        )
        switch (r.errors->Option.flatMap(e => e->Array.get(0)), r.summary) {
        | (Some(e), _) => setPhase(_ => Refused(codeCopy(e.message)))
        | (None, Some(s)) =>
          let parts =
            [
              s.created > 0 ? Some(ts`sent ${s.created->Int.toString} new`) : None,
              s.updated > 0 ? Some(ts`updated ${s.updated->Int.toString}`) : None,
              s.withdrawn > 0 ? Some(ts`withdrew ${s.withdrawn->Int.toString}`) : None,
              s.blocked > 0 ? Some(ts`${s.blocked->Int.toString} not sent`) : None,
              s.failed > 0 ? Some(ts`${s.failed->Int.toString} refused by DUPR`) : None,
            ]->Array.filterMap(x => x)
          setPhase(_ => Sent(
            parts->Array.length == 0 ? ts`DUPR is up to date.` : parts->Array.join(", "),
          ))
        | (None, None) => setPhase(_ => Idle)
        }
      },
      ~onError=_ => setPhase(_ => Refused(ts`Couldn't reach the server. Try again.`)),
    )->RescriptRelay.Disposable.ignore
  }

  // The tool asks for a send after each successful score sync. Only the
  // panel of the event's owner or its club's owner has data, so only their
  // tool sends.
  let isOwner = data.duprSubmissions->Option.isSome
  React.useEffect1(() => {
    if sendRequest > 0 && isOwner {
      send()
    }
    None
  }, [sendRequest])

  let withdraw = (row: row) =>
    commitWithdraw(
      ~variables={eventId: data.id, identifier: row.identifier},
      ~onCompleted=(response, _) => {
        let r = response.withdrawDuprMatch
        r.submissions->Option.forEach(subs =>
          setLatest(_ => Some(
            subs->Array.map(s => {
              identifier: s.identifier,
              status: statusOf(s.status),
              error: s.error,
              winners: s.winners,
              losers: s.losers,
              score: s.score,
            }),
          ))
        )
        switch r.errors->Option.flatMap(e => e->Array.get(0)) {
        | Some(e) => setPhase(_ => Refused(codeCopy(e.message)))
        | None => setPhase(_ => Sent(ts`Withdrawn from DUPR.`))
        }
      },
    )->RescriptRelay.Disposable.ignore

  let describe = (row: row) => {
    let side = names => names->Array.length == 0 ? "?" : names->Array.join(" & ")
    let score = switch row.score {
    // A winner picked without a score is stored as 1 to -1: show no score.
    | Some([w, l]) if w >= 0. && l >= 0. => " · " ++ w->Float.toString ++ "–" ++ l->Float.toString
    | _ => ""
    }
    row.winners->Array.length == 0
      ? ts`A deleted match`
      : side(row.winners) ++ " vs " ++ side(row.losers) ++ score
  }

  let cardClass = "mt-6 w-full max-w-xl rounded-xl border border-slate-200 dark:border-[#2a2b30] bg-white dark:bg-[#1e1f23] p-4 text-left"

  switch rows {
  // Someone who can sync results here but can't send them: imported matches
  // count as already synced, so they sync before exporting.
  | None =>
    <WaitForMessages>
      {() =>
        <div className=cardClass>
          <h3 className="text-sm font-semibold text-slate-900 dark:text-gray-100">
            {t`DUPR`}
          </h3>
          <p className="mt-0.5 text-xs text-slate-500 dark:text-gray-400">
            {t`Only the event's owner or its club's owner can send results to DUPR. Sync your scores, then export the history and send it to one of them: they import it here and send it to DUPR.`}
          </p>
          {onExport->Option.mapOr(React.null, onExport =>
            <button
              type_="button"
              onClick={_ => onExport()}
              disabled={!canExport}
              className="mt-3 rounded-lg border border-slate-300 px-3 py-1.5 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-50 dark:border-[#3a3b40] dark:text-gray-200 dark:hover:bg-[#2a2b30]">
              {t`Export History`}
            </button>
          )}
        </div>}
    </WaitForMessages>
  | Some(rows) =>
    let count = s => rows->Array.filter(r => r.status == s)->Array.length
    let issues = rows->Array.filter(r => r.status == Blocked || r.status == Failed)
    let sent = rows->Array.filter(r => r.status == Submitted)
    let tally =
      [
        (count(Submitted), ts`sent`),
        (count(Blocked), ts`not sent`),
        (count(Failed), ts`refused`),
        (count(Withdrawn), ts`withdrawn`),
      ]
      ->Array.filter(((n, _)) => n > 0)
      ->Array.map(((n, label)) => n->Int.toString ++ " " ++ label)
      ->Array.join(" · ")
    <WaitForMessages>
      {() =>
        <div className=cardClass>
          <div className="flex items-start justify-between gap-3">
            <div>
              <h3 className="text-sm font-semibold text-slate-900 dark:text-gray-100">
                {t`DUPR`}
              </h3>
              <p className="mt-0.5 text-xs text-slate-500 dark:text-gray-400">
                {tally == ""
                  ? t`Synced scores from this event are sent to DUPR.`
                  : tally->React.string}
              </p>
            </div>
            <div className="flex shrink-0 flex-col items-end gap-1.5">
              <button
                type_="button"
                onClick={_ => send()}
                disabled={phase == Sending}
                className="rounded-lg bg-slate-900 px-3 py-1.5 text-sm font-medium text-white hover:bg-slate-800 disabled:opacity-60 dark:bg-gray-100 dark:text-gray-900">
                {phase == Sending ? t`Sending…` : t`Send to DUPR`}
              </button>
              // A full member's history, so their matches show here too.
              {onImport->Option.mapOr(React.null, onImport =>
                <button
                  type_="button"
                  onClick={_ => onImport()}
                  className="text-xs font-medium text-slate-500 hover:text-slate-700 dark:text-gray-400 dark:hover:text-gray-200">
                  {t`Import History`}
                </button>
              )}
            </div>
          </div>
          {switch phase {
          | Sent(message) =>
            <p className="mt-2 text-xs text-green-700 dark:text-green-400">
              {message->React.string}
            </p>
          | Refused(message) =>
            <p className="mt-2 text-xs text-red-600 dark:text-red-400" role="alert">
              {message->React.string}
            </p>
          | Idle | Sending => React.null
          }}
          {issues->Array.length > 0
            ? <ul className="mt-3 space-y-2">
                {issues
                ->Array.map(row =>
                  <li
                    key=row.identifier
                    className="rounded-lg bg-amber-50 px-3 py-2 text-xs dark:bg-amber-900/20">
                    <div className="font-medium text-slate-800 dark:text-gray-200">
                      {describe(row)->React.string}
                    </div>
                    <div className="text-amber-800 dark:text-amber-300">
                      {row.error->Option.getOr(ts`Not sent`)->React.string}
                    </div>
                  </li>
                )
                ->React.array}
              </ul>
            : React.null}
          {sent->Array.length > 0
            ? <details className="mt-3 text-xs">
                <summary className="cursor-pointer text-slate-500 dark:text-gray-400">
                  {t`Matches DUPR has`}
                </summary>
                <ul className="mt-2 divide-y divide-slate-100 dark:divide-[#2a2b30]">
                  {sent
                  ->Array.map(row =>
                    <li key=row.identifier className="flex items-center justify-between gap-3 py-1.5">
                      <span className="text-slate-700 dark:text-gray-300">
                        {describe(row)->React.string}
                      </span>
                      <button
                        type_="button"
                        disabled=withdrawing
                        onClick={_ => {
                          setConfirming(_ => Some(row))
                          setConfirmOpen(_ => true)
                        }}
                        className="shrink-0 text-red-600 hover:text-red-700 disabled:opacity-50 dark:text-red-400">
                        {t`Withdraw`}
                      </button>
                    </li>
                  )
                  ->React.array}
                </ul>
              </details>
            : React.null}
          <ConfirmDialog
            title={t`Withdraw this match from DUPR?`}
            description={t`It is deleted from DUPR and will not be sent again, even if you edit the score here. DUPR does not accept a withdrawn match back.`}
            isOpen=confirmOpen
            setIsOpen=setConfirmOpen
            onConfirmed={() => confirming->Option.forEach(withdraw)}
          />
        </div>}
    </WaitForMessages>
  }
}
