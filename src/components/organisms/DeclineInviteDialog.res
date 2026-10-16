%%raw("import { t } from '@lingui/macro'")
open Lingui.Util
open Alert
open Button

// Turning down an invitation to an event. Nobody is notified; the event's
// organizers see the decline on the event. The declined RSVP leaves the
// event's lists (`connections`) and the viewer's standing on the event
// (viewerRsvpStatus) refreshes wherever it is shown.
module Mutation = %relay(`
  mutation DeclineInviteDialogMutation($connections: [ID!]!, $eventId: ID!) {
    declineInvite(eventId: $eventId) {
      rsvpIds @deleteEdge(connections: $connections)
      event { id viewerRsvpStatus }
      errors { message }
    }
  }
`)

let ts = Lingui.UtilString.t

// The server's error codes (Mutation.declineInvite), in words.
let errorText = code =>
  switch code {
  | "NOT_INVITED" => ts`This invitation is no longer open.`
  | "NOT_LOGGED_IN" => ts`Sign in to answer this invitation.`
  | _ => ts`The invitation couldn't be declined. Try again.`
  }

@react.component
let make = (
  ~eventId: string,
  ~connections: array<RescriptRelay.dataId>,
  ~isOpen: bool,
  ~setIsOpen: (bool => bool) => unit,
  ~onDeclined: unit => unit=() => (),
) => {
  let (decline, declining) = Mutation.use()
  let (error, setError) = React.useState((): option<string> => None)

  let close = () => {
    setIsOpen(_ => false)
    setError(_ => None)
  }

  let submit = () => {
    setError(_ => None)
    decline(
      ~variables={connections, eventId},
      ~onCompleted=(response, _) =>
        switch response.declineInvite.errors->Option.flatMap(errors => errors->Array.get(0)) {
        | Some({message: code}) => setError(_ => Some(errorText(code)))
        | None =>
          close()
          onDeclined()
        },
      ~onError=_ => setError(_ => Some(errorText(""))),
    )->RescriptRelay.Disposable.ignore
  }

  <Alert open_=isOpen onClose={setIsOpen}>
    <AlertTitle> {t`Decline invitation`} </AlertTitle>
    <AlertDescription>
      {t`The event's organizers will see that you declined. You can still join later if there's room.`}
    </AlertDescription>
    {switch error {
    | Some(text) =>
      <AlertBody>
        <p className="text-sm text-red-600 dark:text-red-400"> {text->React.string} </p>
      </AlertBody>
    | None => React.null
    }}
    <AlertActions>
      <Button plain=true onClick={_ => close()}> {t`Cancel`} </Button>
      <Button disabled=declining onClick={_ => submit()}>
        {declining ? t`Declining...` : t`Decline invitation`}
      </Button>
    </AlertActions>
  </Alert>
}
