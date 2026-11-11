%%raw("import { t } from '@lingui/macro'")
open Lingui.Util

module EventQuery = %relay(`
  query PkEventPageQuery(
    $eventId: ID!
    $topic: String!
    $after: String
    $first: Int
    $before: String
  ) {
    ...UseProfileGate_query
    ...DuprConnectCard_query
    viewer {
      user {
        id
        lineUsername
        email
        # A DUPR event only admits players who have linked DUPR.
        dupr {
          duprId
        }
        eventRating(eventId: $eventId) {
          id
        }
        ...PkRSVPSection_user @arguments(eventId: $eventId)
      }
      # The card on file, saved once and offered as a one-click join.
      savedCard {
        brand
        last4
      }
    }
    event(id: $eventId) {
      __id
      id
      title
      startDate
      endDate
      timezone
      tags
      listed
      viewerIsAdmin
      viewerIsBanned
      deleted
      shadow
      # The venue's page for an imported session (the footer links there
      # instead of offering to join), or, for the event's participants, a
      # court booking's own page (EventBookings lists it under the title).
      externalUrl
      # Merged into another event: the page redirects there.
      mergedInto {
        id
      }
      ...EventBookings_event
      ...EventMergeNotes_event
      ...ClubNotifyButton_event
      ...EventAutoJoinToggle_event
      details
      maxRsvps
      minRating
      cancelDeadline
      price
      activity {
        name
        slug
      }
      chargesEnabled
      # Card brands the organizer's account can't be charged on: a saved card
      # of one of them doesn't hold a spot, so the card form opens instead.
      blockedCardBrands
      club {
        id
        name
        slug
        exemptMembersFromPayment
        viewerMembership {
          status
        }
      }
      location {
        id
        name
        details
        address
        links
        coords {
          lat
          lng
        }
      }
      owner {
        id
        lineUsername
        picture
      }
      rsvps(first: 100) @connection(key: "PkRSVPSection_event_rsvps") {
        edges {
          node {
            id
            listType
            joinTime
            user {
              id
            }
            payment {
              id
              status
              currency
            }
          }
        }
      }
      ...PkRSVPSection_event
      # Scraped court availability for the venue, rendered only for owners and
      # club admins. Deliberately NOT @defer'd: the deferred payload leaves a
      # window where the fragment reads back partially populated (schema-non-null
      # fields arriving as undefined), and this resolves to a cheap keyed lookup
      # anyway. Gate the cost in the resolver, not with @defer.
      ...EventLocationAvailability_event
    }
    ...PkEventMessages_query @arguments(topic: $topic, after: $after, first: $first, before: $before)
  }
`)

module ChargePaymentMutation = %relay(`
  mutation PkEventPageChargePaymentMutation($rsvpId: ID!) {
    chargeRsvpPayment(rsvpId: $rsvpId) {
      clientSecret
      connectedAccountId
      errors { message }
    }
  }
`)

// Saved-card flow: the player puts a card on file once (a Stripe SetupIntent
// on the platform account) and every organizer charges it after their event,
// by cloning it onto their connected account.
// The payment is selected too: when Stripe already completed a setup we never
// heard about, the server records it here and answers with the saved payment
// and no client secret.
module SetupPaymentMethodMutation = %relay(`
  mutation PkEventPageSetupPaymentMethodMutation($rsvpId: ID!) {
    setupRsvpPaymentMethod(rsvpId: $rsvpId) {
      clientSecret
      connectedAccountId
      payment {
        id
        status
        chargeable
        ...PaymentIndicator_payment
      }
      errors { message }
    }
  }
`)

// One click for a player whose card is already on file: no Stripe form.
module UseSavedPaymentMethodMutation = %relay(`
  mutation PkEventPageUseSavedPaymentMethodMutation($rsvpId: ID!) {
    useSavedPaymentMethod(rsvpId: $rsvpId) {
      rsvp {
        id
        payment {
          id
          status
          chargeable
          ...PaymentIndicator_payment
        }
        listType
      }
      errors { message }
    }
  }
`)

module ConfirmPaymentMethodMutation = %relay(`
  mutation PkEventPageConfirmPaymentMethodMutation($rsvpId: ID!, $setupIntentId: String!) {
    confirmRsvpPaymentMethod(rsvpId: $rsvpId, setupIntentId: $setupIntentId) {
      rsvp {
        id
        payment {
          id
          status
          chargeable
          ...PaymentIndicator_payment
        }
        listType
      }
      errors { message }
    }
  }
`)

// The card issuer refused the organizer's off-session charge with
// authentication_required (payment status 6): the player finishes it here.
// The server hands back a step for Stripe.js (StripePaymentEmbed.Authenticate):
// normally `setup`, a SetupIntent re-authenticating the card on file, after
// which the confirm retries the organizer's charge off-session — and comes
// back with a `payment` step, an on-session intent on the organizer's
// account, only if the issuer refuses the card again. No step means the
// charge is done.
module AuthenticatePaymentMutation = %relay(`
  mutation PkEventPageAuthenticatePaymentMutation($rsvpId: ID!) {
    authenticateRsvpPayment(rsvpId: $rsvpId) {
      step
      clientSecret
      connectedAccountId
      payment {
        id
        status
        chargeable
        ...PaymentIndicator_payment
      }
      errors { message }
    }
  }
`)

module ConfirmAuthenticationMutation = %relay(`
  mutation PkEventPageConfirmAuthenticationMutation(
    $rsvpId: ID!
    $setupIntentId: String
    $paymentIntentId: String
  ) {
    confirmRsvpPaymentAuthentication(
      rsvpId: $rsvpId
      setupIntentId: $setupIntentId
      paymentIntentId: $paymentIntentId
    ) {
      step
      clientSecret
      connectedAccountId
      payment {
        id
        status
        chargeable
        ...PaymentIndicator_payment
      }
      errors { message }
    }
  }
`)

// Immediate-charge flow (chargeRsvpPayment): pays now instead.
module ConfirmPaymentMutation = %relay(`
  mutation PkEventPageConfirmPaymentMutation($rsvpId: ID!, $paymentIntentId: String!) {
    confirmRsvpPayment(rsvpId: $rsvpId, paymentIntentId: $paymentIntentId) {
      rsvp {
        id
        payment {
          id
          status
          chargeable
          ...PaymentIndicator_payment
        }
        listType
      }
      errors { message }
    }
  }
`)

module EventCancelMutation = %relay(`
  mutation PkEventPageCancelMutation($eventId: ID!) {
    cancelEvent(eventId: $eventId) {
      event {
        id
        listed
        deleted
      }
    }
  }
`)

module EventUncancelMutation = %relay(`
  mutation PkEventPageUncancelMutation($eventId: ID!) {
    uncancelEvent(eventId: $eventId) {
      event {
        id
        listed
        deleted
      }
    }
  }
`)

// Inline edits from edit mode. `updateEvent` replaces the whole event, so the
// input comes from EventLocationAvailability.updateInput, which carries every
// current field through.
module UpdateEventMutation = %relay(`
  mutation PkEventPageUpdateEventMutation($eventId: ID!, $input: CreateEventInput!) {
    updateEvent(eventId: $eventId, input: $input) {
      # Everything edit-in-place can change, so every card refreshes.
      event {
        id
        details
        title
        tags
        maxRsvps
        minRating
      }
      errors { message }
    }
  }
`)

type loaderData = PkEventPageQuery_graphql.queryRef
@module("react-router-dom")
external useLoaderData: unit => WaitForMessages.data<loaderData> = "useLoaderData"
type pageParams = {eventId: string}
@module("react-router-dom")
external useParams: unit => pageParams = "useParams"

@val @scope(("navigator", "clipboard"))
external writeToClipboard: string => Js.Promise.t<unit> = "writeText"
@val @scope(("window", "location")) external locationHref: string = "href"

// Every block on the page is one of these cards on the grey page ground.
let cardClass = "mx-3 mt-3 rounded-xl border border-gray-200 bg-white dark:border-[#2a2b30] dark:bg-[#1e1f23]"

module EventTitleSection = {
  @react.component
  let make = (
    ~event: PkEventPageQuery_graphql.Types.response_event,
    // Sponsor strip, rendered inside the card under the title block.
    ~sponsor: React.element=React.null,
    // The page's edit mode: the title and the level can be edited in place.
    ~editable: bool=false,
    ~onTitleEdited: string => unit=_ => (),
    // The event's new level tags: ["all level"] or specific levels.
    ~onLevelEdited: array<string> => unit=_ => (),
  ) => {
    let ts = Lingui.UtilString.t
    let td = Lingui.UtilString.dynamic
    let (urlCopied, setUrlCopied) = React.useState(() => false)
    let title = event.title->Option.getOr("Event")
    let titleField = UseEditable.use(~editable, ~value=title, ~onEdited=draft => {
      let trimmed = draft->String.trim
      if trimmed != "" && trimmed != title {
        onTitleEdited(trimmed)
      }
    })
    // An event with no level tag reads as "all level", as the tag input does.
    let currentLevels = {
      let levels =
        event.tags->Option.getOr([])->Array.filter(tag => LevelTagPills.levelTags->Array.includes(tag))
      levels->Array.length == 0 ? [LevelTagPills.allLevel] : levels
    }
    let levelField = UseEditable.use(~editable, ~value=currentLevels, ~onEdited=draft =>
      if draft != currentLevels {
        onLevelEdited(draft)
      }
    )
    let levelNames =
      currentLevels
      ->Array.map(tag => tag == LevelTagPills.allLevel ? ts`All levels` : tag)
      ->Array.join(", ")
    <div className={cardClass ++ " overflow-hidden"}>
      <div className="px-4 py-4">
        /* Hosting club */
        {event.club
        ->Option.flatMap(club =>
          club.slug->Option.map(slug => {
            let name = club.name->Option.getOr(slug)
            <Router.Link
              to={"/clubs/" ++ slug}
              className="mb-3 flex w-full items-center gap-2.5 rounded-md border-b border-gray-100 pb-3 text-left focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:border-[#2a2b30]">
              <span
                className="flex h-9 w-9 flex-shrink-0 items-center justify-center rounded-md bg-[#bdf25d] text-xs font-bold text-black shadow-sm"
                ariaHidden=true>
                {PkEventMessages.makeInitials(name)->React.string}
              </span>
              <span className="min-w-0 flex-1">
                <span
                  className="block font-mono text-[8px] uppercase tracking-wider text-gray-400 dark:text-gray-500">
                  {t`Hosted by`}
                </span>
                <span
                  className="block truncate text-sm font-semibold text-gray-900 dark:text-gray-100">
                  {name->React.string}
                </span>
              </span>
              <Lucide.ChevronRight
                size=14 className="flex-shrink-0 text-gray-400" \"aria-hidden"="true"
              />
            </Router.Link>
          })
        )
        ->Option.getOr(React.null)}
        {event.deleted
        ->Option.map(_ =>
          <span
            className="inline-flex mb-2 items-center px-2 py-0.5 rounded text-xs font-mono bg-red-100 text-red-700 dark:bg-red-900/30 dark:text-red-400">
            {(ts`CANCELED`)->React.string}
          </span>
        )
        ->Option.getOr(React.null)}
        /* Activity pill, linking to the activity's event list */
        {event.activity
        ->Option.flatMap(a =>
          a.slug->Option.map(slug =>
            <div className="mb-1 flex items-center gap-2">
              <Router.Link
                to={"/e/" ++ slug}
                className="inline-flex items-center gap-1.5 px-2 py-0.5 rounded-md bg-green-50 dark:bg-green-900/20 border border-green-200 dark:border-green-800/40 text-[10px] font-semibold text-green-700 dark:text-green-400 uppercase tracking-wider hover:bg-green-100 dark:hover:bg-green-900/30 transition-colors">
                <span className="w-1.5 h-1.5 rounded-full bg-green-500 dark:bg-green-400" />
                {td(a.name->Option.getOr(slug))->React.string}
              </Router.Link>
            </div>
          )
        )
        ->Option.getOr(React.null)}
        <div className="flex items-start justify-between gap-3">
          <div className="flex-1 min-w-0">
            <EditableInline
              className="w-full"
              state=titleField.state
              editLabel={ts`Edit event title`}
              saveLabel={t`Save title`}
              onStartEditing=titleField.startEditing
              onCancel=titleField.cancel
              onCommit=titleField.commit
              display={<h1
                className={Util.cx([
                  "text-lg font-semibold leading-tight",
                  event.deleted->Option.isSome
                    ? "line-through text-gray-400 dark:text-gray-500"
                    : "text-gray-900 dark:text-gray-100",
                ])}>
                {title->React.string}
              </h1>}
              editor={<>
                <label className="sr-only" htmlFor="event-title-input"> {t`Event title`} </label>
                <input
                  id="event-title-input"
                  autoFocus=true
                  value=titleField.draft
                  maxLength=200
                  onChange={e => {
                    let next: string = ReactEvent.Form.target(e)["value"]
                    titleField.setDraft(_ => next)
                  }}
                  // One line: Enter saves.
                  onKeyDown={e =>
                    if ReactEvent.Keyboard.key(e) == "Enter" {
                      ReactEvent.Keyboard.preventDefault(e)
                      titleField.commit()
                    } else {
                      titleField.onKeyDown(e)
                    }}
                  className="w-full rounded-lg border border-gray-200 bg-white px-3 py-2 text-lg font-semibold leading-tight text-gray-900 outline-none transition-colors focus:border-[#94c93a] focus:ring-2 focus:ring-[#bdf25d]/40 dark:border-[#3a3b40] dark:bg-[#222326] dark:text-gray-100"
                />
              </>}>
              <span
                className="block text-lg font-semibold leading-tight text-gray-900 dark:text-gray-100">
                {title->React.string}
              </span>
            </EditableInline>
          </div>
          <button
            onClick={_ => {
              writeToClipboard(locationHref)->ignore
              setUrlCopied(_ => true)
              let _ = Js.Global.setTimeout(() => setUrlCopied(_ => false), 2000)
            }}
            className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-md text-xs font-semibold bg-[#bdf25d] hover:bg-[#aee050] text-black border border-[#a3d949] shadow-sm transition-colors flex-shrink-0">
            <Lucide.Share size=13 strokeWidth={2.5} />
            {(urlCopied ? ts`Copied!` : ts`Share`)->React.string}
          </button>
        </div>
        <p className="mt-1 font-mono text-xs text-gray-600 dark:text-gray-300">
          {event.price
          ->Option.map(p =>
            if p == 0 {
              ts`Free`
            } else {
              Int.toString(p) ++ "円"
            }
          )
          ->Option.getOr("???円")
          ->React.string}
        </p>
        <ResponsiveTooltip.Provider>
          <div className="mt-2 flex flex-wrap items-center gap-1.5">
            {event.listed == Some(false) ? <EventTag tag="unlisted" /> : React.null}
            {event.tags->Option.getOr([])->Array.some(t => t->String.toLowerCase == "comp")
              ? <EventTag tag="comp" />
              : React.null}
            {event.tags
            ->Option.getOr([])
            ->Array.filter(t => t->String.toLowerCase != "comp")
            ->Array.mapWithIndex((tag, i) => <EventTag key={Int.toString(i)} tag />)
            ->React.array}
          </div>
        </ResponsiveTooltip.Provider>
        // The level, editable on its own line while edit mode is on: the tag
        // row above is interactive (tooltips), so it can't be the button.
        <EditableInline
          className="mt-3 w-full"
          state=levelField.state
          editLabel={ts`Edit level`}
          saveLabel={t`Save level`}
          onStartEditing=levelField.startEditing
          onCancel=levelField.cancel
          onCommit=levelField.commit
          display=React.null
          editor={<LevelTagPills
            selected=levelField.draft
            onChange={next => levelField.setDraft(_ => next)}
            legend={t`Level`}
          />}>
          <span className="block font-mono text-[11px] text-gray-600 dark:text-gray-300">
            {(ts`Level: ${levelNames}`)->React.string}
          </span>
        </EditableInline>
        /* Events merged into this one, or the one this was merged into. */
        <EventMergeNotes event=event.fragmentRefs />
      </div>
      sponsor
    </div>
  }
}

module EventLocationSection = {
  @react.component
  let make = (
    ~loc: PkEventPageQuery_graphql.Types.response_event_location,
    // Whether a court at the venue covers the event window. None when the
    // viewer can't see availability (it's an organizer tool), which hides the
    // court badge rather than showing a false "not available".
    ~courtStatus: option<bool>,
    // Court availability for this venue, already gated by the caller.
    ~availability: React.element=React.null,
    // The court bookings the event was made from (EventBookings): a line for
    // the header, and the block the open section starts with.
    ~bookingsSummary: React.element=React.null,
    ~bookings: React.element=React.null,
  ) => {
    let ts = Lingui.UtilString.t
    let (expanded, setExpanded) = React.useState(() => false)
    let (showFullDetails, setShowFullDetails) = React.useState(() => false)
    let name = loc.name->Option.getOr("?")
    let courtLabel = switch courtStatus {
    | Some(true) => (ts`Courts available`) ++ ". "
    | Some(false) => (ts`No courts available`) ++ ". "
    | None => ""
    }
    let toggleLabel = expanded ? ts`Hide location details` : ts`Show location details`
    <div className={cardClass ++ " overflow-hidden"}>
      <button
        type_="button"
        onClick={_ => setExpanded(v => !v)}
        ariaExpanded=expanded
        ariaLabel={name ++ ". " ++ courtLabel ++ toggleLabel}
        className="flex w-full items-center justify-between gap-3 px-4 py-3.5 text-left transition-colors hover:bg-gray-50 focus:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-[#94c93a] dark:hover:bg-[#242529]">
        <span className="min-w-0">
          <span className="block text-xs font-medium text-gray-500 dark:text-gray-400">
            {t`Location`}
          </span>
          <span className="block truncate text-sm font-semibold text-gray-900 dark:text-gray-100">
            {name->React.string}
          </span>
          bookingsSummary
        </span>
        <span className="flex flex-shrink-0 items-center gap-2">
          {switch courtStatus {
          | Some(available) =>
            let tone = available
              ? "text-emerald-600 dark:text-emerald-400"
              : "text-red-500 dark:text-red-400"
            <>
              <IsometricPickleballCourtIcon className={"h-7 w-8 " ++ tone} />
              <span className={"inline-flex items-center gap-1 " ++ tone} ariaHidden=true>
                {available ? <Lucide.CheckCircle2 size=15 /> : <Lucide.XCircle size=15 />}
              </span>
            </>
          | None => React.null
          }}
          <Lucide.ChevronRight
            size=15
            className={"text-gray-400 transition-transform duration-200 " ++ (
              expanded ? "rotate-90" : ""
            )}
            \"aria-hidden"="true"
          />
        </span>
      </button>
      {expanded
        ? <div className="border-t border-gray-200 px-4 pb-4 pt-3 dark:border-[#2a2b30]">
            bookings
            {loc.details
            ->Option.map(d => {
              let limit = 100
              let isTruncatable = String.length(d) > limit
              let displayText =
                !showFullDetails && isTruncatable ? String.slice(d, ~start=0, ~end=limit) : d
              <p className="font-mono text-xs text-gray-500 dark:text-gray-400">
                {displayText->React.string}
                {isTruncatable
                  ? <button
                      type_="button"
                      onClick={_ => setShowFullDetails(v => !v)}
                      className="ml-1 text-blue-500 hover:underline font-mono text-xs">
                      {(showFullDetails ? ts`less` : ts`...more`)->React.string}
                    </button>
                  : React.null}
              </p>
            })
            ->Option.getOr(React.null)}
            {loc.address
            ->Option.map(addr => {
              let defaultLink = loc.links->Option.flatMap(links => links->Array.get(0))
              let mapsUrl =
                defaultLink
                ->Option.orElse(
                  loc.coords->Option.map(c =>
                    `https://maps.google.com/?q=${Float.toString(c.lat)},${Float.toString(c.lng)}`
                  ),
                )
                ->Option.getOr(`https://maps.google.com/?q=${addr}`)
              <a
                href=mapsUrl
                target="_blank"
                rel="noopener noreferrer"
                className="mt-0.5 block font-mono text-xs text-gray-500 dark:text-gray-400 hover:underline">
                {addr->React.string}
              </a>
            })
            ->Option.getOr(React.null)}
            <Router.Link
              to={`/locations/${loc.id}`}
              className="mt-1.5 inline-flex items-center gap-1 font-mono text-xs font-semibold text-[#5f8618] underline-offset-2 hover:underline dark:text-[#bdf25d]">
              {t`View all events at this location`}
              <Lucide.ChevronRight size=12 \"aria-hidden"="true" />
            </Router.Link>
            availability
          </div>
        : React.null}
    </div>
  }
}

// Sponsor + prize strip for competitive pickleball events, linking to the
// league rankings (RPM Playoff Draft campaign). Uses the shared sponsor logo.
// Sits inside the title card, under the title block.
module SponsorBanner = {
  @react.component
  let make = () => {
    <Router.Link
      to="/league/pickleball"
      className="flex items-center justify-between gap-3 border-t border-violet-200 bg-violet-50 px-4 py-3 transition-colors hover:bg-violet-100 dark:border-violet-700/50 dark:bg-violet-900/30 dark:hover:bg-violet-900/50">
      <div className="flex items-center gap-2 min-w-0">
        <span
          className="font-mono text-[10px] font-semibold uppercase tracking-wider text-violet-700 dark:text-violet-300 flex-shrink-0">
          {t`Presented by`}
        </span>
        <TopPlayerAwardsBanner.SponsorLogo className="h-6 w-auto max-w-[140px]" />
      </div>
      <div
        className="flex items-center gap-1.5 flex-shrink-0 px-2 py-0.5 rounded-md bg-amber-100 dark:bg-amber-900/40 border border-amber-300 dark:border-amber-700/60">
        <Lucide.Gift size=12 strokeWidth={2.25} className="text-amber-700 dark:text-amber-400" />
        <span className="font-mono text-[11px] leading-tight">
          <span className="font-bold text-amber-800 dark:text-amber-300">
            {TopPlayerAwardsBanner.prizePool->React.string}
          </span>
          <span className="text-amber-700/80 dark:text-amber-400/80">
            {" · "->React.string}
            {t`Playoff Draft`}
          </span>
        </span>
      </div>
    </Router.Link>
  }
}

// Notes card, editable in place while the page's edit mode is on.
module HostNotesSection = {
  @react.component
  let make = (~notes: string, ~editable: bool, ~onEdited: string => unit) => {
    let ts = Lingui.UtilString.t
    let field = UseEditable.use(~editable, ~value=notes, ~onEdited=draft =>
      onEdited(draft->String.trim)
    )
    let placeholder = ts`Add details participants should know before arriving`
    <EditableSection
      state=field.state
      heading={t`Notes from the host`}
      editLabel={ts`Edit notes from the host`}
      saveLabel={t`Save notes`}
      onStartEditing=field.startEditing
      onCancel=field.cancel
      onCommit=field.commit
      editor={<>
        <label className="sr-only" htmlFor="host-notes-input"> {t`Notes from the host`} </label>
        <textarea
          id="host-notes-input"
          autoFocus=true
          value=field.draft
          rows=3
          onChange={e => {
            let next: string = ReactEvent.Form.target(e)["value"]
            field.setDraft(_ => next)
          }}
          onKeyDown=field.onKeyDown
          placeholder
          className="w-full resize-none rounded-lg border border-gray-200 bg-white px-3 py-2.5 text-sm leading-relaxed text-gray-900 outline-none transition-colors placeholder:text-gray-400 focus:border-[#94c93a] focus:ring-2 focus:ring-[#bdf25d]/40 dark:border-[#3a3b40] dark:bg-[#222326] dark:text-gray-100"
        />
      </>}>
      {notes == ""
        ? <span className="block text-sm leading-relaxed text-gray-400 dark:text-gray-500">
            {placeholder->React.string}
          </span>
        : notes
          ->String.split("\n")
          ->Array.mapWithIndex((line, i) =>
            <span
              key={Int.toString(i)}
              className={"block text-sm leading-relaxed text-gray-700 dark:text-gray-300" ++ (
                i > 0 ? " mt-2" : ""
              )}>
              {line->React.string}
            </span>
          )
          ->React.array}
    </EditableSection>
  }
}

module Inner = {
  @react.component
  let make = (
    ~event: PkEventPageQuery_graphql.Types.response_event,
    ~viewer: option<PkEventPageQuery_graphql.Types.response_viewer>,
    ~queryFragmentRefs: RescriptRelay.fragmentRefs<
      [> #UseProfileGate_query | #PkEventMessages_query | #DuprConnectCard_query],
    >,
    ~onRefresh: option<unit => Js.Promise.t<unit>>=?,
    // Rendered as a route rather than inside the events drawer: the page
    // ground and the sticky footer span the full width, with the cards in a
    // centred column.
    ~asPage: bool=false,
  ) => {
    let viewerUser = viewer->Option.flatMap(v => v.user)
    let ts = Lingui.UtilString.t

    let containerRef: React.ref<Js.Nullable.t<Dom.element>> = React.useRef(Js.Nullable.null)
    let {
      pullDistance,
      isRefreshing,
      isPullRefreshing,
      triggerRefresh,
    } = PullToRefresh.usePullToRefresh(
      containerRef,
      onRefresh->Option.getOr(() => Js.Promise.resolve()),
    )

    let (mounted, setMounted) = React.useState(() => false)
    React.useEffect0(() => {
      setMounted(_ => true)
      None
    })

    let (cancelEvent, canceling) = EventCancelMutation.use()
    let (uncancelEvent, uncanceling) = EventUncancelMutation.use()
    let (chargePayment, charging) = ChargePaymentMutation.use()
    let (setupPaymentMethod, settingUp) = SetupPaymentMethodMutation.use()
    let (useSavedPaymentMethod, usingSavedCard) = UseSavedPaymentMethodMutation.use()
    // What the last one-click join could not do, shown under the footer button.
    let (savedCardError, setSavedCardError) = React.useState(() => None)
    let (confirmPaymentMethod, _confirmingMethod) = ConfirmPaymentMethodMutation.use()
    let (confirmPayment, _confirming) = ConfirmPaymentMutation.use()
    // The card form, once the server has an intent for it: (client secret,
    // connected account, RSVP id, why it opened).
    let (paymentClientSecret, setPaymentClientSecret) = React.useState(() => None)
    let (authenticatePayment, authenticating) = AuthenticatePaymentMutation.use()
    let (confirmAuthentication, confirmingAuthentication) = ConfirmAuthenticationMutation.use()
    // The intent waiting for the player's 3-D Secure step, once the server
    // has handed it out: (step, client secret, connected account, RSVP id).
    let (authenticationSecret, setAuthenticationSecret) = React.useState(() => None)
    let (authenticationError, setAuthenticationError) = React.useState(() => None)
    let (updateEvent, _updatingEvent) = UpdateEventMutation.use()
    // Edit mode: organizers toggle it from the admin row, and every section
    // built on UseEditable lights up until they're done.
    let (editModeActive, setEditModeActive) = React.useState(() => false)

    // Court availability feeds the badge on the collapsed location card as
    // well as the organizer panel inside it.
    let availabilityData = EventLocationAvailability.Fragment.use(event.fragmentRefs)
    let genericCourtName = event.location->Option.flatMap(l => l.name)->Option.getOr(ts`Courts`)
    let courtStatus = event.viewerIsAdmin
      ? EventLocationAvailability.isAvailableAtEventTime(availabilityData, ~genericCourtName)
      : None

    let canEditInPlace = event.viewerIsAdmin && event.deleted->Option.isNone
    let editable = editModeActive && canEditInPlace
    // Why the last edit in place didn't save, shown under the admin row.
    let (editError, setEditError) = React.useState((): option<string> => None)
    let saveEdit = input =>
      input->Option.forEach(input => {
        setEditError(_ => None)
        updateEvent(
          ~variables={eventId: event.id, input},
          ~onCompleted=(response, _) =>
            setEditError(_ =>
              response.updateEvent.errors
              ->Option.flatMap(errors => errors->Array.get(0))
              ->Option.map(e => e.message)
            ),
          ~onError=_ => setEditError(_ => Some(ts`The change couldn't be saved. Try again.`)),
        )->RescriptRelay.Disposable.ignore
      })
    let saveNotes = notes =>
      EventLocationAvailability.updateInput(availabilityData, ~details=notes)->saveEdit
    let saveTitle = title =>
      EventLocationAvailability.updateInput(availabilityData, ~title)->saveEdit
    // A level carries its minimum rating, as the event form derives it: none
    // for "all level", else the lowest level's. Other tags stay as they are.
    let saveLevel = levels => {
      let others =
        event.tags->Option.getOr([])->Array.filter(tag => !(LevelTagPills.levelTags->Array.includes(tag)))
      let tags = Array.concat(others, levels)
      EventLocationAvailability.updateInput(
        availabilityData,
        ~tags,
        ~minRating=EventTags.minRatingFromTags(tags),
      )->saveEdit
    }
    let saveCapacity = capacity =>
      EventLocationAvailability.updateInput(availabilityData, ~maxRsvps=capacity)->saveEdit

    let tz = event.timezone->Option.getOr("Asia/Tokyo")
    let maxRsvps = event.maxRsvps->Option.getOr(0)

    let durationStr = event.startDate->Option.flatMap(startDate =>
      event.endDate->Option.map(endDate => {
        let mins =
          endDate
          ->Util.Datetime.toDate
          ->DateFns.differenceInMinutes(startDate->Util.Datetime.toDate)
        let hours = Js.Math.floor_float(mins /. 60.)
        let minutes = mod(mins->Float.toInt, 60)
        if hours > 0. && minutes > 0 {
          Float.toString(hours) ++ "h " ++ Int.toString(minutes) ++ "m"
        } else if hours > 0. {
          Float.toString(hours) ++ "h"
        } else {
          Int.toString(minutes) ++ "m"
        }
      })
    )

    let allRsvpNodes =
      event.rsvps
      ->Option.map(r =>
        r.edges->Option.getOr([])->Array.filterMap(e => e)->Array.filterMap(e => e.node)
      )
      ->Option.getOr([])
    let confirmedPlayers =
      allRsvpNodes->Array.filter(p => p.listType == Some(0) || p.listType == None)
    let waitlistPlayers =
      maxRsvps > 0
        ? confirmedPlayers->Array.slice(~start=maxRsvps, ~end=confirmedPlayers->Array.length)
        : []
    let isFull = maxRsvps > 0 && confirmedPlayers->Array.length >= maxRsvps

    // Find the viewer's own RSVP node (for payment status). An invitation
    // they declined (listType 4) is no RSVP: only an admin is sent theirs,
    // and to them the page offers Join like anyone's.
    let viewerRsvpNode =
      viewerUser->Option.flatMap(vu =>
        allRsvpNodes->Array.find(n =>
          n.user->Option.map(u => u.id == vu.id)->Option.getOr(false) && n.listType != Some(4)
        )
      )

    // Unpaid: viewer is joined, event has a price, viewer is not in Going list, and has no payment
    let isPaidEvent = event.price->Option.map(p => p > 0)->Option.getOr(false)
    // listType 2 = invited by the host. The viewer hasn't accepted, so the
    // footer keeps the Join call-to-action (joining converts the invite).
    let isViewerInvited = switch viewerRsvpNode {
    | Some({listType: Some(2)}) => true
    | _ => false
    }
    let isJoined = viewerRsvpNode->Option.isSome && !isViewerInvited
    let isViewerWaitlisted =
      viewerRsvpNode
      ->Option.map(node => waitlistPlayers->Array.some(wp => wp.id == node.id))
      ->Option.getOr(false)
    let viewerIsInGoingList = switch viewerRsvpNode {
    | Some({listType: None | Some(0)}) => true
    | _ => false
    }
    // A hold (0), a charge (1), a card on file (5) or a charge waiting on
    // the player's authentication (6) secures the spot. A declined charge
    // (3) does not: the player is asked for a card again.
    let viewerHasPayment = switch viewerRsvpNode {
    | Some({payment: Some({status: 0 | 1 | 5 | 6})}) => true
    | _ => false
    }
    // The organizer's charge was refused by the card issuer pending the
    // player's authentication (3-D Secure); the footer asks them to finish it.
    let viewerNeedsAuthentication = switch viewerRsvpNode {
    | Some({payment: Some({status: 6})}) => true
    | _ => false
    }
    // The organizer's charge was declined. The player keeps their spot but
    // the footer asks for another card, which supersedes the declined one.
    let viewerCardDeclined = switch viewerRsvpNode {
    | Some({payment: Some({status: 3})}) => true
    | _ => false
    }
    // Whether fees are charged to a connected Stripe account: the club
    // owner's for a club event, the creator's otherwise. False = platform
    // mode (cards are kept on file only).
    let chargesEnabled = event.chargesEnabled
    let viewerIsClubMember = switch event.club->Option.flatMap(c => c.viewerMembership) {
    | Some({status: Some(Active)}) => true
    | _ => false
    }
    let clubExemptsMembers =
      event.club->Option.map(c => c.exemptMembersFromPayment)->Option.getOr(false)
    // Mirrors the server's exemption: an active member skips the saved-card
    // gate in platform mode, or when the club exempts its members; everyone
    // else saves a card.
    let viewerIsExempt = viewerIsClubMember && (!chargesEnabled || clubExemptsMembers)
    let requiresPaymentGate = !viewerIsExempt
    let isUnpaid =
      isJoined && isPaidEvent && !viewerIsInGoingList && !viewerHasPayment && requiresPaymentGate
    let viewerJoinTime = viewerRsvpNode->Option.flatMap(n => n.joinTime)
    let isViewerPending = switch viewerRsvpNode {
    | Some({listType}) => listType != None && listType != Some(0) && listType != Some(2)
    | None => false
    }
    let eventCurrency = allRsvpNodes->Array.findMap(n => n.payment->Option.map(p => p.currency))
    // The saved-card flow: the player puts a card on file and the organizer
    // charges it after the event. false would charge immediately instead
    // (chargeRsvpPayment), for payment methods that cannot be saved.
    let savedCardFlow = true
    let paymentMode = savedCardFlow ? StripePaymentEmbed.Setup : StripePaymentEmbed.Payment
    // The fee the organizer will charge, as the sticky footer formats it, for
    // the card sheet and the 3-D Secure modal. Both open only on a priced
    // event, so the fallback for a free one is never shown.
    let amountLabel = {
      let currencyStr =
        eventCurrency->Option.map(PaymentIndicator.getCurrencySymbol)->Option.getOr("¥")
      currencyStr ++ Int.toString(event.price->Option.getOr(0))
    }
    // A priced event with the payment gate on and no card on file: the card
    // form opens as soon as the join lands, rather than after a second click.
    // With a card on file the footer's unpaid state offers the one-click
    // join instead, where the player can also switch cards.
    // The card on file, if the organizer's account can take its brand; a
    // card it can't take is `refusedCard`, which the footer explains and
    // replaces through the card form instead of a one-click join.
    let savedCardOnFile = viewer->Option.flatMap(v => v.savedCard)
    let cardBrandBlocked = brand => event.blockedCardBrands->Array.includes(brand)
    let usableCard = savedCardOnFile->Option.filter(c => !cardBrandBlocked(c.brand))
    let refusedCard = savedCardOnFile->Option.filter(c => cardBrandBlocked(c.brand))
    let hasCardOnFile = savedCardFlow && usableCard->Option.isSome
    let cardRequiredOnJoin = isPaidEvent && requiresPaymentGate && !hasCardOnFile
    // The language the brand list is joined in ("JCB, Diners Club, or Discover").
    let {lang} = React.useContext(LangProvider.LocaleContext.context)
    let blockedBrandNames =
      event.blockedCardBrands->Array.map(CardBrand.displayName)->CardBrand.listNames(lang)
    // A refusal from the server (the page's list was stale, or a card typed
    // into the form is a blocked brand), in words; anything else as sent.
    let paymentErrorText = (message: string) =>
      switch CardBrand.refusedBrandOf(message) {
      | Some(brand) =>
        let refusedName = CardBrand.displayName(brand)
        ts`This organizer can't take ${refusedName} cards. Save a different card to hold your spot.`
      | None => message
      }

    // Starts the card setup (or the immediate charge) for an RSVP and opens
    // the Stripe form on its client secret. The RSVP id travels with the
    // secret so the confirm step never depends on the RSVP having reached
    // the page's query data, which it hasn't right after a join.
    let startPayment = (rsvpId: string) => {
      // A player whose charge was declined (3) or is waiting on their bank
      // (6) already holds the spot and is replacing the card; anyone else is
      // putting a card on file to claim it.
      let purpose = switch viewerRsvpNode {
      | Some({payment: Some({status: 3 | 6})}) => StripePaymentEmbed.ReplaceCard
      | _ => StripePaymentEmbed.ClaimSpot
      }
      if savedCardFlow {
        // Always on the platform account: connectedAccountId is null.
        setupPaymentMethod(~variables={rsvpId: rsvpId}, ~onCompleted=(response, _) =>
          switch response.setupRsvpPaymentMethod.clientSecret {
          | Some(secret) =>
            setPaymentClientSecret(_ => Some((
              secret,
              response.setupRsvpPaymentMethod.connectedAccountId,
              rsvpId,
              purpose,
            )))
          | None =>
            // Nothing to show: the server recorded a setup Stripe had
            // already completed (or the row was settled). The RSVP's
            // list type changed server-side, so refetch the page.
            onRefresh->Option.forEach(refresh => refresh()->ignore)
          }
        )->RescriptRelay.Disposable.ignore
      } else {
        chargePayment(~variables={rsvpId: rsvpId}, ~onCompleted=(response, _) =>
          switch response.chargeRsvpPayment.clientSecret {
          | Some(secret) =>
            setPaymentClientSecret(_ => Some((
              secret,
              response.chargeRsvpPayment.connectedAccountId,
              rsvpId,
              purpose,
            )))
          | None => ()
          }
        )->RescriptRelay.Disposable.ignore
      }
    }

    // Opens the 3-D Secure step the server handed out, if any — or moves an
    // open modal onto it. No step means the payment went through: the
    // mutation's payment selection updates the row, the footer follows and
    // the modal, if open, closes.
    let openAuthenticationStep = (
      ~rsvpId,
      ~step: option<RelaySchemaAssets_graphql.enum_AuthenticationStep>,
      ~clientSecret,
      ~connectedAccountId,
    ) =>
      switch (step, clientSecret) {
      | (Some(RelaySchemaAssets_graphql.Setup), Some(secret)) =>
        setAuthenticationSecret(_ => Some((
          StripePaymentEmbed.Setup,
          secret,
          connectedAccountId,
          rsvpId,
        )))
      | (Some(RelaySchemaAssets_graphql.Payment), Some(secret)) =>
        setAuthenticationSecret(_ => Some((
          StripePaymentEmbed.Payment,
          secret,
          connectedAccountId,
          rsvpId,
        )))
      | _ => setAuthenticationSecret(_ => None)
      }

    // Asks the server what the player must authenticate and opens it.
    let startAuthentication = (rsvpId: string) => {
      setAuthenticationError(_ => None)
      authenticatePayment(~variables={rsvpId: rsvpId}, ~onCompleted=(response, _) => {
        let r = response.authenticateRsvpPayment
        switch r.errors {
        | Some(errors) =>
          errors->Array.get(0)->Option.forEach(e => setAuthenticationError(_ => Some(e.message)))
        | None =>
          openAuthenticationStep(
            ~rsvpId,
            ~step=r.step,
            ~clientSecret=r.clientSecret,
            ~connectedAccountId=r.connectedAccountId,
          )
        }
      })->RescriptRelay.Disposable.ignore
    }

    // Joined viewers get the activity feed in the sticky footer. When the
    // footer isn't rendered (cancelled or shadow events, logged-out viewers)
    // the feed stays in the page so it's never lost.
    let footerShown =
      event.deleted->Option.isNone && viewerUser->Option.isSome && event.shadow != Some(true)
    let chatInFooter = isJoined && footerShown

    let isSponsored =
      event.activity->Option.flatMap(a => a.slug) == Some("pickleball") &&
        event.tags->Option.getOr([])->Array.some(t => t->String.toLowerCase == "comp")

    if event.viewerIsBanned->Option.getOr(false) {
      <div className="p-6 text-center text-gray-500">
        {(ts`Cannot access variable "title"`)->React.string}
      </div>
    } else {
      <div
        className="relative w-full min-h-full bg-gray-50 dark:bg-[#18191c]"
        ref={ReactDOM.Ref.domRef(containerRef)}>
        /* Top bar: date, time and refresh. Deliberately not sticky. */
        <div
          className="bg-white dark:bg-[#1e1f23] border-b border-gray-100 dark:border-[#2a2b30] flex-shrink-0">
          <div className="mx-auto w-full max-w-2xl px-5 py-3 flex items-center justify-between">
            <div
              className="font-mono text-[11px] text-gray-500 dark:text-gray-400 flex items-center gap-1">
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
              {event.endDate
              ->Option.map(ed => <>
                {" - "->React.string}
                <ReactIntl.FormattedTime value={ed->Util.Datetime.toDate} timeZone=tz />
              </>)
              ->Option.getOr(React.null)}
              {durationStr->Option.map(d => (" · " ++ d)->React.string)->Option.getOr(React.null)}
            </div>
            {onRefresh
            ->Option.map(_ =>
              <button
                onClick={_ => triggerRefresh()}
                disabled=isRefreshing
                className="text-gray-400 dark:text-gray-500 hover:text-black dark:hover:text-white transition-colors disabled:opacity-60 disabled:cursor-not-allowed"
                title={isRefreshing ? ts`Refreshing…` : ts`Refresh event details`}>
                <Lucide.RefreshCw size=13 className={isRefreshing ? "animate-spin" : ""} />
              </button>
            )
            ->Option.getOr(React.null)}
          </div>
        </div>
        <PullToRefresh.Indicator pullDistance isRefreshing={isPullRefreshing} />
        <div className="mx-auto w-full max-w-2xl pb-24">
          /* Title, with the sponsor + prize strip for competitive pickleball
           events (they feed the Top Player awards) */
          <EventTitleSection
            event
            sponsor={isSponsored ? <SponsorBanner /> : React.null}
            editable
            onTitleEdited=saveTitle
            onLevelEdited=saveLevel
          />
          /* Admin controls */
          {switch (event.viewerIsAdmin, viewerUser) {
          | (true, Some(_)) =>
            <div className={cardClass ++ " px-4 py-3"}>
              <div className="flex flex-row flex-wrap gap-2">
                <Button.Button
                  href={"/events/update/" ++
                  event.id ++
                  "/" ++
                  event.location->Option.map(l => l.id)->Option.getOr("")}>
                  {t`edit event`}
                </Button.Button>
                {event.location
                ->Option.map(loc =>
                  <Button.Button href={"/events/copy/" ++ event.id ++ "/" ++ loc.id}>
                    {t`copy event`}
                  </Button.Button>
                )
                ->Option.getOr(React.null)}
                {switch event.deleted {
                | Some(_) =>
                  <Button.Button
                    onClick={_ =>
                      !uncanceling ? uncancelEvent(~variables={eventId: event.id})->ignore : ()}>
                    {t`uncancel event`}
                  </Button.Button>
                | None =>
                  <Button.Button
                    onClick={_ =>
                      !canceling ? cancelEvent(~variables={eventId: event.id})->ignore : ()}>
                    {t`cancel event`}
                  </Button.Button>
                }}
                <Button.Button
                  disabled={!canEditInPlace}
                  className={editModeActive ? "ring-2 ring-[#94c93a]" : ""}
                  onClick={_ => setEditModeActive(v => !v)}>
                  <Lucide.Pencil size=13 \"aria-hidden"="true" />
                  {editModeActive ? t`Done editing` : t`Edit in place`}
                </Button.Button>
                <ClubNotifyButton event=event.fragmentRefs />
              </div>
              {editModeActive
                ? <p className="mt-2 font-mono text-[10px] text-[#547817] dark:text-[#bdf25d]">
                    {t`Editable fields are highlighted. Click one to edit it.`}
                  </p>
                : React.null}
              {switch editError {
              | Some(message) =>
                <p className="mt-2 text-xs text-red-600 dark:text-red-400"> {message->React.string} </p>
              | None => React.null
              }}
            </div>
          | _ => React.null
          }}
          /* Location */
          {switch event.location {
          | Some(loc) =>
            <EventLocationSection
              loc
              courtStatus
              // The court bookings it was made from, and where to forward
              // more. The API lists them only for the event's participants,
              // and the forwarding address only for its club's full members;
              // a shadow event's page is in the footer instead.
              bookingsSummary={event.shadow == Some(true)
                ? React.null
                : <EventBookings.Summary event=event.fragmentRefs />}
              bookings={event.shadow == Some(true)
                ? React.null
                : <>
                    <EventBookings event=event.fragmentRefs />
                    <EventBookings.Forward event=event.fragmentRefs />
                  </>}
              availability={event.viewerIsAdmin
                ? <EventLocationAvailability event={event.fragmentRefs} genericCourtName />
                : React.null}
            />
          | _ => React.null
          }}
          /* Auto-join from a Picklr session's waitlist (a venue's session is
           a shadow event) */
          {event.shadow == Some(true) && event.deleted->Option.isNone
            ? <EventAutoJoinToggle event=event.fragmentRefs />
            : React.null}
          /* Participants */
          <PkRSVPSection
            event={event.fragmentRefs}
            user=?{viewerUser->Option.map(u => u.fragmentRefs)}
            editable
            onCapacityEdited=saveCapacity
          />
          /* Notes: organizers always get the card so they can add notes */
          {switch (event.details, canEditInPlace) {
          | (None, false) => React.null
          | (details, _) =>
            <HostNotesSection notes={details->Option.getOr("")} editable onEdited=saveNotes />
          }}
          /* Round-robin draws */
          {switch event.activity {
          | Some(activity) =>
            switch activity.slug {
            | Some(("pickleball" | "badminton") as slug) =>
              let managerHref = "/league/events/" ++ event.id ++ "/" ++ slug ++ "/manager"
              mounted
                ? <React.Suspense fallback=React.null>
                    <RoundRobinDrawsPreview eventId=event.id managerHref className="mx-3 mt-3" />
                  </React.Suspense>
                : React.null
            | _ => React.null
            }
          | None => React.null
          }}
          /* Activity feed, for viewers who haven't joined (joined viewers get
           it in the sticky footer) */
          {chatInFooter
            ? React.null
            : <PkEventMessages queryRef=queryFragmentRefs eventId=event.id isJoined />}
        </div>
        /* Sticky footer */
        <EventStickyFooter
          event={{
            __id: event.__id,
            id: event.id,
            price: event.price,
            currency: eventCurrency,
            startDate: event.startDate,
            cancelDeadline: event.cancelDeadline,
            shadow: event.shadow,
            externalUrl: event.externalUrl,
            deleted: event.deleted,
          }}
          viewerUser={viewerUser->Option.map(u => {
            EventStickyFooter.id: u.id,
            lineUsername: u.lineUsername,
            email: u.email,
          })}
          hasComputedRating={viewerUser->Option.flatMap(u => u.eventRating)->Option.isSome}
          isJoined
          isWaitlisted={isViewerWaitlisted}
          isPending={isViewerPending}
          isUnpaid
          savedCard=?{usableCard->Option.map(c => {
            EventStickyFooter.brand: c.brand,
            last4: c.last4,
          })}
          refusedCard=?{refusedCard->Option.map(c => {
            EventStickyFooter.brand: c.brand,
            last4: c.last4,
          })}
          usingSavedCard
          ?savedCardError
          onUseSavedCard={() =>
            viewerRsvpNode->Option.forEach(rsvp => {
              setSavedCardError(_ => None)
              useSavedPaymentMethod(~variables={rsvpId: rsvp.id}, ~onCompleted=(response, _) =>
                switch response.useSavedPaymentMethod.errors {
                | Some(errors) =>
                  errors
                  ->Array.get(0)
                  ->Option.forEach(e => setSavedCardError(_ => Some(paymentErrorText(e.message))))
                | None => ()
                }
              )->RescriptRelay.Disposable.ignore
            })}
          viewerJoinTime
          isPaidEvent
          isFull
          confirmedCount={EventStickyFooter.goingCountOf(
            ~mainListCount=confirmedPlayers->Array.length,
            ~maxRsvps,
          )}
          waitlistCount={waitlistPlayers->Array.length}
          waitlistPosition=?{EventStickyFooter.waitlistPositionOf(
            ~waitlistRsvpIds=waitlistPlayers->Array.map(p => p.id),
            ~viewerRsvpId=viewerRsvpNode->Option.map(n => n.id),
          )}
          maxRsvps
          tz
          queryFragmentRefs
          requiresDupr={event.tags
          ->Option.getOr([])
          ->Array.some(t => t->String.toLowerCase == "dupr")}
          viewerHasDupr={viewerUser->Option.flatMap(u => u.dupr)->Option.isSome}
          duprQuery=queryFragmentRefs
          charging={charging || settingUp}
          savedCardFlow
          fullWidth=asPage
          isInvited=isViewerInvited
          chat={chatInFooter
            ? <PkEventMessages.FooterChat queryRef=queryFragmentRefs eventId=event.id />
            : React.null}
          cardRequiredOnJoin
          onJoinedNeedsCard=startPayment
          onPayClick={() => viewerRsvpNode->Option.forEach(rsvp => startPayment(rsvp.id))}
          needsAuthentication=viewerNeedsAuthentication
          cardDeclined=viewerCardDeclined
          authenticating={authenticating || confirmingAuthentication}
          ?authenticationError
          onAuthenticateClick={() =>
            viewerRsvpNode->Option.forEach(rsvp => startAuthentication(rsvp.id))}
        />
        {switch paymentClientSecret {
        | Some((secret, accountId, rsvpId, purpose)) =>
          <StripePaymentEmbed
            clientSecret=secret
            stripeAccountId=?accountId
            mode=paymentMode
            purpose
            amountLabel
            brandNote=?{event.blockedCardBrands->Array.length > 0
              ? Some(ts`This organizer can't take ${blockedBrandNames} cards.`)
              : None}
            onSuccess={intentId => {
              setPaymentClientSecret(_ => None)
              if savedCardFlow {
                setSavedCardError(_ => None)
                confirmPaymentMethod(
                  ~variables={rsvpId, setupIntentId: intentId},
                  ~onCompleted=(response, _) =>
                    switch response.confirmRsvpPaymentMethod.errors {
                    | Some(errors) =>
                      errors
                      ->Array.get(0)
                      ->Option.forEach(e => setSavedCardError(_ => Some(paymentErrorText(e.message))))
                    | None => ()
                    },
                )->RescriptRelay.Disposable.ignore
              } else {
                confirmPayment(
                  ~variables={rsvpId, paymentIntentId: intentId},
                )->RescriptRelay.Disposable.ignore
              }
            }}
            onClose={() => setPaymentClientSecret(_ => None)}
          />
        | None => React.null
        }}
        {switch authenticationSecret {
        | Some((step, secret, accountId, rsvpId)) =>
          <StripePaymentEmbed.Authenticate
            step
            clientSecret=secret
            stripeAccountId=?accountId
            amountLabel
            onSuccess={intentId => {
              setAuthenticationSecret(_ => None)
              let variables: PkEventPageConfirmAuthenticationMutation_graphql.Types.variables = switch step {
              | StripePaymentEmbed.Setup => {rsvpId, setupIntentId: intentId}
              | StripePaymentEmbed.Payment => {rsvpId, paymentIntentId: intentId}
              }
              confirmAuthentication(~variables, ~onCompleted=(response, _) => {
                let r = response.confirmRsvpPaymentAuthentication
                switch r.errors {
                | Some(errors) =>
                  errors
                  ->Array.get(0)
                  ->Option.forEach(e => setAuthenticationError(_ => Some(e.message)))
                | None =>
                  // The issuer refused the re-authenticated card too: one
                  // more step, on the organizer's account.
                  openAuthenticationStep(
                    ~rsvpId,
                    ~step=r.step,
                    ~clientSecret=r.clientSecret,
                    ~connectedAccountId=r.connectedAccountId,
                  )
                }
              })->RescriptRelay.Disposable.ignore
            }}
            // A failed challenge spends the intent: ask for the next one,
            // which replaces the secret under the open modal.
            onFailed={() => startAuthentication(rsvpId)}
            onClose={() => setAuthenticationSecret(_ => None)}
          />
        | None => React.null
        }}
      </div>
    }
  }
}

module Lazy = {
  @react.component
  let make = (~eventId: string) => {
    let (fetchKey, setFetchKey) = React.useState(() => 0)
    let fetchPolicy = fetchKey > 0 ? RescriptRelay.StoreAndNetwork : RescriptRelay.StoreOrNetwork
    let {event, viewer, fragmentRefs: queryFragmentRefs} = EventQuery.use(
      ~variables={eventId, topic: eventId ++ ".updated"},
      ~fetchKey=Int.toString(fetchKey),
      ~fetchPolicy,
    )
    let onRefresh = () => {
      setFetchKey(k => k + 1)
      Js.Promise.make((~resolve, ~reject as _) => {
        let _ = Js.Global.setTimeout(() => resolve(), 1500)
      })
    }
    event
    ->Option.map(event => <Inner event viewer queryFragmentRefs onRefresh />)
    ->Option.getOr(<div className="p-6 text-center text-gray-500"> {t`Event not found`} </div>)
  }
}

@genType @react.component
let make = () => {
  let environment = RescriptRelay.useEnvironmentFromContext()
  let {eventId} = useParams()
  let query = useLoaderData()
  let {event, viewer, fragmentRefs: queryFragmentRefs} = EventQuery.usePreloaded(
    ~queryRef=query.data,
  )
  let (params, _) = Router.useSearchParams()
  let navigate = LangProvider.Router.useNavigate()
  // An event merged into another opens that one; `?stay` keeps the old page
  // (its chat lives there, and the merged event's "Combined with" links here).
  let stay = params->Router.SearchParams.get("stay")->Option.isSome
  let mergedInto = event->Option.flatMap(e => e.mergedInto)->Option.map(e => e.id)
  React.useEffect2(() => {
    switch (mergedInto, stay) {
    | (Some(target), false) => navigate("/events/" ++ target, Some({replace: true}))
    | _ => ()
    }
    None
  }, (mergedInto, stay))
  let onRefresh = () => {
    Js.Promise.make((~resolve, ~reject as _) => {
      let _ = EventQuery.fetch(
        ~environment,
        ~variables={eventId, topic: eventId ++ ".updated"},
        ~fetchPolicy=RescriptRelay.NetworkOnly,
        ~onResult=_result => resolve(),
      )
    })
  }
  <WaitForMessages>
    {() =>
      event
      ->Option.map(event =>
        <Inner event viewer queryFragmentRefs onRefresh asPage=true />
      )
      ->Option.getOr(<div className="p-6 text-center text-gray-500"> {t`Event not found`} </div>)}
  </WaitForMessages>
}
