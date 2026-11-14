%%raw("import { t } from '@lingui/macro'")

/* Links the PlayByPoint account a player books Picklr Tokyo Toyosu with.
   They give its email and password; the server seals the password and a
   worker signs in with it to check it (Pending, then Active or
   NeedsReauth), keeps their Picklr schedule in their events, and accepts a
   place on the waitlisted sessions they turn auto-join on for (from each
   event's page), listed here. While the link is being checked the card
   asks again every few seconds. Each mutation returns the viewer, which Relay writes onto
   this User record.

   Hidden unless the PlayByPointLink feature is turned on for the viewer, or
   they already have a link (so they can always unlink it). */

module Fragment = %relay(`
  fragment PlayByPointConnectCard_user on User
  @refetchable(queryName: "PlayByPointConnectCardRefetchQuery") {
    id
    features
    playByPointLink {
      status
      email
      lastSyncedAt
      error
      autoJoinEvents {
        id
        title
        startDate
        timezone
      }
    }
  }
`)

module ConnectMutation = %relay(`
  mutation PlayByPointConnectCardConnectMutation($input: ConnectPlayByPointInput!) {
    connectPlayByPoint(input: $input) {
      viewer {
        ...PlayByPointConnectCard_user
      }
      errors {
        message
      }
    }
  }
`)

module DisconnectMutation = %relay(`
  mutation PlayByPointConnectCardDisconnectMutation {
    disconnectPlayByPoint {
      viewer {
        ...PlayByPointConnectCard_user
      }
      errors {
        message
      }
    }
  }
`)

module SyncMutation = %relay(`
  mutation PlayByPointConnectCardSyncMutation {
    syncPlayByPointNow {
      viewer {
        ...PlayByPointConnectCard_user
      }
      errors {
        message
      }
    }
  }
`)

let pillClass = "inline-flex items-center px-2 py-0.5 rounded-full text-xs font-medium shrink-0"
let inputClass = "block w-full px-4 py-2.5 border border-gray-300 dark:border-gray-700 rounded-lg focus:outline-none focus:ring-2 focus:ring-[#a3e635] focus:border-[#a3e635] transition-colors bg-white dark:bg-[#222222] text-gray-900 dark:text-gray-100"
let primaryButton = "inline-flex justify-center items-center px-4 py-2.5 rounded-lg text-sm font-bold bg-[#a3e635] text-gray-900 hover:bg-[#84cc16] focus:outline-none focus:ring-2 focus:ring-[#a3e635] transition-colors disabled:opacity-50 shrink-0"
let textButton = "text-sm font-medium text-gray-700 hover:text-gray-900 dark:text-gray-300 dark:hover:text-gray-100 disabled:opacity-50"

let pollMs = 4000

let firstError = (errors: option<array<'e>>, message: 'e => string) =>
  errors->Option.flatMap(errs => errs->Array.get(0))->Option.map(message)

@react.component
let make = (~user) => {
  open Lingui.Util
  let ts = Lingui.UtilString.t
  let (data, refetch) = Fragment.useRefetchable(user)
  let (commitConnect, connecting) = ConnectMutation.use()
  let (commitDisconnect, disconnecting) = DisconnectMutation.use()
  let (commitSync, syncing) = SyncMutation.use()
  let (email, setEmail) = React.useState(() => "")
  let (password, setPassword) = React.useState(() => "")
  let (failure, setFailure) = React.useState(() => None)
  let (confirmingUnlink, setConfirmingUnlink) = React.useState(() => false)
  // Typing a new password for a link that already exists.
  let (replacing, setReplacing) = React.useState(() => false)

  let link = data.playByPointLink
  let shown = data.features->Array.includes(PlayByPointLink) || link->Option.isSome
  let pending = link->Option.map(l => l.status == Pending)->Option.getOr(false)

  /* The worker signs in within seconds of a connect; ask until it has. */
  React.useEffect1(() =>
    if pending {
      let intervalId = setInterval(() =>
        refetch(
          ~variables=Fragment.makeRefetchVariables(),
          ~fetchPolicy=RescriptRelay.NetworkOnly,
        )->RescriptRelay.Disposable.ignore
      , pollMs)
      Some(() => clearInterval(intervalId))
    } else {
      None
    }
  , [pending])

  /* The server answers with a stable code; the wording lives here, in the
     reader's language. */
  let errorCopy = (code: string) =>
    switch code {
    | "INVALID_EMAIL" => ts`That doesn't look like an email address.`
    | "INVALID_PASSWORD" => ts`Enter your PlayByPoint password.`
    | "RATE_LIMITED" => ts`Too many attempts. Please wait an hour and try again.`
    | "LINK_DISABLED" => ts`Linking is turned off for this account. Contact us if you think this is a mistake.`
    | "NOT_CONFIGURED" | "NOT_AVAILABLE" => ts`Linking PlayByPoint isn't available right now.`
    | "LINK_NOT_ACTIVE" => ts`Your PlayByPoint account needs to be linked again first.`
    | _ => ts`Something went wrong. Please try again.`
    }
  let failed = _ => setFailure(_ => Some(ts`Something went wrong. Please try again.`))

  let connect = () => {
    let address = email->String.trim
    if address != "" && password != "" {
      setFailure(_ => None)
      commitConnect(
        ~variables={input: {email: address, password}},
        ~onCompleted=(res, _) =>
          switch res.connectPlayByPoint.errors->firstError(e => e.message) {
          | Some(code) => setFailure(_ => Some(errorCopy(code)))
          | None =>
            setPassword(_ => "")
            setReplacing(_ => false)
          },
        ~onError=failed,
      )->RescriptRelay.Disposable.ignore
    }
  }

  let disconnect = () => {
    setFailure(_ => None)
    commitDisconnect(
      ~variables=(),
      ~onCompleted=(res, _) =>
        switch res.disconnectPlayByPoint.errors->firstError(e => e.message) {
        | Some(code) => setFailure(_ => Some(errorCopy(code)))
        | None => ()
        },
      ~onError=failed,
    )->RescriptRelay.Disposable.ignore
  }

  let syncNow = () => {
    setFailure(_ => None)
    commitSync(
      ~variables=(),
      ~onCompleted=(res, _) =>
        switch res.syncPlayByPointNow.errors->firstError(e => e.message) {
        | Some(code) => setFailure(_ => Some(errorCopy(code)))
        | None => ()
        },
      ~onError=failed,
    )->RescriptRelay.Disposable.ignore
  }

  let form = (~prefill: option<string>, ~submitLabel: React.element) =>
    <form
      className="space-y-2"
      onSubmit={e => {
        ReactEvent.Form.preventDefault(e)
        connect()
      }}>
      <div className="flex flex-col sm:flex-row gap-2">
        <label htmlFor="pbpEmail" className="sr-only"> {t`PlayByPoint email`} </label>
        <input
          id="pbpEmail"
          type_="email"
          autoComplete="username"
          value={email == "" ? prefill->Option.getOr("") : email}
          onChange={e => {
            let v = ReactEvent.Form.target(e)["value"]
            setEmail(_ => v)
          }}
          placeholder={ts`PlayByPoint email`}
          className=inputClass
        />
        <label htmlFor="pbpPassword" className="sr-only"> {t`PlayByPoint password`} </label>
        <input
          id="pbpPassword"
          type_="password"
          autoComplete="current-password"
          value=password
          onChange={e => {
            let v = ReactEvent.Form.target(e)["value"]
            setPassword(_ => v)
          }}
          placeholder={ts`Password`}
          className=inputClass
        />
        <button
          type_="submit"
          disabled={connecting ||
          password == "" ||
          (email == "" ? prefill->Option.getOr("") : email)->String.trim == ""}
          className=primaryButton>
          submitLabel
        </button>
      </div>
      <p className="text-xs text-gray-500 dark:text-gray-400">
        {t`Your password is encrypted before it's stored, and only pkuru's sync service can read it. PlayByPoint doesn't offer this officially, so Picklr could block it. You can unlink at any time.`}
      </p>
    </form>

  !shown
    ? React.null
    : <WaitForMessages>
    {() =>
      <div
        className="mt-8 border border-gray-200 dark:border-gray-800 rounded-lg overflow-hidden bg-white dark:bg-[#1a1a1a] transition-colors">
        <div className="px-4 py-5 sm:px-6">
          <h3
            className="text-sm font-semibold uppercase tracking-wider text-gray-500 dark:text-gray-400">
            {t`Picklr (PlayByPoint)`}
          </h3>
        </div>
        <div className="px-4 pb-6 space-y-4">
          {switch link {
          | None =>
            <>
              <p className="text-sm text-gray-600 dark:text-gray-400">
                {t`Link the PlayByPoint account you book Picklr Tokyo Toyosu with. pkuru signs in as you to keep your Picklr bookings, programs and waitlists in your events, and can accept a spot for you on the waitlists you choose when Picklr emails that one opened, if the session is free with your membership.`}
              </p>
              {form(~prefill=None, ~submitLabel=t`Link`)}
            </>
          | Some(l) =>
            <>
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="flex items-center gap-2 min-w-0">
                  <span className="truncate text-sm text-gray-900 dark:text-gray-100">
                    {l.email->React.string}
                  </span>
                  {switch l.status {
                  | Active =>
                    <span
                      className={pillClass ++ " bg-green-100 text-green-800 dark:bg-green-900/30 dark:text-green-400"}>
                      {t`Linked`}
                    </span>
                  | Pending =>
                    <span
                      className={pillClass ++ " bg-yellow-100 text-yellow-800 dark:bg-yellow-900/30 dark:text-yellow-400"}>
                      {t`Checking…`}
                    </span>
                  | NeedsReauth =>
                    <span
                      className={pillClass ++ " bg-red-100 text-red-800 dark:bg-red-900/30 dark:text-red-400"}>
                      {t`Password needed`}
                    </span>
                  | Disabled | FutureAddedValue(_) =>
                    <span
                      className={pillClass ++ " bg-gray-100 text-gray-600 dark:bg-gray-800 dark:text-gray-400"}>
                      {t`Turned off`}
                    </span>
                  }}
                </div>
                <div className="flex items-center gap-3">
                  {l.status == Active
                    ? <>
                        <button
                          type_="button"
                          disabled={syncing}
                          onClick={_ => syncNow()}
                          className=textButton>
                          {t`Sync now`}
                        </button>
                        <button
                          type_="button"
                          onClick={_ => setReplacing(v => !v)}
                          className=textButton>
                          {t`Change password`}
                        </button>
                      </>
                    : React.null}
                  <button
                    type_="button"
                    disabled={disconnecting}
                    onClick={_ => setConfirmingUnlink(_ => true)}
                    className="text-sm font-medium text-red-600 hover:text-red-700 dark:text-red-400 disabled:opacity-50">
                    {t`Unlink`}
                  </button>
                </div>
              </div>
              {switch (l.status, l.lastSyncedAt) {
              | (Active, Some(syncedAt)) =>
                let (value, unit) = DuprConnectCard.relativeSince(syncedAt)
                <p className="text-xs text-gray-500 dark:text-gray-400">
                  {(ts`Last synced` ++ " ")->React.string}
                  <ReactIntl.FormattedRelativeTime value unit />
                </p>
              | (Active, None) =>
                <p className="text-xs text-gray-500 dark:text-gray-400">
                  {t`Your Picklr schedule will appear in your events shortly.`}
                </p>
              | (Pending, _) =>
                <p className="text-sm text-gray-600 dark:text-gray-400">
                  {t`Signing in to PlayByPoint to check your details…`}
                </p>
              | _ => React.null
              }}
              {switch (l.status, l.autoJoinEvents) {
              | (Active, events) if events->Array.length > 0 =>
                <div className="space-y-1">
                  <p className="text-sm text-gray-700 dark:text-gray-300">
                    {t`Auto-join is on for these sessions:`}
                  </p>
                  <ul className="space-y-1">
                    {events
                    ->Array.map(event =>
                      <li key=event.id className="text-sm text-gray-700 dark:text-gray-300">
                        <LangProvider.Router.Link
                          to={"/events/" ++ event.id}
                          className="font-medium text-indigo-600 hover:text-indigo-500 dark:text-indigo-400">
                          {event.title->Option.getOr(ts`an event`)->React.string}
                        </LangProvider.Router.Link>
                        {event.startDate
                        ->Option.map(startDate =>
                          <>
                            {" · "->React.string}
                            <ReactIntl.FormattedDate
                              value={startDate->Util.Datetime.toDate}
                              weekday=#short
                              month=#short
                              day=#numeric
                              hour=#numeric
                              minute=#"2-digit"
                              timeZone=?event.timezone
                            />
                          </>
                        )
                        ->Option.getOr(React.null)}
                      </li>
                    )
                    ->React.array}
                  </ul>
                </div>
              | _ => React.null
              }}
              {switch l.status {
              | NeedsReauth =>
                <>
                  <p className="text-sm text-red-600 dark:text-red-400">
                    {t`PlayByPoint didn't accept your password, so syncing and auto-join have stopped. Enter your current password to link again.`}
                  </p>
                  {form(~prefill=Some(l.email), ~submitLabel=t`Link again`)}
                </>
              | Active if replacing => form(~prefill=Some(l.email), ~submitLabel=t`Save`)
              | _ => React.null
              }}
            </>
          }}
          {switch failure {
          | Some(message) =>
            <p className="text-sm text-red-600 dark:text-red-400"> {message->React.string} </p>
          | None => React.null
          }}
        </div>
        <ConfirmDialog
          isOpen=confirmingUnlink
          setIsOpen={f =>
            if !f(confirmingUnlink) {
              setConfirmingUnlink(_ => false)
            }}
          title={t`Unlink PlayByPoint?`}
          description={t`Your password and session are deleted and auto-join stops. Events already synced stay in your list.`}
          onConfirmed={_ => {
            disconnect()
            setConfirmingUnlink(_ => false)
          }}
        />
      </div>}
  </WaitForMessages>
}
