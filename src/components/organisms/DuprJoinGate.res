%%raw("import { t } from '@lingui/macro'")

/* Shown instead of joining when an event's results go to DUPR and the viewer
   has not linked a DUPR account. DUPR only accepts results for players it
   knows, so it asks partners to let only linked players register for these
   events. The connect card links the account in place — or explains how to
   create one — and the join goes ahead as soon as the link lands. */
@react.component
let make = (
  ~isOpen: bool,
  ~onClose: unit => unit,
  ~query: RescriptRelay.fragmentRefs<[> #DuprConnectCard_query]>,
  ~onLinked: unit => unit,
) => {
  open Lingui.Util
  <WaitForMessages>
    {() =>
      <Dialog.Dialog open_=isOpen onClose={_ => onClose()} size=#lg>
        <Dialog.DialogTitle> {t`This is a DUPR event`} </Dialog.DialogTitle>
        <Dialog.DialogDescription>
          {t`Results from this event are sent to DUPR, so only players with a linked DUPR account can join. Link yours below, then you're in.`}
        </Dialog.DialogDescription>
        <Dialog.DialogBody>
          <DuprConnectCard query onChanged=onLinked />
        </Dialog.DialogBody>
        <Dialog.DialogActions>
          <Button.Button plain=true onClick={_ => onClose()}> {t`Not now`} </Button.Button>
        </Dialog.DialogActions>
      </Dialog.Dialog>}
  </WaitForMessages>
}
