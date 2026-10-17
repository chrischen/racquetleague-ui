%%raw("import { t } from '@lingui/macro'")

/* The event page's "Notify club", for the event's admins (its creator, and
   its club's owners and full members): tells the club's members about the
   event, with an optional note, by push or else by email. Members already on
   the event, and its host, aren't told; the email's unsubscribe link is the
   club's page, since leaving the club is the only way to stop these.

   At most once every three days per event: under the button is when it was
   last sent and by whom, and until it can go again the button is greyed out
   with the time. The API (notifyClubOfEvent) applies the rules; the ones the
   page can see are mirrored here so the button explains itself. */

module Fragment = %relay(`
  fragment ClubNotifyButton_event on Event {
    id
    endDate
    deleted
    shadow
    club {
      id
    }
    clubNotification {
      lastSentAt
      nextAvailableAt
      lastSentBy {
        id
        lineUsername
      }
    }
  }
`)

module Mutation = %relay(`
  mutation ClubNotifyButtonMutation($eventId: ID!, $note: String) {
    notifyClubOfEvent(eventId: $eventId, note: $note) {
      recipientCount
      errors {
        message
      }
      event {
        id
        ...ClubNotifyButton_event
      }
    }
  }
`)

let maxNoteLength = 500

@react.component
let make = (~event) => {
  open Lingui.Util
  let ts = Lingui.UtilString.t
  let intl = ReactIntl.useIntl()
  let event = Fragment.use(event)
  let (commit, sending) = Mutation.use()
  let (dialogOpen, setDialogOpen) = React.useState(() => false)
  let (note, setNote) = React.useState(() => "")
  let (error, setError) = React.useState(() => None)
  // How many members the last send from this page reached.
  let (sentTo, setSentTo) = React.useState(() => None)

  let dayTime = (d: Js.Date.t) =>
    intl->ReactIntl.Intl.formatDateWithOptions(
      d,
      ReactIntl.dateTimeFormatOptions(
        ~month=#short,
        ~day=#numeric,
        ~hour=#"2-digit",
        ~minute=#"2-digit",
        (),
      ),
    )

  let now = Date.now()
  let isOver =
    event.endDate
    ->Option.map(d => d->Util.Datetime.toDate->Date.getTime <= now)
    ->Option.getOr(false)
  let waitUntil =
    event.clubNotification
    ->Option.map(n => n.nextAvailableAt->Util.Datetime.toDate)
    ->Option.filter(d => d->Date.getTime > now)

  let errorCopy = (code: string) =>
    switch code {
    | "NOT_AUTHORIZED" => ts`Only the event's host and the club's owners and full members can notify the club.`
    | "NO_CLUB" => ts`This event doesn't belong to a club.`
    | "NOT_JOINABLE" => ts`This event can't be joined anymore, so the club wasn't notified.`
    | "NOTE_TOO_LONG" => ts`The note is too long.`
    | "COOLDOWN" => ts`The club was notified about this event recently. Try again later.`
    | "SEND_FAILED" => ts`The notification couldn't be sent. Please try again.`
    | _ => ts`Something went wrong. Please try again.`
    }

  let send = () => {
    setError(_ => None)
    let trimmed = note->String.trim
    commit(
      ~variables={eventId: event.id, note: ?(trimmed == "" ? None : Some(trimmed))},
      ~onCompleted=(res, _) =>
        switch res.notifyClubOfEvent.errors->Option.flatMap(errs => errs[0]) {
        | Some(e) => setError(_ => Some(errorCopy(e.message)))
        | None =>
          setDialogOpen(_ => false)
          setNote(_ => "")
          setSentTo(_ => res.notifyClubOfEvent.recipientCount)
        },
      ~onError=_ => setError(_ => Some(errorCopy(""))),
    )->RescriptRelay.Disposable.ignore
  }

  switch (event.club, event.deleted, event.shadow) {
  | (Some(_), None, None | Some(false)) if !isOver =>
    <>
      <div className="flex flex-col items-start gap-1">
        <Button.Button
          disabled={waitUntil->Option.isSome || sending}
          onClick={_ => {
            setError(_ => None)
            setSentTo(_ => None)
            setDialogOpen(_ => true)
          }}>
          <Lucide.Send size=13 \"aria-hidden"="true" />
          {t`Notify club`}
        </Button.Button>
        {switch (sentTo, event.clubNotification) {
        | (Some(0), _) =>
          <p className="font-mono text-[10px] text-gray-500 dark:text-gray-400">
            {t`Every member is already on this event, so nobody was notified.`}
          </p>
        | (Some(count), _) =>
          <p className="font-mono text-[10px] text-[#547817] dark:text-[#bdf25d]">
            {(ts`Members notified:` ++ " " ++ count->Int.toString)->React.string}
          </p>
        | (None, Some(last)) =>
          <p className="font-mono text-[10px] text-gray-500 dark:text-gray-400">
            {(ts`Club last notified:` ++
            " " ++
            last.lastSentAt->Util.Datetime.toDate->dayTime ++
            last.lastSentBy
            ->Option.flatMap(u => u.lineUsername)
            ->Option.map(name => " · " ++ name)
            ->Option.getOr(""))->React.string}
          </p>
        | (None, None) => React.null
        }}
        {switch (sentTo, waitUntil) {
        | (None, Some(d)) =>
          <p className="font-mono text-[10px] text-gray-500 dark:text-gray-400">
            {(ts`Can notify again:` ++ " " ++ dayTime(d))->React.string}
          </p>
        | _ => React.null
        }}
      </div>
      <Dialog.Dialog open_=dialogOpen onClose={_ => setDialogOpen(_ => false)} size=#lg>
        <Dialog.DialogTitle> {t`Notify the club`} </Dialog.DialogTitle>
        <Dialog.DialogDescription>
          {t`Club members who aren't on this event yet will get a notification about it, by push or email. You can do this once every three days.`}
        </Dialog.DialogDescription>
        <Dialog.DialogBody>
          <label className="block">
            <span className="mb-1 block text-sm font-medium text-gray-900 dark:text-gray-100">
              {t`Note (optional)`}
            </span>
            <textarea
              value=note
              rows=4
              maxLength=maxNoteLength
              onChange={e => setNote(_ => ReactEvent.Form.target(e)["value"])}
              placeholder={ts`Anything members should know: what to bring, who it's for…`}
              className="w-full resize-none rounded-lg border border-gray-200 bg-white px-3 py-2 text-sm text-gray-900 placeholder:text-gray-400 focus:outline-none focus:ring-2 focus:ring-[#a3e635] dark:border-[#3a3b40] dark:bg-[#222326] dark:text-gray-100 dark:placeholder:text-gray-500"
            />
          </label>
          <p className="mt-1 text-right font-mono text-[10px] text-gray-400 dark:text-gray-500">
            {(note->String.length->Int.toString ++ " / " ++ maxNoteLength->Int.toString)->React.string}
          </p>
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
            disabled=sending
            onClick={_ => send()}
            className="rounded-lg bg-[#a3e635] px-3 py-2 text-sm font-bold text-gray-900 hover:bg-[#84cc16] disabled:opacity-50">
            {sending ? t`Sending…` : t`Send`}
          </button>
        </Dialog.DialogActions>
      </Dialog.Dialog>
    </>
  | _ => React.null
  }
}
