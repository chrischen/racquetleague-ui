@genType
let \"Component" = ClubEventsListPage.make

type params = {slug: string, lang: option<string>}
module LoaderArgs = {
  type t = {
    context: RelayEnv.context,
    params: params,
    request: Router.RouterRequest.t,
  }
}

let loadMessages = Lingui.loadMessages({
  en: Lingui.import("../../locales/src/components/pages/ClubEventsListPage.re/en"),
  ja: Lingui.import("../../locales/src/components/pages/ClubEventsListPage.re/ja"),
  th: Lingui.import("../../locales/src/components/pages/ClubEventsListPage.re/th"),
  zhTW: Lingui.import("../../locales/src/components/pages/ClubEventsListPage.re/zh-TW"),
  zhCN: Lingui.import("../../locales/src/components/pages/ClubEventsListPage.re/zh-CN"),
  ko: Lingui.import("../../locales/src/components/pages/ClubEventsListPage.re/ko"),
  vi: Lingui.import("../../locales/src/components/pages/ClubEventsListPage.re/vi"),
})

@genType
let loader = async ({context, params, request}: LoaderArgs.t) => {
  let url = request.url->Router.URL.make
  let after = url.searchParams->Router.SearchParams.get("after")
  let before = url.searchParams->Router.SearchParams.get("before")
  let token = url.searchParams->Router.SearchParams.get("token")

  let afterDate =
    url.searchParams
    ->Router.SearchParams.get("afterDate")
    ->Option.map(d => d->Js.Date.fromString->Util.Datetime.fromDate)

  // The level filter, as on the Discover feed: measured top-court level, or
  // the "all level" tag.
  let levelFilter = url.searchParams->EventLevelFilter.fromSearchParams
  let level = levelFilter->EventLevelFilter.level
  let allLevel = levelFilter->EventLevelFilter.allLevel

  // A location club's courts are its home court; other clubs keep the courts
  // near the viewer, like the main feed.
  let homeLocationId = LocationClub.ofSlug(Some(params.slug))->Option.map(c => c.homeLocationId)

  let environment = RelayEnv.getRelayEnv(context, RelaySSRUtils.ssr)

  let query = ClubEventsListPageQuery_graphql.load(
    ~environment,
    ~variables={
      slug: params.slug,
      ?before,
      ?after,
      ?afterDate,
      ?token,
      ?level,
      ?allLevel,
      availabilityFromDate: EventsListUtils.availabilityFromDate(),
      availabilityToDate: EventsListUtils.availabilityToDate(),
      availabilityLocationId: homeLocationId->Option.getOr(""),
      availabilityByLocation: homeLocationId->Option.isSome,
    },
    ~fetchPolicy=RescriptRelay.StoreAndNetwork,
  )
  (RelaySSRUtils.ssr ? Some(await Localized.loadMessages(params.lang, loadMessages)) : None)->ignore
  Router.defer({
    WaitForMessages.data: query,
    i18nLoaders: ?(
      RelaySSRUtils.ssr ? None : Some(Localized.loadMessages(params.lang, loadMessages))
    ),
  })
}
