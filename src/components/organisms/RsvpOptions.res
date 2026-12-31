// %%raw("import { css, cx } from '@linaria/core'")
%%raw("import { t, plural } from '@lingui/macro'")
open Lingui.Util
module Fragment = %relay(`
  fragment RsvpOptions_rsvp on Rsvp {
    id
    listType
    user {
      id
      lineUsername
    }
    payment {
      id
      amount
      currency
      # Status values: 0 = Authorized (legacy hold), 1 = Charged, 2 = Refunded,
      # 3 = Charge failed (card still on file), 4 = Pending, 5 = Card on file
      status
      # Whether the row is in a state the server would charge (or capture);
      # whether the event can collect at all is Event.chargesEnabled.
      chargeable
    }
  }
`)

// refund: false keeps a collected payment; the RSVP is still removed from the
// event's lists (stored as cancelled on the server).
module RsvpOptionsDeleteMutation = %relay(`
 mutation RsvpOptionsDeleteMutation($connections: [ID!]!, $id: ID!, $userId: ID!, $refund: Boolean) {
   deleteRsvpFromEvent(eventId: $id, userId: $userId, refund: $refund) {
     eventIds @deleteEdge(connections: $connections)
     errors {
       message
     }
   }
 }
`)

module RsvpOptionsUpdateListTypeMutation = %relay(`
 mutation RsvpOptionsUpdateListTypeMutation($input: UpdateRsvpListTypeInput!) {
   updateRsvpListType(input: $input) {
     rsvp {
       id
       listType
     }
     errors {
       message
     }
   }
 }
`)

// Charges the card the player saved (or captures a legacy hold). A declined
// charge returns the payment too, now status 3, together with the error.
module RsvpOptionsCapturePaymentMutation = %relay(`
  mutation RsvpOptionsCapturePaymentMutation($paymentId: ID!) {
    captureRsvpPayment(paymentId: $paymentId) {
      payment {
        id
        status
        chargeable
      }
      errors {
        message
      }
    }
  }
`)

module RsvpOptionsRefundPaymentMutation = %relay(`
  mutation RsvpOptionsRefundPaymentMutation($paymentId: ID!) {
    refundRsvpPayment(paymentId: $paymentId) {
      payment {
        id
        status
      }
      errors {
        message
      }
    }
  }
`)

@react.component
// chargesEnabled: the event's payment account can collect (Event.chargesEnabled).
// Without it the charge actions are hidden: a platform-mode event has nothing
// to charge to.
let make = (
  ~rsvp,
  ~eventId,
  ~eventActivitySlug,
  ~isAdmin=false,
  ~chargesEnabled=false,
  ~connectionKey="RSVPSection_event_rsvps",
  ~triggerClassName="w-full text-left",
  // The viewer's conversation with this person, when they have one: offered
  // as a menu item.
  ~threadPath: option<string>=?,
  // The viewer may write to this person first (they organise the event).
  // Offered only when there is no conversation to open.
  ~canMessage: bool=false,
  ~children,
) => {
  let (commitMutationDeleteRsvp, _isMutationInFlight) = RsvpOptionsDeleteMutation.use()
  let (
    commitMutationUpdateListType,
    _isUpdateMutationInFlight,
  ) = RsvpOptionsUpdateListTypeMutation.use()
  let (commitCapturePayment, _) = RsvpOptionsCapturePaymentMutation.use()
  let (commitRefundPayment, _) = RsvpOptionsRefundPaymentMutation.use()
  let rsvp = Fragment.use(rsvp)
  let nav = LangProvider.Router.useNavigate()
  let ts = Lingui.UtilString.t
  // The last failed action on this RSVP (a removal, a charge, a refund, a move
  // between lists), shown under the trigger.
  let (actionError, setActionError) = React.useState(() => None)

  let onDeleteRsvp = (userId, ~refund) => {
    let connectionId = RescriptRelay.ConnectionHandler.getConnectionID(
      eventId->RescriptRelay.makeDataId,
      connectionKey,
      (),
    )
    setActionError(_ => None)
    commitMutationDeleteRsvp(
      ~variables={
        id: eventId,
        userId,
        connections: [connectionId],
        refund,
      },
      ~onCompleted=(response, _) =>
        setActionError(_ =>
          response.deleteRsvpFromEvent.errors
          ->Option.flatMap(errors => errors->Array.get(0))
          ->Option.map(e => e.message)
        ),
    )->RescriptRelay.Disposable.ignore
  }

  let onUpdateListType = (rsvpId, listType) => {
    setActionError(_ => None)
    commitMutationUpdateListType(
      ~variables={
        input: {
          rsvpId,
          listType,
        },
      },
      ~onCompleted=(response, _) =>
        setActionError(_ =>
          response.updateRsvpListType.errors
          ->Option.flatMap(errors => errors->Array.get(0))
          ->Option.map(e =>
            switch e.message {
            | "DUPR_LINK_REQUIRED" =>
              ts`This player hasn't linked DUPR, so they can't join a DUPR event.`
            | "DUPR_UNVERIFIED" =>
              ts`DUPR couldn't confirm this player just now, so they can't join a DUPR event yet.`
            | "DUPR_RECONNECT_REQUIRED" =>
              ts`This player has to reconnect their DUPR account before they can join a DUPR event.`
            | "DUPR_RESTRICTED" =>
              ts`DUPR restricts this player from rated play, so they can't join a DUPR event.`
            | "DUPR_PLUS_REQUIRED" => ts`This player isn't DUPR+, so they can't join a DUPR+ event.`
            | other => other
            }
          )
        ),
    )->RescriptRelay.Disposable.ignore
  }

  let (isOpen, setIsOpen) = React.useState(() => false)
  let (isUpdateDialogOpen, setIsUpdateDialogOpen) = React.useState(() => false)
  // Removing a player whose payment was collected asks whether to refund it.
  let (refundPromptOpen, setRefundPromptOpen) = React.useState(() => false)

  let onChargePayment = paymentId => {
    setActionError(_ => None)
    commitCapturePayment(
      ~variables={paymentId: paymentId},
      ~onCompleted=(response, _) =>
        setActionError(_ =>
          response.captureRsvpPayment.errors
          ->Option.flatMap(errors => errors->Array.get(0))
          ->Option.map(e => e.message)
        ),
    )->RescriptRelay.Disposable.ignore
  }

  let onRefundPayment = paymentId => {
    setActionError(_ => None)
    commitRefundPayment(
      ~variables={paymentId: paymentId},
      ~onCompleted=(response, _) =>
        setActionError(_ =>
          response.refundRsvpPayment.errors
          ->Option.flatMap(errors => errors->Array.get(0))
          ->Option.map(e => e.message)
        ),
    )->RescriptRelay.Disposable.ignore
  }

  open Dropdown
  <>
    <Dropdown>
      <HeadlessUi.MenuButton className={triggerClassName}> {children} </HeadlessUi.MenuButton>
      <DropdownMenu className="z-[60]">
        {rsvp.user
        ->Option.map(user =>
          <DropdownItem
            onClick={_ => {
              nav("/league/" ++ eventActivitySlug ++ "/p/" ++ user.id, None)
            }}>
            {t`View Profile`}
          </DropdownItem>
        )
        ->Option.getOr(React.null)}
        {switch (threadPath, canMessage, rsvp.user) {
        | (Some(path), _, _) =>
          <DropdownItem onClick={_ => nav(path, None)}> {t`View message thread`} </DropdownItem>
        | (None, true, Some(user)) =>
          <DropdownItem
            onClick={_ => nav(DirectMessage.threadPathFromEvent(user.id, ~eventId), None)}>
            {t`Message`}
          </DropdownItem>
        | _ => React.null
        }}
        {isAdmin
          ? <>
              {switch rsvp.listType {
              | Some(1) =>
                <DropdownItem
                  onClick={_ => {
                    onUpdateListType(rsvp.id, 0)
                  }}>
                  {t`Approve RSVP`}
                </DropdownItem>
              | Some(0) | None =>
                <DropdownItem
                  onClick={e => {
                    e->JsxEventU.Mouse.stopPropagation
                    setIsUpdateDialogOpen(_ => true)
                  }}>
                  {t`Move to Pending List`}
                </DropdownItem>
              | _ => React.null
              }}
              <DropdownItem
                onClick={e => {
                  e->JsxEventU.Mouse.stopPropagation
                  switch rsvp.payment {
                  | Some({status: 1}) => setRefundPromptOpen(_ => true)
                  | _ => setIsOpen(_ => true)
                  }
                }}>
                {t`Remove from event`}
              </DropdownItem>
              {switch rsvp.payment {
              | Some({id: paymentId, status: 5, chargeable: true}) if chargesEnabled =>
                <DropdownItem onClick={_ => onChargePayment(paymentId)}>
                  {t`Charge payment`}
                </DropdownItem>
              | Some({id: paymentId, status: 3, chargeable: true}) if chargesEnabled =>
                <DropdownItem onClick={_ => onChargePayment(paymentId)}>
                  {t`Retry charge`}
                </DropdownItem>
              | Some({id: paymentId, status: 0, chargeable: true}) if chargesEnabled =>
                <DropdownItem onClick={_ => onChargePayment(paymentId)}>
                  {t`Capture payment`}
                </DropdownItem>
              | Some({id: paymentId, status: 1}) =>
                <DropdownItem onClick={_ => onRefundPayment(paymentId)}>
                  {t`Refund payment`}
                </DropdownItem>
              // 6: the issuer wants the player (3-D Secure). Nothing the
              // organizer can do but wait; say so instead of offering a retry
              // the issuer would refuse again.
              | Some({status: 6}) =>
                <DropdownHeader
                  className="text-xs/5 text-amber-600 dark:text-amber-400 max-w-56">
                  {t`Waiting for the player to authenticate the payment (3-D Secure)`}
                </DropdownHeader>
              | _ => React.null
              }}
            </>
          : React.null}
      </DropdownMenu>
    </Dropdown>
    {switch actionError {
    | Some(message) =>
      <span className="block font-mono text-[10px] text-red-500 dark:text-red-400 leading-tight">
        {message->React.string}
      </span>
    | None => React.null
    }}
    {rsvp.user
    ->Option.map(user =>
      <ConfirmDialog
        title={t`Remove this RSVP`}
        description={t`Are you sure you want to remove this person from the event?`}
        // confirmText={t`Leave`}
        // cancelText={t`Cancel`}
        setIsOpen
        isOpen
        onConfirmed={_ => {
          onDeleteRsvp(user.id, ~refund=true)
        }}

        // Optional: specify confirm button color if default red is not desired
        // confirmButtonColor=#zinc
      />
    )
    ->Option.getOr(React.null)}
    {switch (rsvp.user, rsvp.payment) {
    | (Some(user), Some({status: 1, amount, currency})) =>
      open Alert
      open Button
      let name = user.lineUsername->Option.getOr(Lingui.UtilString.t`This player`)
      let paid = PaymentIndicator.getCurrencySymbol(currency) ++ Int.toString(amount)
      let choose = refund => {
        setRefundPromptOpen(_ => false)
        onDeleteRsvp(user.id, ~refund)
      }
      // Either way the player leaves the event's lists. Keeping the payment
      // stores their RSVP as cancelled; rejoining brings them back with it.
      <Alert open_=refundPromptOpen onClose=setRefundPromptOpen>
        <AlertTitle> {t`Refund ${name}?`} </AlertTitle>
        <AlertDescription>
          {t`${name} paid ${paid}. Refund it and remove them from the event, or keep the payment and cancel their RSVP without a refund.`}
        </AlertDescription>
        <AlertActions>
          <Button plain=true onClick={_ => setRefundPromptOpen(_ => false)}> {t`Cancel`} </Button>
          <Button outline=true onClick={_ => choose(false)}> {t`Keep payment`} </Button>
          <Button color=#red onClick={_ => choose(true)}> {t`Refund and remove`} </Button>
        </AlertActions>
      </Alert>
    | _ => React.null
    }}
    <ConfirmDialog
      title={t`Move to Pending List`}
      description={t`This user will be removed from the Going/Waitlist. Their position will be lost if you move them back in. Are you sure you want to restrict their RSVP?`}
      setIsOpen={setIsUpdateDialogOpen}
      isOpen={isUpdateDialogOpen}
      onConfirmed={_ => {
        onUpdateListType(rsvp.id, 1)
      }}
    />
  </>
}
