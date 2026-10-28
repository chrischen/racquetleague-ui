@genType
let \"Component" = EventsMapPage.make

type params = {activitySlug: option<string>, lang: option<string>}

module LoaderArgs = {
  type t = {
    context: RelayEnv.context,
    params: params,
    request: Router.RouterRequest.t,
  }
}

let loadMessages = Lingui.loadMessages({
  ja: Lingui.import("../../locales/src/components/pages/EventsMapPage.re/ja"),
  en: Lingui.import("../../locales/src/components/pages/EventsMapPage.re/en"),
  th: Lingui.import("../../locales/src/components/pages/EventsMapPage.re/th"),
  zhCN: Lingui.import("../../locales/src/components/pages/EventsMapPage.re/zh-CN"),
  ko: Lingui.import("../../locales/src/components/pages/EventsMapPage.re/ko"),
  vi: Lingui.import("../../locales/src/components/pages/EventsMapPage.re/vi"),
  zhTW: Lingui.import("../../locales/src/components/pages/EventsMapPage.re/zh-TW"),
})

@genType
let loader = async ({context, params, request}: LoaderArgs.t) => {
  let validLangs = ["en", "ja", "th", "zh-TW", "zh-CN", "ko", "vi"]
  switch params.lang {
  | Some(lang) if !(validLangs->Array.includes(lang)) => raise(Lang.InvalidLanguageException(lang))
  | _ => ()
  }
  let url = request.url->Router.URL.make
  let after = url.searchParams->Router.SearchParams.get("after")
  let before = url.searchParams->Router.SearchParams.get("before")

  let activity = params.activitySlug->Option.getOr("pickleball")

  let shadow =
    url.searchParams
    ->Router.SearchParams.get("shadow")
    ->Option.map(v => v == "true")
    ->Option.getOr(true)
  let afterDate =
    url.searchParams
    ->Router.SearchParams.get("afterDate")
    ->Option.map(d => {
      d->Js.Date.fromString->Util.Datetime.fromDate
    })

  // Location scope from the `location` URL param (region name or coords) when
  // present; left out otherwise so the server resolves the viewer's stored
  // coords, then the default.
  let location =
    url.searchParams
    ->Router.SearchParams.get(UseUserLocation.locationParamKey)
    ->Option.flatMap(UseUserLocation.locationInputFromParam)

  // Level filter: the `level` URL param (set by the filter toolbar), as
  // EventFilters' level (measured top-court level) and allLevel (the tag).
  let levelFilter = url.searchParams->EventLevelFilter.fromSearchParams
  let level = levelFilter->EventLevelFilter.level
  let allLevel = levelFilter->EventLevelFilter.allLevel

  (RelaySSRUtils.ssr ? Some(await Localized.loadMessages(params.lang, loadMessages)) : None)->ignore
  {
    WaitForMessages.data: EventsMapPageQuery_graphql.load(
      ~environment=RelayEnv.getRelayEnv(context, RelaySSRUtils.ssr),
      ~variables={
        ?after,
        ?before,
        ?afterDate,
        availabilityFromDate: EventsListUtils.availabilityFromDate(),
        availabilityToDate: EventsListUtils.availabilityToDate(),
        ?location,
        filters: {
          activitySlug: activity,
          shadow,
          ?level,
          ?allLevel,
        },
        activitySlug: activity,
      },
      ~fetchPolicy=RescriptRelay.StoreOrNetwork,
    ),
    i18nLoaders: ?(
      RelaySSRUtils.ssr ? None : Some(Localized.loadMessages(params.lang, loadMessages))
    ),
  }
}
