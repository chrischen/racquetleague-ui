%%raw("import { t } from '@lingui/macro'")

// The player's league rating, after the Magic Patterns OpenSkillRatingCard.
// Standings sort by the conservative ordinal, mu − 3σ. The card draws it on a
// track beside mu, the level matchmaking tests the player against, and beside
// the floor that inactivity can push it back down to. The amber band between
// the ordinal and mu is the 3σ the rating holds back. Pickleball adds the
// DUPR pair: the estimate from mu, and the player's own synced DUPR.

let ts = Lingui.UtilString.t

// The track runs from DUPR 2.0 to 8.0, mapped back onto the rating scale.
let scaleMin = Rating.duprToMu(2.0)
let scaleMax = Rating.duprToMu(8.0)

// Inactivity grows sigma back toward a new player's (Domain.decay on the
// backend), never past it.
let maxSigma = Rating.Rating.makeDefault().sigma

// The player's own ratings from a linked DUPR account. Doubles leads, as
// everywhere in the app; an unreliable rating is marked provisional, not hidden.
type officialDupr = {
  doubles: option<float>,
  doublesReliable: bool,
  singles: option<float>,
  singlesReliable: bool,
}

let toPercent = value =>
  Math.min(100.0, Math.max(0.0, (value -. scaleMin) /. (scaleMax -. scaleMin) *. 100.0))

let pct = percent => percent->Float.toString ++ "%"

// One decimal, as the page has always shown the rating; a value that rounds to
// zero from below reads 0.0, not -0.0.
let format = value =>
  switch value->Float.toFixed(~digits=1) {
  | "-0.0" => "0.0"
  | text => text
  }

// Most active players sit between σ 4 and 6; only the most-played get below 4.
let uncertaintyLabel = sigma => {
  open Lingui.Util
  if sigma <= 4.0 {
    t`Well established`
  } else if sigma <= 6.0 {
    t`Taking shape`
  } else {
    t`New estimate`
  }
}

let markerClass = "whitespace-nowrap rounded bg-gray-900 px-2 py-1 font-mono text-[11px] font-semibold leading-3 text-white dark:bg-white dark:text-gray-900"
let markerButtonClass = `${markerClass} transition-colors hover:bg-gray-700 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:hover:bg-gray-200`
let statLabelClass = "whitespace-nowrap text-sm font-semibold text-gray-600 dark:text-gray-300"
let statValueClass = "mt-0.5 font-mono text-lg font-bold tabular-nums"

// A row of marker labels: one ending just before the marker at `before`, and
// optionally one starting just after the marker at `after`. Each label sits in
// a segment of the track that grows to fit it, and the gap between the two
// markers gives way first, so a label near an edge or near the other label
// slides along rather than clipping or overlapping.
module MarkerRow = {
  @react.component
  let make = (
    ~className: string,
    ~before: (float, React.element),
    ~after: option<(float, React.element)>=?,
  ) => {
    let (beforeAt, beforeLabel) = before
    let afterAt = after->Option.mapOr(100.0, ((at, _)) => at)
    <div className={`pointer-events-none absolute inset-x-0 flex ${className}`}>
      <div className="flex min-w-max justify-end" style={{flexBasis: pct(beforeAt)}}>
        <div className="pointer-events-auto mr-1.5 flex-shrink-0"> {beforeLabel} </div>
      </div>
      <div className="min-w-0" style={{flexBasis: pct(afterAt -. beforeAt), flexShrink: "1000"}} />
      {switch after {
      | Some((at, afterLabel)) =>
        <div className="flex min-w-max" style={{flexBasis: pct(100.0 -. at)}}>
          <div className="pointer-events-auto ml-1.5 flex-shrink-0"> {afterLabel} </div>
        </div>
      | None => React.null
      }}
    </div>
  }
}

// A marker that explains itself: hover or focus shows its tooltip, and a tap
// opens it until blur, so touch screens get it too.
module TipButton = {
  @react.component
  let make = (
    ~onOpenChange: bool => unit,
    ~describedBy: string,
    ~ariaLabel: option<string>=?,
    ~className: string,
    ~style: option<ReactDOM.Style.t>=?,
    ~children: React.element,
  ) =>
    <button
      type_="button"
      onMouseEnter={_ => onOpenChange(true)}
      onMouseLeave={_ => onOpenChange(false)}
      onFocus={_ => onOpenChange(true)}
      onBlur={_ => onOpenChange(false)}
      onClick={_ => onOpenChange(true)}
      ariaDescribedby=describedBy
      ?ariaLabel
      className
      ?style>
      {children}
    </button>
}

// A marker's explanation, hung under the marker at `position`: the arrow points
// at the marker and the body centres on it, held inside the track near either
// end. `className` places both vertically.
module MarkerTip = {
  @react.component
  let make = (~id: string, ~position: float, ~className: string, ~children: React.element) =>
    <>
      <span
        ariaHidden=true
        className={`absolute z-30 h-2 w-2 -translate-x-1/2 -translate-y-1 rotate-45 bg-gray-950 dark:bg-white ${className}`}
        style={{left: `clamp(12px, ${pct(position)}, calc(100% - 12px))`}}
      />
      <span
        id
        role="tooltip"
        className={`absolute z-30 w-[min(260px,100%)] -translate-x-1/2 rounded-lg bg-gray-950 px-3 py-2 text-left text-xs leading-relaxed text-white shadow-lg dark:bg-white dark:text-gray-900 ${className}`}
        style={{
          left: `clamp(min(130px, 50%), ${pct(position)}, max(calc(100% - 130px), 50%))`,
        }}>
        {children}
      </span>
    </>
}

@react.component
let make = (
  ~mu: float,
  ~sigma: float,
  ~estimatedDupr: option<float>=?,
  ~officialDupr: option<officialDupr>=?,
) => {
  open Lingui.Util
  let (detailsOpen, setDetailsOpen) = React.useState(() => false)
  let (mmrTipOpen, setMmrTipOpen) = React.useState(() => false)
  let (uncertaintyTipOpen, setUncertaintyTipOpen) = React.useState(() => false)
  let (maxTipOpen, setMaxTipOpen) = React.useState(() => false)
  let idPrefix = React.useId()
  let titleId = idPrefix ++ "-title"
  let mmrTipId = idPrefix ++ "-mmr"
  let uncertaintyTipId = idPrefix ++ "-uncertainty"
  let maxTipId = idPrefix ++ "-max"

  let displayedRating = mu -. 3.0 *. sigma
  let maxPenaltyRating = mu -. 3.0 *. Math.max(sigma, maxSigma)
  let displayedPosition = toPercent(displayedRating)
  let maxPenaltyPosition = toPercent(maxPenaltyRating)
  let estimatePosition = toPercent(mu)
  let uncertaintyMidpoint = (displayedPosition +. estimatePosition) /. 2.0

  let displayedText = format(displayedRating)
  let maxPenaltyText = format(maxPenaltyRating)
  let muText = format(mu)
  let sigmaText = format(sigma)
  let adjustmentText = format(3.0 *. sigma)
  let summary =
    ts`Displayed rating ${displayedText}, calculated from skill estimate ${muText} minus uncertainty adjustment ${adjustmentText}. Maximum inactivity uncertainty would lower the displayed rating to ${maxPenaltyText}.` ++
    switch estimatedDupr {
    | Some(dupr) =>
      let duprSummaryText = dupr->Float.toFixed(~digits=2)
      " " ++ ts`Estimated DUPR ${duprSummaryText} corresponds to the skill estimate.`
    | None => ""
    } ++
    " " ++
    ts`OpenSkill sigma ${sigmaText}.`

  // The MMR label centres on its marker, flushed to the marker's side near
  // either end of the track.
  let mmrAnchor = if estimatePosition < 15.0 {
    ""
  } else if estimatePosition > 85.0 {
    "-translate-x-full"
  } else {
    "-translate-x-1/2"
  }

  <section
    ariaLabelledby=titleId
    className="overflow-hidden rounded-xl border border-gray-200 bg-white shadow-sm dark:border-[#2a2b30] dark:bg-[#1e1f23]">
    <div className="border-b border-gray-100 px-4 py-4 md:px-5 dark:border-[#2a2b30]">
      <div className="flex items-start justify-between gap-4">
        <div>
          <p id=titleId className="text-lg font-bold text-gray-900 dark:text-gray-100">
            {t`League rating`}
          </p>
          <p className="mt-0.5 text-sm text-gray-500 dark:text-gray-400">
            {t`Conservative rating used for standings`}
          </p>
        </div>
        <span
          className="whitespace-nowrap rounded-md bg-[#bdf25d]/20 px-2.5 py-1.5 text-xs font-semibold text-[#526f16] dark:text-[#bdf25d]">
          {uncertaintyLabel(sigma)}
        </span>
      </div>
      <div className="mt-5 flex flex-wrap items-end gap-x-3 gap-y-1">
        <span
          className="font-mono text-4xl font-black tabular-nums tracking-tight text-gray-950 md:text-5xl dark:text-white">
          {displayedText->React.string}
        </span>
        <span className="pb-1 text-sm font-medium text-gray-500 dark:text-gray-400">
          {t`displayed rating`}
        </span>
      </div>
    </div>
    <div className="px-4 py-5 md:px-5">
      <div className="relative h-32" role="group" ariaLabel=summary>
        <MarkerRow
          className="top-0"
          before=(
            displayedPosition,
            <span className=markerClass> {t`Your rating ${displayedText}`} </span>,
          )
          after=?{estimatedDupr->Option.map(dupr => {
            let duprLabelText = dupr->Float.toFixed(~digits=2)
            (estimatePosition, <span className=markerClass> {t`Est. DUPR ${duprLabelText}`} </span>)
          })}
        />
        <MarkerRow
          className="top-[60px]"
          before=(
            maxPenaltyPosition,
            <TipButton
              onOpenChange={isOpen => setMaxTipOpen(_ => isOpen)}
              describedBy=maxTipId
              className=markerButtonClass>
              {t`Max uncertainty ${maxPenaltyText}`}
            </TipButton>,
          )
        />
        {maxTipOpen
          ? <MarkerTip id=maxTipId position=maxPenaltyPosition className="top-[88px]">
              {t`If you stop competing, your rating will decay back to a maximum of this point`}
            </MarkerTip>
          : React.null}
        <span
          className="pointer-events-none absolute top-5 h-6 border-l border-dotted border-gray-500 dark:border-gray-400"
          style={{left: pct(displayedPosition)}}
          ariaHidden=true>
          <span
            className="absolute right-0 top-0 w-1.5 border-t border-dotted border-gray-500 dark:border-gray-400"
          />
        </span>
        {estimatedDupr->Option.isSome
          ? <span
              className="pointer-events-none absolute top-5 h-6 border-l border-dotted border-gray-500 dark:border-gray-400"
              style={{left: pct(estimatePosition)}}
              ariaHidden=true>
              <span
                className="absolute left-0 top-0 w-1.5 border-t border-dotted border-gray-500 dark:border-gray-400"
              />
            </span>
          : React.null}
        <div
          className="absolute left-0 right-0 top-10 h-2 rounded-full bg-gray-200 dark:bg-[#34353a]"
        />
        <div
          className="absolute left-0 top-10 h-2 rounded-l-full bg-[#8fbd36] dark:bg-[#bdf25d]"
          style={{width: pct(displayedPosition)}}
        />
        <TipButton
          onOpenChange={isOpen => setUncertaintyTipOpen(_ => isOpen)}
          describedBy=uncertaintyTipId
          ariaLabel={ts`Rating uncertainty`}
          className="absolute top-7 h-8 min-w-8 rounded-full focus:outline-none focus-visible:ring-2 focus-visible:ring-amber-400"
          style={{
            left: pct(displayedPosition),
            width: pct(Math.max(2.0, estimatePosition -. displayedPosition)),
          }}>
          <span
            className="absolute inset-x-0 top-1/2 h-4 -translate-y-1/2 rounded-full bg-amber-400/50 blur-[6px] dark:bg-amber-300/45"
          />
          <span
            className="absolute inset-x-0 top-1/2 h-1.5 -translate-y-1/2 rounded-full bg-amber-500/45 blur-[1px] dark:bg-amber-300/40"
          />
        </TipButton>
        {uncertaintyTipOpen
          ? <MarkerTip id=uncertaintyTipId position=uncertaintyMidpoint className="top-[60px]">
              {t`This is the uncertain portion of your rating. It shrinks with more matches played.`}
            </MarkerTip>
          : React.null}
        <span
          className="pointer-events-none absolute top-10 h-5 border-l border-dotted border-gray-500 dark:border-gray-400"
          style={{left: pct(maxPenaltyPosition)}}
          ariaHidden=true
        />
        <span
          className="pointer-events-none absolute top-10 h-[46px] border-l border-dotted border-gray-500 dark:border-gray-400"
          style={{left: pct(estimatePosition)}}
          ariaHidden=true
        />
        <TipButton
          onOpenChange={isOpen => setMmrTipOpen(_ => isOpen)}
          describedBy=mmrTipId
          className={`absolute top-[86px] ${mmrAnchor} ${markerButtonClass}`}
          style={{left: pct(estimatePosition)}}>
          {t`Your MMR ${muText}`}
        </TipButton>
        {mmrTipOpen
          ? <MarkerTip id=mmrTipId position=estimatePosition className="top-[114px]">
              {t`This is the level you will be tested against when the organizer arranges matches.`}
            </MarkerTip>
          : React.null}
        <span
          className="absolute left-0 top-[110px] font-mono text-[11px] text-gray-400 dark:text-gray-500">
          {scaleMin->Float.toFixed(~digits=0)->React.string}
        </span>
        <span
          className="absolute right-0 top-[110px] font-mono text-[11px] text-gray-400 dark:text-gray-500">
          {scaleMax->Float.toFixed(~digits=0)->React.string}
        </span>
      </div>
      // Two columns from sm up, one on phones. Without the DUPR row the first
      // row carries no bottom rule at sm and up.
      <div className="mt-3 grid grid-cols-1 gap-y-3 sm:grid-cols-2">
        <div
          className={`min-w-0 border-b border-gray-100 pb-3 sm:border-r sm:pr-4 dark:border-[#2a2b30] ${estimatedDupr->Option.isSome
              ? ""
              : "sm:border-b-0 sm:pb-0"}`}>
          <p className=statLabelClass> {t`Skill estimate`} </p>
          <p className={`${statValueClass} text-gray-900 dark:text-gray-100`}>
            {muText->React.string}
          </p>
        </div>
        <div
          className={estimatedDupr->Option.isSome
            ? "min-w-0 border-b border-gray-100 pb-3 sm:pl-4 dark:border-[#2a2b30]"
            : "min-w-0 sm:pl-4"}>
          <p className=statLabelClass> {t`Uncertainty held back`} </p>
          <p className={`${statValueClass} text-amber-700 dark:text-amber-300`}>
            {`−${adjustmentText}`->React.string}
          </p>
        </div>
        {switch estimatedDupr {
        | Some(estimate) =>
          <>
            <div
              className="min-w-0 border-b border-gray-100 pb-3 sm:border-b-0 sm:border-r sm:pb-0 sm:pr-4 sm:pt-3 dark:border-[#2a2b30]">
              <p className=statLabelClass> {t`Est. DUPR`} </p>
              <p className={`${statValueClass} text-gray-900 dark:text-gray-100`}>
                {estimate->Float.toFixed(~digits=2)->React.string}
              </p>
            </div>
            <div className="min-w-0 pt-3 sm:pl-4">
              <p className=statLabelClass> {t`Official DUPR`} </p>
              <p className={`${statValueClass} text-gray-900 dark:text-gray-100`}>
                {switch officialDupr {
                | Some({doubles: Some(doubles)}) => doubles->Float.toFixed(~digits=2)
                // Linked, but DUPR has not rated the player's doubles.
                | Some({doubles: None}) => ts`NR`
                | None => "—"
                }->React.string}
              </p>
              {switch officialDupr {
              | Some({doubles: Some(_), doublesReliable: false}) =>
                <p className="mt-0.5 text-[11px] font-semibold text-amber-700 dark:text-amber-300">
                  {t`Provisional`}
                </p>
              | Some(_) =>
                <p className="mt-0.5 text-[11px] font-semibold text-[#5f7d1f] dark:text-[#bdf25d]">
                  {t`Synced`}
                </p>
              | None =>
                <p className="mt-0.5 text-[11px] font-semibold text-gray-400 dark:text-gray-500">
                  {t`Not synced`}
                </p>
              }}
              {switch officialDupr {
              | Some({singles: Some(singles), singlesReliable}) =>
                let singlesText = singles->Float.toFixed(~digits=2)
                <p className="mt-1 text-xs text-gray-500 dark:text-gray-400">
                  {t`Singles ${singlesText}`}
                  {singlesReliable
                    ? React.null
                    : <span className="text-amber-700 dark:text-amber-300">
                        {" · "->React.string}
                        {t`provisional`}
                      </span>}
                </p>
              | _ => React.null
              }}
            </div>
          </>
        | None => React.null
        }}
      </div>
      <div className="mt-4">
        <button
          type_="button"
          onClick={_ => setDetailsOpen(open_ => !open_)}
          ariaExpanded=detailsOpen
          className="inline-flex items-center gap-1.5 text-sm font-semibold text-gray-500 transition-colors hover:text-gray-900 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#94c93a] dark:text-gray-400 dark:hover:text-gray-100">
          <Lucide.Info className="h-[13px] w-[13px]" \"aria-hidden"="true" />
          {t`How this rating works`}
          <Lucide.ChevronDown
            size=12
            className={`transition-transform duration-200 ${detailsOpen ? "rotate-180" : ""}`}
            \"aria-hidden"="true"
          />
        </button>
      </div>
      {detailsOpen
        ? <div
            className="mt-3 rounded-lg bg-gray-50 px-3.5 py-3 text-xs leading-relaxed text-gray-600 dark:bg-[#242529] dark:text-gray-300">
            <p>
              {t`Your displayed rating is deliberately cautious. OpenSkill starts with the skill estimate and subtracts three times the uncertainty, so results become less conservative as the system learns more.`}
            </p>
            <p className="mt-2">
              {t`During inactivity, uncertainty can increase and move the displayed rating toward the max uncertainty marker. Playing rated matches reduces that uncertainty again.`}
            </p>
            <p className="mt-2 font-mono text-[10px] text-gray-500 dark:text-gray-400">
              {`${muText} − (3 × ${sigmaText}) = ${displayedText} · μ ${muText} · σ ${sigmaText}`->React.string}
            </p>
          </div>
        : React.null}
    </div>
  </section>
}
