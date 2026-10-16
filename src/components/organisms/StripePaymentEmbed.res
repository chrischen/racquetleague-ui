%%raw("import { t } from '@lingui/macro'")

// Bindings for @stripe/stripe-js and @stripe/react-stripe-js, limited to what
// the embedded checkout form needs.
module Stripe = {
  type t
  type elements
  type intent = {id: string}
  type error = {message?: string}
  type confirmResult = {error?: error, setupIntent?: intent, paymentIntent?: intent}
  type confirmParams = {elements: elements, redirect: string}
  type loadOptions = {stripeAccount: string}

  // Resolves to null when Stripe.js fails to load. Elements accepts the
  // promise directly.
  @module("@stripe/stripe-js")
  external load: (string, ~options: loadOptions=?) => promise<Js.Nullable.t<t>> = "loadStripe"

  @send external confirmSetup: (t, confirmParams) => promise<confirmResult> = "confirmSetup"
  @send external confirmPayment: (t, confirmParams) => promise<confirmResult> = "confirmPayment"
  // Confirm an intent that already carries its card (no Elements): Stripe.js
  // opens the issuer's 3-D Secure step in a modal and resolves once the
  // intent has succeeded or the player gave up.
  @send external confirmCardPayment: (t, string) => promise<confirmResult> = "confirmCardPayment"
  @send external confirmCardSetup: (t, string) => promise<confirmResult> = "confirmCardSetup"

  // Null until Stripe.js has loaded inside <Elements>.
  @module("@stripe/react-stripe-js")
  external useStripe: unit => Js.Nullable.t<t> = "useStripe"
  @module("@stripe/react-stripe-js")
  external useElements: unit => Js.Nullable.t<elements> = "useElements"

  type appearanceVariables = {colorPrimary: string}
  type appearance = {theme: string, variables: appearanceVariables}
  type elementsOptions = {clientSecret: string, locale: string, appearance: appearance}

  module Elements = {
    @module("@stripe/react-stripe-js") @react.component
    external make: (
      ~stripe: promise<Js.Nullable.t<t>>,
      ~options: elementsOptions,
      ~children: React.element,
    ) => React.element = "Elements"
  }

  // The Payment Element fails to load on a bad or expired client secret.
  type loadErrorEvent = {elementType: string, error: error}

  module PaymentElement = {
    @module("@stripe/react-stripe-js") @react.component
    external make: (~onLoadError: loadErrorEvent => unit=?) => React.element = "PaymentElement"
  }
}

@val external publishableKey: string = "import.meta.env.VITE_STRIPE_PUBLISHABLE_KEY"

// Setup saves the card for the organizer to charge after the event
// (SetupIntent, confirmSetup); Payment charges it now (PaymentIntent,
// confirmPayment). onSuccess receives the id of whichever intent was confirmed.
type mode = Setup | Payment

// Why the card form opened, for its heading and note: the player is claiming
// a spot on a priced event, which needs a card on file; or they already hold
// the spot and are putting a different card on file (after a decline, or
// while the issuer waits on them).
type purpose = ClaimSpot | ReplaceCard

module CheckoutForm = {
  @react.component
  let make = (
    ~mode: mode,
    ~onSuccess: string => unit,
    ~onClose: unit => unit,
    // Stripe.js itself never loaded (blocked or offline).
    ~stripeUnavailable: bool=false,
  ) => {
    let stripe = Stripe.useStripe()->Js.Nullable.toOption
    let elements = Stripe.useElements()->Js.Nullable.toOption
    let (error, setError) = React.useState(() => None)
    let (processing, setProcessing) = React.useState(() => false)
    // The card fields failed to load, so there is nothing to submit.
    let (loadFailed, setLoadFailed) = React.useState(() => false)

    let handleSubmit = async (e: ReactEvent.Form.t) => {
      ReactEvent.Form.preventDefault(e)
      switch (stripe, elements) {
      | (Some(stripe), Some(elements)) =>
        setProcessing(_ => true)
        setError(_ => None)
        let params: Stripe.confirmParams = {elements, redirect: "if_required"}
        let result = switch mode {
        | Setup => await stripe->Stripe.confirmSetup(params)
        | Payment => await stripe->Stripe.confirmPayment(params)
        }
        switch result.error {
        | Some(error) =>
          let message = switch error.message {
          | Some(message) => message->React.string
          | None =>
            switch mode {
            | Setup => Lingui.Util.t`Could not save your card`
            | Payment => Lingui.Util.t`Payment failed`
            }
          }
          setError(_ => Some(message))
          setProcessing(_ => false)
        | None =>
          switch (result.setupIntent, result.paymentIntent) {
          | (Some({id}), _) | (_, Some({id})) => onSuccess(id)
          | (None, None) => setProcessing(_ => false)
          }
        }
      | _ => ()
      }
    }

    <form onSubmit={e => handleSubmit(e)->ignore} className="space-y-4">
      <Stripe.PaymentElement onLoadError={_ => setLoadFailed(_ => true)} />
      {switch error {
      | Some(error) => <p className="mt-2 text-sm text-red-500 dark:text-red-400"> {error} </p>
      | None => React.null
      }}
      {if stripeUnavailable {
        <p role="alert" className="mt-2 text-sm text-red-500 dark:text-red-400">
          {Lingui.Util.t`The card form could not be loaded. Check your connection or turn off any content blocker, then try again.`}
        </p>
      } else if loadFailed {
        <p role="alert" className="mt-2 text-sm text-red-500 dark:text-red-400">
          {Lingui.Util.t`The card form could not be loaded. Close this and try again.`}
        </p>
      } else {
        React.null
      }}
      <div className="flex gap-3 justify-end pt-2">
        <button
          type_="button"
          onClick={_ => onClose()}
          disabled=processing
          className="px-4 py-2 text-sm font-medium text-gray-600 dark:text-gray-400 hover:text-gray-900 dark:hover:text-white disabled:opacity-50 transition-colors">
          {Lingui.Util.t`Cancel`}
        </button>
        <button
          type_="submit"
          disabled={stripe->Option.isNone || processing || loadFailed}
          className="px-4 py-2 text-sm font-semibold rounded-md bg-amber-500 text-white hover:bg-amber-600 disabled:opacity-60 inline-flex items-center gap-1.5 transition-colors">
          {if processing {
            Lingui.Util.t`Processing…`
          } else {
            switch mode {
            | Setup => Lingui.Util.t`Save card`
            | Payment => Lingui.Util.t`Pay now`
            }
          }}
        </button>
      </div>
    </form>
  }
}

@react.component
let make = (
  ~clientSecret: string,
  // The connected account the intent lives on. Absent for a card setup: cards
  // are saved on the platform account and cloned to organizers when charged.
  ~stripeAccountId: option<string>=?,
  ~mode: mode,
  ~purpose: purpose=ClaimSpot,
  // The fee the organizer will charge later, formatted (e.g. "¥1,000"). The
  // sheet only opens on a priced event, so there always is one. Shown in
  // setup mode.
  ~amountLabel: string,
  // Which brands this organizer can't take, when there are any ("This
  // organizer can't take JCB, Diners Club, or Discover cards."): such a card
  // would be refused once saved.
  ~brandNote: option<string>=?,
  ~onSuccess: string => unit,
  ~onClose: unit => unit,
) => {
  let {i18n: {locale}} = Lingui.useLingui()
  let isDark = DarkMode.use()
  let stripePromise = React.useMemo1(
    () =>
      Stripe.load(
        publishableKey,
        ~options=?stripeAccountId->Option.map(stripeAccount => {
          Stripe.stripeAccount: stripeAccount,
        }),
      )
      // Stripe.js failed to load: <Elements> takes null for "no Stripe".
      ->Promise.catch(_ => Promise.resolve(Js.Nullable.null)),
    [stripeAccountId],
  )
  let (stripeUnavailable, setStripeUnavailable) = React.useState(() => false)
  React.useEffect1(() => {
    let active = ref(true)
    stripePromise
    ->Promise.thenResolve(stripe =>
      if active.contents {
        setStripeUnavailable(_ => stripe->Js.Nullable.isNullable)
      }
    )
    ->ignore
    Some(() => active := false)
  }, [stripePromise])

  <div
    className="fixed inset-0 z-50 flex items-end sm:items-center justify-center bg-black/60 sm:p-4"
    onClick={e => {
      if ReactEvent.Mouse.target(e) === ReactEvent.Mouse.currentTarget(e) {
        onClose()
      }
    }}>
    <div
      className="w-full max-w-md max-h-full overflow-y-auto overscroll-contain bg-white dark:bg-[#1e1f23] rounded-t-2xl sm:rounded-2xl p-6 shadow-xl">
      <h2 className="text-base font-semibold text-gray-900 dark:text-white mb-4">
        {switch (mode, purpose) {
        | (Setup, ClaimSpot) => Lingui.Util.t`Save a card to claim your spot`
        | (Setup, ReplaceCard) => Lingui.Util.t`Save a different card`
        | (Payment, _) => Lingui.Util.t`Complete payment`
        }}
      </h2>
      {switch mode {
      | Setup =>
        // What the card is for comes first, then what happens to it: saved
        // now, charged by the organizer after the event.
        <div
          className="mb-5 rounded-lg bg-amber-50 dark:bg-amber-900/30 border border-amber-300 dark:border-amber-700 px-4 py-3 flex gap-3 items-start">
          <span className="text-amber-500 text-lg leading-none mt-0.5">
            {"💳"->React.string}
          </span>
          <div className="text-sm text-amber-800 dark:text-amber-200 leading-snug space-y-1">
            <p className="font-semibold">
              {switch purpose {
              | ClaimSpot =>
                Lingui.Util.t`This event has a ${amountLabel} fee, so a card is required to hold your spot.`
              | ReplaceCard => Lingui.Util.t`The new card replaces the one on file for this event.`
              }}
            </p>
            <p>
              {switch purpose {
              // The amount was just given; naming it again reads as a second charge.
              | ClaimSpot =>
                Lingui.Util.t`It is saved now, not charged: the organizer charges the fee after the event.`
              | ReplaceCard =>
                Lingui.Util.t`It is saved now, not charged: the organizer charges ${amountLabel} after the event.`
              }}
            </p>
            {switch brandNote {
            | Some(note) => <p className="font-semibold"> {note->React.string} </p>
            | None => React.null
            }}
          </div>
        </div>
      | Payment => React.null
      }}
      <Stripe.Elements
        stripe=stripePromise
        options={{
          clientSecret,
          locale,
          appearance: {
            theme: isDark ? "night" : "stripe",
            variables: {colorPrimary: "#a3e635"},
          },
        }}>
        <CheckoutForm mode onSuccess onClose stripeUnavailable />
      </Stripe.Elements>
    </div>
  </div>
}

// The player's side of a charge the card issuer refused off-session with
// authentication_required. No card fields: the card is known, only the
// issuer's 3-D Secure step is missing, and Stripe.js runs that itself.
// The step is a `mode`: Setup re-authenticates the card on file (a platform
// SetupIntent with the card attached), after which the server retries the
// organizer's charge; Payment confirms the one charge on the organizer's
// account, the fallback when the issuer refuses the re-authenticated card too.
module Authenticate = {
  @react.component
  let make = (
    ~step: mode,
    ~clientSecret: string,
    // The organizer's connected account, which a Payment intent lives on.
    ~stripeAccountId: option<string>=?,
    // The fee being charged, formatted; a charge always has one.
    ~amountLabel: string,
    // Receives the intent id once Stripe reports it succeeded.
    ~onSuccess: string => unit,
    // The challenge failed or was abandoned. A failed intent is spent (its
    // card is detached), so the page asks the server for the next step and
    // hands the new secret down; the error stays on screen meanwhile.
    ~onFailed: unit => unit=() => (),
    ~onClose: unit => unit,
  ) => {
    let stripePromise = React.useMemo1(
      () =>
        Stripe.load(
          publishableKey,
          ~options=?stripeAccountId->Option.map(stripeAccount => {
            Stripe.stripeAccount: stripeAccount,
          }),
        )->Promise.catch(_ => Promise.resolve(Js.Nullable.null)),
      [stripeAccountId],
    )
    let (error, setError) = React.useState(() => None)
    let (processing, setProcessing) = React.useState(() => false)

    let confirm = async () => {
      setProcessing(_ => true)
      setError(_ => None)
      switch (await stripePromise)->Js.Nullable.toOption {
      | None =>
        setError(_ => Some(
          Lingui.Util.t`Stripe could not be loaded. Check your connection or turn off any content blocker, then try again.`,
        ))
        setProcessing(_ => false)
      | Some(stripe) =>
        let result = switch step {
        | Setup => await stripe->Stripe.confirmCardSetup(clientSecret)
        | Payment => await stripe->Stripe.confirmCardPayment(clientSecret)
        }
        switch (result.error, result.setupIntent, result.paymentIntent) {
        | (Some(error), _, _) =>
          setError(_ => Some(
            switch error.message {
            | Some(message) => message->React.string
            | None => Lingui.Util.t`The payment could not be confirmed`
            },
          ))
          setProcessing(_ => false)
          onFailed()
        | (None, Some({id}), _) | (None, _, Some({id})) => onSuccess(id)
        | (None, None, None) => setProcessing(_ => false)
        }
      }
    }

    <div
      className="fixed inset-0 z-50 flex items-end sm:items-center justify-center bg-black/60 sm:p-4"
      onClick={e => {
        if ReactEvent.Mouse.target(e) === ReactEvent.Mouse.currentTarget(e) {
          onClose()
        }
      }}>
      <div
        className="w-full max-w-md max-h-full overflow-y-auto overscroll-contain bg-white dark:bg-[#1e1f23] rounded-t-2xl sm:rounded-2xl p-6 shadow-xl">
        <h2 className="text-base font-semibold text-gray-900 dark:text-white mb-4">
          {Lingui.Util.t`Confirm your payment`}
        </h2>
        <div
          className="mb-5 rounded-lg bg-amber-50 dark:bg-amber-900/30 border border-amber-300 dark:border-amber-700 px-4 py-3 flex gap-3 items-start">
          <span className="text-amber-500 text-lg leading-none mt-0.5"> {"🔐"->React.string} </span>
          <p className="text-sm text-amber-800 dark:text-amber-200 leading-snug">
            {switch step {
            | Setup =>
              Lingui.Util.t`Your bank wants to check it is really you before ${amountLabel} is charged to your saved card. Press Confirm and follow your bank's steps; your card is then charged and stays on file, verified, for your next events.`
            | Payment =>
              Lingui.Util.t`Your bank asks once more before ${amountLabel} is charged to your saved card. Press Confirm and follow your bank's steps; nothing else about your card changes.`
            }}
          </p>
        </div>
        {switch error {
        | Some(error) =>
          <p role="alert" className="mb-4 text-sm text-red-500 dark:text-red-400"> {error} </p>
        | None => React.null
        }}
        <div className="flex gap-3 justify-end pt-2">
          <button
            type_="button"
            onClick={_ => onClose()}
            disabled=processing
            className="px-4 py-2 text-sm font-medium text-gray-600 dark:text-gray-400 hover:text-gray-900 dark:hover:text-white disabled:opacity-50 transition-colors">
            {Lingui.Util.t`Not now`}
          </button>
          <button
            type_="button"
            onClick={_ => confirm()->ignore}
            disabled=processing
            className="px-4 py-2 text-sm font-semibold rounded-md bg-amber-500 text-white hover:bg-amber-600 disabled:opacity-60 inline-flex items-center gap-1.5 transition-colors">
            {if processing {
              Lingui.Util.t`Waiting for your bank…`
            } else {
              Lingui.Util.t`Confirm`
            }}
          </button>
        </div>
      </div>
    </div>
  }
}
