@genType
let \"Component" = MatchmakingPage.make

type params = {lang: option<string>}
module LoaderArgs = {
  type t = {
    context: RelayEnv.context,
    params: params,
    request: Router.RouterRequest.t,
  }
}

let loadMessages = Lingui.loadMessages({
  en: Lingui.import("../../locales/src/components/pages/MatchmakingPage.re/en"),
  ja: Lingui.import("../../locales/src/components/pages/MatchmakingPage.re/ja"),
  th: Lingui.import("../../locales/src/components/pages/MatchmakingPage.re/th"),
  zhTW: Lingui.import("../../locales/src/components/pages/MatchmakingPage.re/zh-TW"),
  zhCN: Lingui.import("../../locales/src/components/pages/MatchmakingPage.re/zh-CN"),
  ko: Lingui.import("../../locales/src/components/pages/MatchmakingPage.re/ko"),
  vi: Lingui.import("../../locales/src/components/pages/MatchmakingPage.re/vi"),
})

// The venue whose queues are open is the `venue` URL param; with none the
// page loads the region alone and goes to a venue itself.
@genType
let loader = async ({context, params, request}: LoaderArgs.t) => {
  let url = request.url->Router.URL.make
  let venue = url.searchParams->Router.SearchParams.get(MatchmakingLink.venueParam)

  (RelaySSRUtils.ssr ? Some(await Localized.loadMessages(params.lang, loadMessages)) : None)->ignore
  Router.defer({
    WaitForMessages.data: MatchmakingPageQuery_graphql.load(
      ~environment=RelayEnv.getRelayEnv(context, RelaySSRUtils.ssr),
      ~variables={
        venue: venue->Option.getOr(""),
        // The region's own queues come with the region: no venue to read.
        hasVenue: venue->Option.isSome && venue != Some(MatchmakingLink.anywhere),
      },
      ~fetchPolicy=RescriptRelay.StoreAndNetwork,
    ),
    i18nLoaders: ?(
      RelaySSRUtils.ssr ? None : Some(Localized.loadMessages(params.lang, loadMessages))
    ),
  })
}
