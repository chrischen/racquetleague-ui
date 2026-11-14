%%raw("import { t } from '@lingui/macro'")

/* Auto-join on a Picklr session the viewer is waitlisted for: when Picklr's
   "Waitlist Available" email reaches pkuru, pkuru accepts the spot for them
   on Picklr, only ever one that is free with their membership (the worker
   checks, and stops with NOT_FREE). Without that email nothing happens, so
   the explainer asks them to forward Picklr's emails. It can be on for any
   number of sessions. Shows nothing unless it applies: the API checks the
   event before the link, so NOT_LINKED means a waitlisted viewer who could
   link their account. A watch that stopped says why (`error`). */

module Fragment = %relay(`
  fragment EventAutoJoinToggle_event on Event {
    id
    viewerAutoJoin {
      available
      unavailableReason
      status
      error
    }
  }
`)

module Mutation = %relay(`
  mutation EventAutoJoinToggleMutation($input: SetEventAutoJoinInput!) {
    setEventAutoJoin(input: $input) {
      event {
        ...EventAutoJoinToggle_event
      }
      viewer {
        ...PlayByPointConnectCard_user
      }
      errors {
        message
      }
    }
  }
`)

let button = "inline-flex justify-center items-center px-3 py-2 rounded-lg text-sm font-bold bg-[#a3e635] text-gray-900 hover:bg-[#84cc16] focus:outline-none focus:ring-2 focus:ring-[#a3e635] transition-colors disabled:opacity-50 shrink-0"
let quietButton = "inline-flex justify-center items-center px-3 py-2 rounded-lg text-sm font-semibold border border-gray-300 dark:border-gray-700 text-gray-800 dark:text-gray-200 hover:bg-gray-50 dark:hover:bg-[#2a2b30] transition-colors disabled:opacity-50 shrink-0"
let settingsLink = "font-medium text-indigo-600 hover:text-indigo-500 dark:text-indigo-400"

@react.component
let make = (~event) => {
  open Lingui.Util
  let ts = Lingui.UtilString.t
  let data = Fragment.use(event)
  let (commit, saving) = Mutation.use()
  let (failure, setFailure) = React.useState(() => None)

  let errorCopy = (code: string) =>
    switch code {
    | "NOT_WAITLISTED" => ts`You're no longer on this session's waitlist.`
    | "EVENT_STARTED" => ts`This session has already started.`
    | "LINK_NOT_ACTIVE" => ts`Your PlayByPoint account needs to be linked again first.`
    | _ => ts`Something went wrong. Please try again.`
    }

  let set = (~enabled) => {
    setFailure(_ => None)
    commit(
      ~variables={input: {eventId: data.id, enabled}},
      ~onCompleted=(res, _) =>
        switch res.setEventAutoJoin.errors
        ->Option.flatMap(errs => errs->Array.get(0))
        ->Option.map(e => e.message) {
        | Some(code) => setFailure(_ => Some(errorCopy(code)))
        | None => ()
        },
      ~onError=_ => setFailure(_ => Some(ts`Something went wrong. Please try again.`)),
    )->RescriptRelay.Disposable.ignore
  }

  let card = (children: React.element) =>
    <WaitForMessages>
      {() =>
        <div
          className="mx-3 mt-3 rounded-lg border border-gray-200 dark:border-gray-800 bg-white dark:bg-[#1a1a1a] px-4 py-3 space-y-2">
          children
          {switch failure {
          | Some(message) =>
            <p className="text-sm text-red-600 dark:text-red-400"> {message->React.string} </p>
          | None => React.null
          }}
        </div>}
    </WaitForMessages>

  let explainer =
    <p className="text-xs text-gray-500 dark:text-gray-400">
      {t`When Picklr emails you that a spot opened, pkuru accepts it for you right away. Have your mailbox forward Picklr's emails to pkuru (your club's forwarding address works) so that email reaches us. pkuru only takes spots that are free with your membership, so you're never charged.`}
    </p>

  /* Why the last watch on this session stopped, when it didn't stop
     because the viewer turned it off. */
  let stoppedBecause = (code: string) =>
    switch code {
    | "NOT_FREE" =>
      ts`Auto-join stopped: this session isn't free with your membership, and auto-join only takes free spots.`
    | "LOGIN_REJECTED" =>
      ts`Auto-join stopped: PlayByPoint didn't accept your password. Link your account again in settings.`
    | "NOT_WAITLISTED" => ts`Auto-join stopped: you're no longer on this session's waitlist on Picklr.`
    | "SESSION_GONE" | "SESSION_NOT_FOUND" | "PROGRAM_CLOSED" =>
      ts`Auto-join stopped: Picklr no longer lists this session.`
    | _ => ts`Auto-join stopped.`
    }

  switch data.viewerAutoJoin {
  | None => React.null
  | Some(a) =>
    switch (a.status, a.available, a.unavailableReason) {
    | (Some(Cancelled), _, _) if a.error == Some("NOT_FREE") =>
      card(
        <p className="text-sm text-gray-700 dark:text-gray-300">
          {a.error->Option.map(stoppedBecause)->Option.getOr("")->React.string}
        </p>,
      )
    | (Some(Expired), _, _) =>
      card(
        <p className="text-sm text-gray-700 dark:text-gray-300">
          {t`The session started before a spot opened.`}
        </p>,
      )
    /* Only while still waitlisted: nothing reads the session between
       emails, so a spot taken another way (by hand, or approved on Picklr)
       leaves its watch on until the session starts. */
    | (Some(Watching), true, _) =>
      card(
        <>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <p className="text-sm font-medium text-gray-900 dark:text-gray-100">
              {t`Auto-join is on: waiting for a spot to open.`}
            </p>
            <button
              type_="button"
              disabled=saving
              onClick={_ => set(~enabled=false)}
              className=quietButton>
              {t`Turn off`}
            </button>
          </div>
          explainer
        </>,
      )
    | (Some(Accepting), _, _) =>
      card(
        <p className="text-sm font-medium text-gray-900 dark:text-gray-100">
          {t`A spot opened. Accepting it for you…`}
        </p>,
      )
    | (Some(Joined), _, _) =>
      card(
        <p className="text-sm font-medium text-green-700 dark:text-green-400">
          {t`pkuru accepted a spot for you on Picklr.`}
        </p>,
      )
    | (_, true, _) =>
      card(
        <>
          {switch (a.status, a.error) {
          | (Some(Cancelled), Some(code)) =>
            <p className="text-sm text-red-600 dark:text-red-400"> {stoppedBecause(code)->React.string} </p>
          | _ => React.null
          }}
          <div className="flex flex-wrap items-center justify-between gap-2">
            <p className="text-sm font-medium text-gray-900 dark:text-gray-100">
              {t`You're on the waitlist.`}
            </p>
            <button
              type_="button"
              disabled=saving
              onClick={_ => set(~enabled=true)}
              className=button>
              {t`Turn on auto-join`}
            </button>
          </div>
          explainer
        </>,
      )
    | (_, false, Some("NOT_LINKED")) =>
      card(
        <p className="text-sm text-gray-700 dark:text-gray-300">
          {(ts`Link your Picklr account to have pkuru accept a spot for you when one opens.` ++ " ")->React.string}
          <LangProvider.Router.Link to="/settings/profile" className=settingsLink>
            {t`Link PlayByPoint`}
          </LangProvider.Router.Link>
        </p>,
      )
    | (_, false, Some("LINK_NOT_ACTIVE")) =>
      card(
        <p className="text-sm text-gray-700 dark:text-gray-300">
          {(ts`Your PlayByPoint account needs attention before auto-join can be turned on.` ++ " ")->React.string}
          <LangProvider.Router.Link to="/settings/profile" className=settingsLink>
            {t`Settings`}
          </LangProvider.Router.Link>
        </p>,
      )
    | _ => React.null
    }
  }
}
