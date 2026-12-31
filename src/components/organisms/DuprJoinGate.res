%%raw("import { t } from '@lingui/macro'")

/* Shown instead of joining when an event's results go to DUPR and DUPR
   won't take the viewer: DUPR only accepts results for players it knows and
   allows, so it asks partners to let only those register (and only DUPR+
   members for a DUPR+ event). The server refuses the join with a code; each
   has its reason here.

   - LinkRequired: no DUPR account linked. The connect card links one in
     place, or explains how to create one, and the join goes ahead as soon
     as the link lands.
   - Unverified: DUPR didn't confirm the account just now. Trying again asks
     DUPR afresh; reconnecting in settings renews the link.
   - ReconnectRequired: the link has no token left to ask DUPR with (DUPR
     refused its renewal), so trying again can't help: the connect card
     reconnects in place, and the join goes ahead once it lands.
   - Restricted: DUPR restricts the account from rated play (no BASIC_L1).
   - PlusRequired: a DUPR+ event, and the viewer isn't DUPR+. Trying again
     asks DUPR afresh, so a membership bought just now counts. */
type reason = LinkRequired | Unverified | ReconnectRequired | Restricted | PlusRequired

/* The reason a refused join answers with, from the server's code. */
let reasonOfCode = (code: string): option<reason> =>
  switch code {
  | "DUPR_LINK_REQUIRED" => Some(LinkRequired)
  | "DUPR_UNVERIFIED" => Some(Unverified)
  | "DUPR_RECONNECT_REQUIRED" => Some(ReconnectRequired)
  | "DUPR_RESTRICTED" => Some(Restricted)
  | "DUPR_PLUS_REQUIRED" => Some(PlusRequired)
  | _ => None
  }

@react.component
let make = (
  ~isOpen: bool,
  ~onClose: unit => unit,
  ~query: RescriptRelay.fragmentRefs<[> #DuprConnectCard_query]>,
  // Try the join again: once linked, or to have DUPR asked afresh.
  ~onLinked: unit => unit,
  ~reason: reason=LinkRequired,
) => {
  open Lingui.Util
  let notNow = <Button.Button plain=true onClick={_ => onClose()}> {t`Not now`} </Button.Button>
  let tryAgain =
    <Button.Button color=#indigo onClick={_ => onLinked()}> {t`Try again`} </Button.Button>
  <WaitForMessages>
    {() =>
      <Dialog.Dialog open_=isOpen onClose={_ => onClose()} size=#lg>
        {switch reason {
        | LinkRequired =>
          <>
            <Dialog.DialogTitle> {t`This is a DUPR event`} </Dialog.DialogTitle>
            <Dialog.DialogDescription>
              {t`Results from this event are sent to DUPR, so only players with a linked DUPR account can join. Link yours below, then you're in.`}
            </Dialog.DialogDescription>
            <Dialog.DialogBody>
              <DuprConnectCard query onChanged=onLinked />
            </Dialog.DialogBody>
            <Dialog.DialogActions> {notNow} </Dialog.DialogActions>
          </>
        | Unverified =>
          <>
            <Dialog.DialogTitle> {t`We couldn't confirm your DUPR account`} </Dialog.DialogTitle>
            <Dialog.DialogDescription>
              {t`DUPR didn't confirm your account just now. Try again in a moment, or reconnect DUPR in your settings.`}
            </Dialog.DialogDescription>
            <Dialog.DialogActions>
              <LangProvider.Router.Link
                to="/settings/profile"
                className="mr-auto text-sm font-medium text-indigo-600 hover:text-indigo-500 dark:text-indigo-400">
                {t`DUPR settings`}
              </LangProvider.Router.Link>
              {notNow}
              {tryAgain}
            </Dialog.DialogActions>
          </>
        | ReconnectRequired =>
          <>
            <Dialog.DialogTitle> {t`Reconnect your DUPR account`} </Dialog.DialogTitle>
            <Dialog.DialogDescription>
              {t`Your DUPR connection has expired, so we can't confirm your account with DUPR. Reconnect it below, then you're in.`}
            </Dialog.DialogDescription>
            <Dialog.DialogBody>
              <DuprConnectCard query onChanged=onLinked />
            </Dialog.DialogBody>
            <Dialog.DialogActions> {notNow} </Dialog.DialogActions>
          </>
        | Restricted =>
          <>
            <Dialog.DialogTitle> {t`DUPR has restricted your account`} </Dialog.DialogTitle>
            <Dialog.DialogDescription>
              {t`DUPR has restricted your account from rated play, so you can't join DUPR events. Contact DUPR support for help.`}
            </Dialog.DialogDescription>
            <Dialog.DialogActions>
              <Button.Button plain=true onClick={_ => onClose()}> {t`Close`} </Button.Button>
            </Dialog.DialogActions>
          </>
        | PlusRequired =>
          <>
            <Dialog.DialogTitle> {t`This is a DUPR+ event`} </Dialog.DialogTitle>
            <Dialog.DialogDescription>
              {t`Only DUPR+ members can join this event. Get DUPR+ in the DUPR app, then try again.`}
            </Dialog.DialogDescription>
            <Dialog.DialogActions>
              {notNow}
              {tryAgain}
            </Dialog.DialogActions>
          </>
        }}
      </Dialog.Dialog>}
  </WaitForMessages>
}
