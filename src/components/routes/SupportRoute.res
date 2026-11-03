@genType
let \"Component" = SupportPage.make

type params = {lang: option<string>}
module LoaderArgs = {
  type t = {
    params: params,
    request: Router.RouterRequest.t,
  }
}

let loadMessages = Lingui.loadMessages({
  en: Lingui.import("../../locales/src/components/pages/SupportPage.re/en"),
  ja: Lingui.import("../../locales/src/components/pages/SupportPage.re/ja"),
  th: Lingui.import("../../locales/src/components/pages/SupportPage.re/th"),
  zhTW: Lingui.import("../../locales/src/components/pages/SupportPage.re/zh-TW"),
  zhCN: Lingui.import("../../locales/src/components/pages/SupportPage.re/zh-CN"),
  ko: Lingui.import("../../locales/src/components/pages/SupportPage.re/ko"),
  vi: Lingui.import("../../locales/src/components/pages/SupportPage.re/vi"),
})

@genType
let loader = async ({params}: LoaderArgs.t) => {
  (RelaySSRUtils.ssr ? Some(await Localized.loadMessages(params.lang, loadMessages)) : None)->ignore
  {
    WaitForMessages.data: None,
    i18nLoaders: ?(
      RelaySSRUtils.ssr ? None : Some(Localized.loadMessages(params.lang, loadMessages))
    ),
  }
}
