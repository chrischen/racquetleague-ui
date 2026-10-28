%%raw("import { t } from '@lingui/macro'")
open Lingui.Util

module JoinEventMutation = %relay(`
  mutation EventStickyFooterJoinMutation($connections: [ID!]!, $eventId: ID!) {
    joinEvent(eventId: $eventId) {
      edge @appendEdge(connections: $connections) {
        node {
          id
          listType
          # The leave grace runs from it (CancelDeadline).
          joinTime
          user {
            id
            lineUsername
          }
          rating {
            ordinal
            mu
            sigma
          }
        }
      }
      # Refreshes the viewer's badge on this event's row in the events list.
      event { id viewerRsvpStatus }
      errors { message }
    }
  }
`)

module LeaveEventMutation = %relay(`
  mutation EventStickyFooterLeaveMutation($connections: [ID!]!, $eventId: ID!) {
    leaveEvent(eventId: $eventId) {
      eventIds @deleteEdge(connections: $connections)
      event { id viewerRsvpStatus }
      errors { message }
    }
  }
`)

type eventShape = {
  __id: RescriptRelay.dataId,
  id: string,
  price: option<int>,
  currency: option<string>,
  startDate: option<Util.Datetime.t>,
  cancelDeadline: option<int>,
  shadow: option<bool>,
  // Where a shadow event is joined: the venue's own page for the session.
  externalUrl: option<string>,
  deleted: option<Util.Datetime.t>,
}


type viewerUserShape = {
  id: string,
  lineUsername: option<string>,
  email: option<string>,
}

// The viewer's card on file (Viewer.savedCard), as shown in the footer.
type savedCardShape = {
  brand: string,
  last4: string,
}

// The viewer's place on the waitlist (1 = next in, in join order), if their
// RSVP is on it.
let waitlistPositionOf = (~waitlistRsvpIds: array<string>, ~viewerRsvpId: option<string>) =>
  viewerRsvpId
  ->Option.flatMap(id => waitlistRsvpIds->Array.findIndexOpt(w => w == id))
  ->Option.map(i => i + 1)

// Players holding a spot, for the footer's "going/max": the main list up to
// capacity. Whoever is past capacity is on the waitlist, not going.
let goingCountOf = (~mainListCount: int, ~maxRsvps: int) =>
  maxRsvps > 0 ? Math.Int.min(mainListCount, maxRsvps) : mainListCount

// Footer rows span the bar's full width (tint, borders) while their content
// stays aligned with the page's card column. Inside the events drawer, which
// is narrower than the column, this is a no-op.
module Row = {
  @react.component
  let make = (~className: string="", ~inner: string, ~children: React.element) =>
    <div className>
      <div className={"mx-auto w-full max-w-2xl " ++ inner}> children </div>
    </div>
}

@react.component
let make = (
  ~event: eventShape,
  ~viewerUser: option<viewerUserShape>,
  ~isJoined: bool,
  ~isWaitlisted: bool,
  ~isPending: bool,
  ~isUnpaid: bool,
  // The viewer's card on file, if any: offered as a one-click join in place
  // of the Stripe form. The form stays reachable as "use a different card".
  ~savedCard: option<savedCardShape>=?,
  // The card on file when the organizer's account can't take its brand
  // (Event.blockedCardBrands): it is not offered as a one-click join; the
  // footer says why and asks for a different card.
  ~refusedCard: option<savedCardShape>=?,
  ~usingSavedCard: bool=false,
  ~savedCardError: option<string>=?,
  ~onUseSavedCard: unit => unit=() => (),
  ~viewerJoinTime: option<float>,
  ~isPaidEvent: bool,
  // The saved-card flow: the player puts a card on file now and the organizer
  // charges it after the event. Otherwise the button charges immediately.
  ~savedCardFlow: bool,
  ~isFull: bool,
  ~confirmedCount: int,
  ~waitlistCount: int,
  // The viewer's place on the waitlist (1 = next in), when waitlisted.
  ~waitlistPosition: option<int>=?,
  ~maxRsvps: int,
  ~tz: string,
  ~queryFragmentRefs: RescriptRelay.fragmentRefs<[> #UseProfileGate_query]>,
  // An event whose results go to DUPR (tagged `dupr`) only admits players
  // with a linked DUPR account. Without one, joining opens the link flow
  // instead; the server refuses the join too, so this is for the player's
  // sake, not the rule's.
  ~requiresDupr: bool=false,
  ~viewerHasDupr: bool=false,
  // The query the DUPR connect card reads, so the link flow can open right
  // here. Without it the gate is off and the server's refusal is all there is.
  ~duprQuery: option<RescriptRelay.fragmentRefs<[> #DuprConnectCard_query]>>=?,
  ~hasComputedRating: bool,
  ~charging: bool,
  ~onPayClick: unit => unit,
  // On a priced event with no card on file, the card form opens as soon as
  // the join lands: the footer calls this with the new RSVP's id. With a
  // card on file the unpaid state's one-click join takes over instead, where
  // the player can also switch cards.
  ~cardRequiredOnJoin: bool=false,
  ~onJoinedNeedsCard: string => unit=_ => (),
  // The organizer's charge was refused by the card issuer pending the
  // player's authentication (3-D Secure; payment status 6). The spot is
  // still held; the footer asks the player to finish the payment, or to
  // save a different card instead (onPayClick).
  ~needsAuthentication: bool=false,
  ~authenticating: bool=false,
  ~authenticationError: option<string>=?,
  ~onAuthenticateClick: unit => unit=() => (),
  // The organizer's charge was declined (payment status 3). The spot is
  // still held; the footer asks for another card (onPayClick), which
  // supersedes the declined one.
  ~cardDeclined: bool=false,
  // Chat preview + expandable activity feed for joined viewers, rendered at
  // the top of the footer.
  ~chat: React.element=React.null,
  // Rendered as a page rather than in the drawer: no rounded top, since the
  // bar meets the edges of the viewport.
  ~fullWidth: bool=false,
  // The viewer holds an invitation they haven't answered: Claim spot accepts
  // it, and Decline turns it down (DeclineInviteDialog).
  ~isInvited: bool=false,
) => {
  let ts = Lingui.UtilString.t
  let {pathname} = Router.useLocation()

  let (joinEvent, joining) = JoinEventMutation.use()
  let (leaveEvent, leaving) = LeaveEventMutation.use()

  let profileGate = UseProfileGate.use(
    ~query=queryFragmentRefs,
    ~context=ProfileModal.Join,
    ~hasComputedRating,
  )
  let (showLeaveConfirm, setShowLeaveConfirm) = React.useState(() => false)
  let (showDecline, setShowDecline) = React.useState(() => false)
  // Why DUPR won't take the viewer, while the gate is open.
  let (duprGate, setDuprGate) = React.useState((): option<DuprJoinGate.reason> => None)

  let performLeave = () => {
    let connectionId = RescriptRelay.ConnectionHandler.getConnectionID(
      event.__id,
      "PkRSVPSection_event_rsvps",
      (),
    )
    leaveEvent(~variables={eventId: event.id, connections: [connectionId]})->ignore
  }

  // Only a player who holds a spot gives one up by leaving; a request still
  // waiting on a card or on the organizer, or a place on the waitlist, is
  // withdrawn without the warning about the next person taking the spot.
  let holdsSpot = isJoined && !isWaitlisted && !isPending && !isUnpaid
  let doLeave = () => {
    if holdsSpot && waitlistCount > 0 {
      setShowLeaveConfirm(_ => true)
    } else {
      performLeave()
    }
  }

  /* The join itself; refused for DUPR reasons, it opens the gate. */
  let submitJoin = () => {
    let connectionId = RescriptRelay.ConnectionHandler.getConnectionID(
      event.__id,
      "PkRSVPSection_event_rsvps",
      (),
    )
    joinEvent(~variables={eventId: event.id, connections: [connectionId]}, ~onCompleted=(
      response,
      _,
    ) =>
      switch response.joinEvent.errors
      ->Option.getOr([])
      ->Array.findMap(e => DuprJoinGate.reasonOfCode(e.message)) {
      | Some(reason) =>
        // DUPR won't take them (or the page's copy of the viewer was
        // stale): the server knows best, and says why.
        setDuprGate(_ => Some(reason))
      | None =>
      if (
        cardRequiredOnJoin && response.joinEvent.errors->Option.getOr([])->Array.length == 0
      ) {
        // Only an RSVP the gate held back needs the form. One the server
        // confirmed outright (an exemption the client didn't mirror)
        // does not.
        response.joinEvent.edge
        ->Option.flatMap(e => e.node)
        ->Option.filter(node =>
          switch node.listType {
          | None | Some(0) | Some(2) => false
          | Some(_) => true
          }
        )
        ->Option.forEach(node => onJoinedNeedsCard(node.id))
      }
      }
    )->ignore
  }

  let doJoin = () => {
    let proceed = submitJoin
    if requiresDupr && !viewerHasDupr && duprQuery->Option.isSome {
      setDuprGate(_ => Some(DuprJoinGate.LinkRequired))
    } else {
      profileGate.require(proceed)
    }
  }

  // A shadow event is a session the venue runs: it is joined on the venue's
  // site, not here, so the bar says so and links there - for everyone,
  // signed in or not (Magic Patterns "External Events Display Support").
  let externalSource = event.externalUrl->Option.map(Util.externalSource)
  let goingLabel =
    Int.toString(confirmedCount) ++ (maxRsvps > 0 ? "/" ++ Int.toString(maxRsvps) : "")
  let externalFooter =
    <Row
      className={Util.cx([
        "sticky bottom-0 overflow-hidden bg-white dark:bg-[#1e1f23] border-t border-gray-200 dark:border-[#2a2b30] flex-shrink-0",
        fullWidth ? "" : "rounded-t-xl",
      ])}
      inner="px-5 py-3 flex items-center justify-between gap-3">
      <div className="min-w-0">
        <p
          className="flex items-center gap-1.5 text-sm font-semibold text-gray-900 dark:text-gray-100">
          <Lucide.ExternalLink size=14 className="flex-shrink-0 text-gray-400" \"aria-hidden"="true" />
          {t`External event`}
        </p>
        <p className="mt-0.5 truncate font-mono text-[11px] text-gray-500 dark:text-gray-400">
          {switch externalSource {
          | Some(source) => ts`Join on ${source}` ++ " \u00B7 " ++ goingLabel
          | None => goingLabel
          }->React.string}
        </p>
      </div>
      {switch (event.externalUrl, externalSource) {
      | (Some(url), Some(source)) =>
        <a
          href=url
          target="_blank"
          rel="noopener noreferrer"
          onClick={e =>
            if InstallPwa.openInSystemSafari(url) {
              ReactEvent.Mouse.preventDefault(e)
            }}
          className="inline-flex flex-shrink-0 items-center gap-1.5 rounded-md border border-gray-200 bg-white px-4 py-2 text-sm font-semibold text-gray-800 transition-colors hover:bg-gray-50 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:border-[#3a3b40] dark:bg-transparent dark:text-gray-200 dark:hover:bg-[#2a2b30]">
          {ts`Open ${source}`->React.string}
          <Lucide.ExternalLink size=13 \"aria-hidden"="true" />
        </a>
      | _ => React.null
      }}
    </Row>

  switch (event.deleted, viewerUser) {
  | (None, Some(_)) =>
    switch event.shadow {
    | Some(true) => externalFooter
    | _ => {
        let cancelDeadlineDate =
          event.startDate->Option.flatMap(sd =>
            event.cancelDeadline->Option.map(ms =>
              Js.Date.fromFloat(sd->Util.Datetime.toDate->DateFns.getTime -. Int.toFloat(ms))
            )
          )
        let cancelMinutesLeft =
          cancelDeadlineDate->Option.map(d => DateFns.differenceInMinutes(d, Js.Date.make()))
        let deadlinePassed =
          cancelDeadlineDate->Option.isSome &&
            cancelMinutesLeft->Option.map(m => m <= 0.)->Option.getOr(false)
        // A going player who joined past the deadline may still leave for a
        // while (CancelDeadline, the server's rule).
        let graceMinutesLeft =
          isWaitlisted ? None : CancelDeadline.graceMinutesLeft(~joinTime=viewerJoinTime)
        let leaveLocked = CancelDeadline.leaveLocked(
          ~deadlinePassed,
          ~holdsSpot=!isWaitlisted,
          ~joinTime=viewerJoinTime,
        )

        <>
          <div
            className={Util.cx([
              "sticky bottom-0 overflow-hidden bg-white dark:bg-[#1e1f23] border-t border-gray-200 dark:border-[#2a2b30] flex flex-col flex-shrink-0",
              fullWidth ? "" : "rounded-t-xl",
            ])}>
            chat
            {if needsAuthentication {
              // State: the issuer wants the player. One button, which opens
              // Stripe's 3-D Secure step on the organizer's charge; nothing
              // else about the RSVP changes.
              let currencyStr =
                event.currency->Option.map(PaymentIndicator.getCurrencySymbol)->Option.getOr("¥")
              // Named apart from the other branches' amounts: ReScript
              // renames a repeated let to `priceStr$1`, which Lingui then
              // writes into the message as a placeholder ICU cannot parse.
              let priceStr = event.price->Option.map(p => currencyStr ++ Int.toString(p))
              <>
                <Row
                  className="bg-amber-50 dark:bg-amber-900/20 border-b border-amber-200/60 dark:border-amber-800/30"
                  inner="px-5 py-2.5 flex items-center gap-2">
                  <Lucide.ShieldCheck
                    className="w-3 h-3 text-amber-600 dark:text-amber-400 flex-shrink-0"
                  />
                  <span
                    className="font-mono text-[11px] font-medium text-amber-700 dark:text-amber-300 leading-tight">
                    {t`Your card issuer needs you to confirm this payment`}
                  </span>
                </Row>
                <Row
                  className="bg-amber-50/50 dark:bg-amber-900/10 border-b border-amber-200/40 dark:border-amber-800/20"
                  inner="px-5 py-2">
                  <span
                    className="font-mono text-[10px] text-amber-600 dark:text-amber-400 leading-tight">
                    {switch priceStr {
                    | Some(amount) =>
                      t`The organizer tried to charge ${amount} to your saved card, but your bank asked to verify it was you (3-D Secure). Your spot is held meanwhile.`
                    | None =>
                      t`The organizer tried to charge your saved card, but your bank asked to verify it was you (3-D Secure). Your spot is held meanwhile.`
                    }}
                  </span>
                </Row>
                <Row
                  className="bg-white dark:bg-[#1e1f23]"
                  inner="px-5 py-3 flex items-center justify-end gap-3">
                  <button
                    disabled={charging || authenticating}
                    onClick={_ => onPayClick()}
                    className="font-mono text-[11px] text-gray-500 dark:text-gray-400 hover:text-gray-900 dark:hover:text-gray-100 transition-colors uppercase tracking-wider disabled:opacity-50 disabled:cursor-not-allowed">
                    {(charging ? ts`Loading...` : ts`Use a different card`)->React.string}
                  </button>
                  <button
                    disabled={charging || authenticating}
                    onClick={_ => onAuthenticateClick()}
                    className="px-4 py-2 text-sm font-semibold rounded-md transition-colors flex-shrink-0 bg-amber-500 text-white hover:bg-amber-600 inline-flex items-center justify-center gap-1.5 disabled:opacity-60">
                    <Lucide.ShieldCheck className="w-3 h-3" />
                    {if authenticating {
                      (ts`Loading...`)->React.string
                    } else {
                      t`Confirm payment`
                    }}
                  </button>
                </Row>
                {switch authenticationError {
                | Some(message) =>
                  <Row className="bg-white dark:bg-[#1e1f23]" inner="px-5 pb-2">
                    <span
                      className="font-mono text-[10px] text-red-500 dark:text-red-400 leading-tight">
                      {message->React.string}
                    </span>
                  </Row>
                | None => React.null
                }}
                // A different card the organizer can't take, from "Use a
                // different card".
                {switch savedCardError {
                | Some(message) =>
                  <Row className="bg-white dark:bg-[#1e1f23]" inner="px-5 pb-2">
                    <span
                      className="font-mono text-[10px] text-red-500 dark:text-red-400 leading-tight">
                      {message->React.string}
                    </span>
                  </Row>
                | None => React.null
                }}
              </>
            } else if cardDeclined {
              // State: the organizer's charge was declined. The spot is kept
              // (the organizer decides otherwise), and the card form opens
              // on the RSVP so a new card supersedes the declined one.
              let currencyStr =
                event.currency->Option.map(PaymentIndicator.getCurrencySymbol)->Option.getOr("¥")
              let declinedAmount = event.price->Option.map(p => currencyStr ++ Int.toString(p))
              <>
                <Row
                  className="bg-red-50 dark:bg-red-900/20 border-b border-red-200/60 dark:border-red-800/30"
                  inner="px-5 py-2.5 flex items-center gap-2">
                  <Lucide.CreditCard
                    className="w-3 h-3 text-red-600 dark:text-red-400 flex-shrink-0"
                  />
                  <span
                    className="font-mono text-[11px] font-medium text-red-700 dark:text-red-300 leading-tight">
                    {t`Your card was declined`}
                  </span>
                </Row>
                <Row
                  className="bg-red-50/50 dark:bg-red-900/10 border-b border-red-200/40 dark:border-red-800/20"
                  inner="px-5 py-2">
                  <span
                    className="font-mono text-[10px] text-red-600 dark:text-red-400 leading-tight">
                    {switch declinedAmount {
                    | Some(amount) =>
                      t`The organizer could not charge ${amount} to your saved card. Save a different card so they can collect the fee; your spot is held meanwhile.`
                    | None =>
                      t`The organizer could not charge your saved card. Save a different card so they can collect the fee; your spot is held meanwhile.`
                    }}
                  </span>
                </Row>
                <Row
                  className="bg-white dark:bg-[#1e1f23]"
                  inner="px-5 py-3 flex items-center justify-end gap-2">
                  <button
                    disabled=charging
                    onClick={_ => onPayClick()}
                    className="px-4 py-2 text-sm font-semibold rounded-md transition-colors flex-shrink-0 bg-amber-500 text-white hover:bg-amber-600 inline-flex items-center justify-center gap-1.5 disabled:opacity-60">
                    <Lucide.CreditCard className="w-3 h-3" />
                    {if charging {
                      (ts`Loading...`)->React.string
                    } else {
                      t`Save a different card`
                    }}
                  </button>
                </Row>
                // A different card the organizer can't take either.
                {switch savedCardError {
                | Some(message) =>
                  <Row className="bg-white dark:bg-[#1e1f23]" inner="px-5 pb-2">
                    <span
                      className="font-mono text-[10px] text-red-500 dark:text-red-400 leading-tight">
                      {message->React.string}
                    </span>
                  </Row>
                | None => React.null
                }}
              </>
            } else if isUnpaid {
              // State 2: Unpaid — a card (or payment) is required to confirm
              // the spot. A player with a card on file joins with one click;
              // anyone else is sent to the Stripe form. Those players usually
              // get the form straight after joining (onJoinedNeedsCard) and
              // only land here if they dismissed it.
              let cardOnFile = savedCardFlow ? savedCard : None
              // The fee, as the card sheet names it. Its own binding: a
              // repeated `let` compiles to a `$1` name Lingui cannot use.
              let unpaidFee =
                event.currency->Option.map(PaymentIndicator.getCurrencySymbol)->Option.getOr("¥") ++
                Int.toString(event.price->Option.getOr(0))
              <>
                <Row
                  className="bg-amber-50 dark:bg-amber-900/20 border-b border-amber-200/60 dark:border-amber-800/30"
                  inner="px-5 py-2.5 flex items-center gap-2">
                  <Lucide.CreditCard
                    className="w-3 h-3 text-amber-600 dark:text-amber-400 flex-shrink-0"
                  />
                  <span
                    className="font-mono text-[11px] font-medium text-amber-700 dark:text-amber-300 leading-tight">
                    {if savedCardFlow {
                      t`A card is required to hold your spot`
                    } else {
                      t`Payment required to confirm your spot`
                    }}
                  </span>
                </Row>
                // The same explanation the card sheet gives, for a player who
                // dismissed it: the fee, and that nothing is charged yet.
                {savedCardFlow
                  ? <Row
                      className="bg-amber-50/50 dark:bg-amber-900/10 border-b border-amber-200/40 dark:border-amber-800/20"
                      inner="px-5 py-2">
                      <span
                        className="font-mono text-[10px] text-amber-600 dark:text-amber-400 leading-tight">
                        {switch (cardOnFile, refusedCard) {
                        | (Some(card), _) =>
                          let cardLabel =
                            card.brand->String.toUpperCase ++ " •••• " ++ card.last4

                          (
                            ts`Card on file: ${cardLabel}. Nothing is charged now: the organizer charges ${unpaidFee} after the event.`
                          )->React.string
                        | (None, Some(refused)) =>
                          // Named apart from cardLabel above: a repeated let
                          // compiles to a `$1` name Lingui cannot use.
                          let refusedLabel =
                            refused.brand->String.toUpperCase ++ " •••• " ++ refused.last4
                          let refusedBrand = CardBrand.displayName(refused.brand)
                          (
                            ts`Your saved card (${refusedLabel}) can't be used here: this organizer can't take ${refusedBrand} cards. Save a different card to hold your spot; the organizer charges ${unpaidFee} after the event.`
                          )->React.string
                        | (None, None) =>
                          t`This event has a ${unpaidFee} fee. Saving a card does not charge it: the organizer charges the fee after the event.`
                        }}
                        {" "->React.string}
                        // The card is one way to settle the fee: a player who
                        // paid the organizer some other way is moved onto the
                        // going list by hand (RsvpOptions' Approve).
                        {t`If you have paid another way, the organizer can approve your request manually.`}
                      </span>
                    </Row>
                  : React.null}
                <Row
                  className="bg-white dark:bg-[#1e1f23]"
                  inner="px-5 py-3 flex items-center justify-between gap-2">
                  // The join is a request until a card confirms it, so
                  // backing out withdraws it rather than cancelling a spot.
                  <button
                    disabled={leaving}
                    onClick={_ => doLeave()}
                    className="font-mono text-[11px] text-gray-500 dark:text-gray-400 hover:text-red-500 dark:hover:text-red-400 transition-colors uppercase tracking-wider disabled:opacity-50 disabled:cursor-not-allowed">
                    {(leaving ? ts`Withdrawing...` : ts`Withdraw request`)->React.string}
                  </button>
                  <div className="flex items-center gap-3 flex-shrink-0">
                    {switch cardOnFile {
                    | Some(_) =>
                      <button
                        disabled={charging || usingSavedCard}
                        onClick={_ => onPayClick()}
                        className="font-mono text-[11px] text-gray-500 dark:text-gray-400 hover:text-gray-900 dark:hover:text-gray-100 transition-colors uppercase tracking-wider disabled:opacity-50 disabled:cursor-not-allowed">
                        {(charging ? ts`Loading...` : ts`Use a different card`)->React.string}
                      </button>
                    | None => React.null
                    }}
                    <button
                      disabled={charging || usingSavedCard}
                      onClick={_ =>
                        switch cardOnFile {
                        | Some(_) => onUseSavedCard()
                        | None => onPayClick()
                        }}
                      className="px-4 py-2 text-sm font-semibold rounded-md transition-colors flex-shrink-0 bg-amber-500 text-white hover:bg-amber-600 inline-flex items-center justify-center gap-1.5 disabled:opacity-60">
                      <Lucide.CreditCard className="w-3 h-3" />
                      {if usingSavedCard {
                        (ts`Joining...`)->React.string
                      } else if cardOnFile->Option.isSome {
                        t`Join with saved card`
                      } else if charging {
                        (ts`Loading...`)->React.string
                      } else if savedCardFlow && refusedCard->Option.isSome {
                        t`Save a different card`
                      } else if savedCardFlow {
                        t`Save card`
                      } else {
                        let currencyStr =
                          event.currency
                          ->Option.map(PaymentIndicator.getCurrencySymbol)
                          ->Option.getOr("¥")
                        let payAmount =
                          event.price
                          ->Option.map(p => currencyStr ++ Int.toString(p))
                          ->Option.getOr("")
                        (ts`Pay ${payAmount}`)->React.string
                      }}
                    </button>
                  </div>
                </Row>
                {switch savedCardError {
                | Some(message) =>
                  <Row className="bg-white dark:bg-[#1e1f23]" inner="px-5 pb-2">
                    <span
                      className="font-mono text-[10px] text-red-500 dark:text-red-400 leading-tight">
                      {message->React.string}
                    </span>
                  </Row>
                | None => React.null
                }}
              </>
            } else if isPending {
              // State: Pending admin approval
              <Row inner="px-5 py-3 flex items-center justify-between">
                <div className="flex items-center gap-2 min-w-0">
                  <div
                    className="w-5 h-5 rounded-full flex items-center justify-center flex-shrink-0 bg-orange-100 dark:bg-orange-900/30 border border-orange-400 dark:border-orange-500 border-dashed">
                    <svg width="10" height="10" viewBox="0 0 14 14" fill="none">
                      <path d="M7 4V7.5" stroke="#ea580c" strokeWidth="1.5" strokeLinecap="round" />
                      <circle cx="7" cy="10" r="0.75" fill="#ea580c" />
                    </svg>
                  </div>
                  <div className="font-mono text-xs min-w-0">
                    <span
                      className="font-semibold uppercase tracking-wider text-orange-600 dark:text-orange-400">
                      {(ts`Pending approval`)->React.string}
                    </span>
                    <span
                      className="block text-[10px] text-gray-500 dark:text-gray-400 normal-case tracking-normal truncate">
                      {(ts`Your request is waiting for the organizer's approval`)->React.string}
                    </span>
                  </div>
                </div>
                <button
                  className="px-4 py-2 text-sm font-medium rounded-md transition-colors border flex-shrink-0 text-gray-700 dark:text-gray-300 bg-white dark:bg-transparent border-gray-200 dark:border-[#3a3b40] hover:bg-red-50 dark:hover:bg-red-900/20 hover:border-red-200 dark:hover:border-red-800/40 hover:text-red-600 dark:hover:text-red-400"
                  disabled={leaving}
                  onClick={_ => doLeave()}>
                  {(leaving ? ts`Withdrawing...` : ts`Withdraw request`)->React.string}
                </button>
              </Row>
            } else if isJoined {
              // State 3: Joined or Waitlisted — show cancellation notice + leave button
              <>
                {cancelDeadlineDate->Option.isSome && !isWaitlisted
                  ? <Row
                      className="bg-amber-50 dark:bg-amber-900/20 border-b border-amber-200/60 dark:border-amber-800/30"
                      inner="px-5 py-2.5 flex items-center gap-2">
                      <Lucide.AlertCircle
                        className="w-3 h-3 text-amber-600 dark:text-amber-400 flex-shrink-0"
                      />
                      <span
                        className="font-mono text-[11px] font-medium text-amber-700 dark:text-amber-300">
                        {switch cancelMinutesLeft->Option.filter(m => m > 0.) {
                        | Some(mins) =>
                          <>
                            {(ts`Cancellation deadline`)->React.string}
                            {": "->React.string}
                            <ReactIntl.FormattedRelativeTime
                              value={mins} unit=#minute updateIntervalInSeconds=1.
                            />
                          </>
                        | None =>
                          switch graceMinutesLeft {
                          | Some(mins) => {
                              let minutes = Float.toInt(mins)->Int.toString
                              (
                                ts`Cancellation deadline passed. You joined just now, so you can still leave for ${minutes} min.`
                              )->React.string
                            }
                          | None =>
                            (
                              ts`Cancellation deadline passed. Contact the organizer on this page to cancel.`
                            )->React.string
                          }
                        }}
                      </span>
                    </Row>
                  : React.null}
                <Row inner="px-5 py-3 flex items-center justify-between">
                  <div className="flex items-center gap-2 min-w-0">
                    <div
                      className={Util.cx([
                        "w-5 h-5 rounded-full flex items-center justify-center flex-shrink-0",
                        isWaitlisted
                          ? "bg-amber-100 dark:bg-amber-900/30 border border-amber-400 dark:border-amber-500"
                          : "bg-[#bdf25d]/20 border border-[#bdf25d]",
                      ])}>
                      {isWaitlisted
                        ? <svg width="10" height="10" viewBox="0 0 14 14" fill="none">
                            <circle cx="7" cy="7" r="5" stroke="#d97706" strokeWidth="1.5" />
                            <path
                              d="M7 4.5V7.5L9 9"
                              stroke="#d97706"
                              strokeWidth="1.5"
                              strokeLinecap="round"
                              strokeLinejoin="round"
                            />
                          </svg>
                        : <svg width="10" height="10" viewBox="0 0 14 14" fill="none">
                            <path
                              d="M3 7.5L5.5 10L11 4"
                              stroke="#65a30d"
                              strokeWidth="2"
                              strokeLinecap="round"
                              strokeLinejoin="round"
                            />
                          </svg>}
                    </div>
                    <div className="font-mono text-xs truncate">
                      <span
                        className={Util.cx([
                          "font-semibold uppercase tracking-wider",
                          isWaitlisted
                            ? "text-amber-600 dark:text-amber-400"
                            : "text-gray-900 dark:text-gray-100",
                        ])}>
                        {(isWaitlisted ? ts`On waitlist` : ts`You're in`)->React.string}
                      </span>
                      {switch (isWaitlisted, waitlistPosition) {
                      | (true, None) => React.null
                      | (true, Some(pos)) =>
                        // "#" goes in the value: Lingui reads a message
                        // fragment that is only "#" as a plural octothorpe.
                        let position = "#" ++ Int.toString(pos)
                        <span className="text-gray-400 dark:text-gray-500">
                          {(" \u00B7 " ++ ts`${position} in queue`)->React.string}
                        </span>
                      | (false, _) =>
                        <span className="text-gray-400 dark:text-gray-500">
                          {(" \u00B7 " ++
                          Int.toString(confirmedCount) ++ (
                            maxRsvps > 0 ? "/" ++ Int.toString(maxRsvps) : ""
                          ))->React.string}
                        </span>
                      }}
                    </div>
                  </div>
                  <button
                    className={Util.cx([
                      "px-4 py-2 text-sm font-medium rounded-md transition-colors border flex-shrink-0",
                      leaveLocked
                        ? "text-gray-400 dark:text-gray-600 bg-gray-100 dark:bg-[#2a2b30] border-gray-200 dark:border-[#3a3b40] cursor-not-allowed"
                        : "text-gray-700 dark:text-gray-300 bg-white dark:bg-transparent border-gray-200 dark:border-[#3a3b40] hover:bg-red-50 dark:hover:bg-red-900/20 hover:border-red-200 dark:hover:border-red-800/40 hover:text-red-600 dark:hover:text-red-400",
                    ])}
                    disabled={leaving || leaveLocked}
                    onClick={_ => doLeave()}>
                    {(
                      leaving ? ts`Leaving...` : isWaitlisted ? ts`Leave waitlist` : ts`Leave event`
                    )->React.string}
                  </button>
                </Row>
              </>
            } else {
              // State 1: Unjoined — claim spot
              <>
                {cancelDeadlineDate->Option.isSome
                  ? <Row
                      className="bg-amber-50 dark:bg-amber-900/20 border-b border-amber-200/60 dark:border-amber-800/30"
                      inner="px-5 py-2.5 flex items-center gap-2">
                      <Lucide.AlertCircle
                        className="w-3 h-3 text-amber-600 dark:text-amber-400 flex-shrink-0"
                      />
                      <span
                        className="font-mono text-[11px] font-medium text-amber-700 dark:text-amber-300">
                        {switch cancelMinutesLeft->Option.filter(m => m > 0.) {
                        | Some(mins) =>
                          <>
                            {(ts`Cancellation deadline`)->React.string}
                            {": "->React.string}
                            <ReactIntl.FormattedRelativeTime
                              value={mins} unit=#minute updateIntervalInSeconds=1.
                            />
                          </>
                        | None => (ts`Cancellation deadline passed.`)->React.string
                        }}
                      </span>
                    </Row>
                  : React.null}
                <Row inner="px-5 py-3 flex items-center justify-between">
                  <div
                    className="font-mono text-xs font-medium text-gray-600 dark:text-gray-400 uppercase tracking-wider flex items-center gap-1">
                    {event.startDate
                    ->Option.map(sd =>
                      <ReactIntl.FormattedDate
                        weekday=#short
                        day=#"2-digit"
                        month=#short
                        value={sd->Util.Datetime.toDate}
                        timeZone=tz
                      />
                    )
                    ->Option.getOr(React.null)}
                    {" "->React.string}
                    {event.startDate
                    ->Option.map(sd =>
                      <ReactIntl.FormattedTime value={sd->Util.Datetime.toDate} timeZone=tz />
                    )
                    ->Option.getOr(React.null)}
                    <span className="text-gray-400 dark:text-gray-500 font-normal normal-case">
                      {(" \u00B7 " ++
                      Int.toString(confirmedCount) ++ (
                        maxRsvps > 0 ? "/" ++ Int.toString(maxRsvps) : ""
                      ))->React.string}
                    </span>
                  </div>
                  <div className="flex items-center gap-2.5">
                  {isInvited
                    ? <button
                        className="px-4 py-2 text-sm font-semibold rounded-md transition-colors border bg-white dark:bg-transparent border-gray-200 dark:border-[#3a3b40] text-gray-700 dark:text-gray-300 hover:bg-gray-50 dark:hover:bg-[#2a2b30]"
                        disabled={joining}
                        onClick={_ => setShowDecline(_ => true)}>
                        {(ts`Decline`)->React.string}
                      </button>
                    : React.null}
                  <button
                    className={Util.cx([
                      "px-4 py-2 text-sm font-semibold rounded-md transition-colors border",
                      isFull
                        ? "bg-white dark:bg-transparent border-gray-200 dark:border-[#3a3b40] text-gray-700 dark:text-gray-300 hover:bg-gray-50 dark:hover:bg-[#2a2b30]"
                        : "bg-[#bdf25d] text-black hover:bg-[#aee050] border-transparent",
                    ])}
                    disabled={joining}
                    onClick={_ => doJoin()}>
                    {(
                      isFull
                        ? ts`Join waitlist (#${Int.toString(waitlistCount + 1)})`
                        : isPaidEvent
                        ? {
                          let currencyStr =
                            event.currency
                            ->Option.map(PaymentIndicator.getCurrencySymbol)
                            ->Option.getOr("¥")
                          ts`Claim spot · ${event.price
                          ->Option.map(p => currencyStr ++ Int.toString(p))
                          ->Option.getOr("")}`
                        }
                        : ts`Claim spot`
                    )->React.string}
                  </button>
                  </div>
                </Row>
              </>
            }}
          </div>
          {profileGate.modal}
          {isInvited
            ? <DeclineInviteDialog
                eventId=event.id
                connections=[
                  RescriptRelay.ConnectionHandler.getConnectionID(
                    event.__id,
                    "PkRSVPSection_event_rsvps",
                    (),
                  ),
                ]
                isOpen=showDecline
                setIsOpen=setShowDecline
              />
            : React.null}
          {switch duprQuery {
          | Some(query) =>
            <DuprJoinGate
                isOpen={duprGate->Option.isSome}
                reason=?duprGate
                onClose={() => setDuprGate(_ => None)}
                query
                onLinked={() => {
                  setDuprGate(_ => None)
                  // Linked just now, or asking DUPR afresh: the join the
                  // player asked for goes ahead, and a refusal opens the gate
                  // again with its reason.
                  profileGate.require(submitJoin)
                }}
              />
          | None => React.null
          }}
          <ConfirmDialog
            title={t`Leave event`}
            description={t`There are players on the waitlist. If you leave, your spot will be given to the next person. Are you sure?`}
            setIsOpen={setShowLeaveConfirm}
            isOpen={showLeaveConfirm}
            onConfirmed={_ => performLeave()}
          />
        </>
      }
    }
  | (None, None) =>
    switch event.shadow {
    | Some(true) => externalFooter
    | _ =>
      <Row
        className={Util.cx([
          "sticky bottom-0 overflow-hidden bg-white dark:bg-[#1e1f23] border-t border-gray-200 dark:border-[#2a2b30] flex-shrink-0",
          fullWidth ? "" : "rounded-t-xl",
        ])}
        inner="px-5 py-3 flex items-center justify-between">
        <div
          className="font-mono text-xs font-medium text-gray-600 dark:text-gray-400 uppercase tracking-wider flex items-center gap-1">
          {event.startDate
          ->Option.map(sd =>
            <ReactIntl.FormattedDate
              weekday=#short
              day=#"2-digit"
              month=#short
              value={sd->Util.Datetime.toDate}
              timeZone=tz
            />
          )
          ->Option.getOr(React.null)}
          {" "->React.string}
          {event.startDate
          ->Option.map(sd =>
            <ReactIntl.FormattedTime value={sd->Util.Datetime.toDate} timeZone=tz />
          )
          ->Option.getOr(React.null)}
          <span className="text-gray-400 dark:text-gray-500 font-normal normal-case">
            {(" \u00B7 " ++
            Int.toString(confirmedCount) ++ (maxRsvps > 0 ? "/" ++ Int.toString(maxRsvps) : ""))
              ->React.string}
          </span>
        </div>
        <div className="flex items-center gap-2.5">
          <Router.Link
            to={"/oauth-login?return=" ++ pathname}
            className={Util.cx([
              "px-4 py-2 text-sm font-semibold rounded-md transition-colors border",
              isFull
                ? "bg-white dark:bg-transparent border-gray-200 dark:border-[#3a3b40] text-gray-700 dark:text-gray-300 hover:bg-gray-50 dark:hover:bg-[#2a2b30]"
                : "bg-[#bdf25d] text-black hover:bg-[#aee050] border-transparent",
            ])}>
            {(isFull ? ts`Join waitlist` : ts`Claim spot`)->React.string}
          </Router.Link>
        </div>
      </Row>
    }
  | _ => React.null
  }
}
