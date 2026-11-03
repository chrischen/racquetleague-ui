@genType
let \"Component" = PrivacyPage.make

type params = {lang: option<string>}
module LoaderArgs = {
  type t = {
    params: params,
    request: Router.RouterRequest.t,
  }
}

let loadMessages = Lingui.loadMessages({
  en: Lingui.import("../../locales/src/components/pages/PrivacyPage.re/en"),
  ja: Lingui.import("../../locales/src/components/pages/PrivacyPage.re/ja"),
  th: Lingui.import("../../locales/src/components/pages/PrivacyPage.re/th"),
  zhTW: Lingui.import("../../locales/src/components/pages/PrivacyPage.re/zh-TW"),
  zhCN: Lingui.import("../../locales/src/components/pages/PrivacyPage.re/zh-CN"),
  ko: Lingui.import("../../locales/src/components/pages/PrivacyPage.re/ko"),
  vi: Lingui.import("../../locales/src/components/pages/PrivacyPage.re/vi"),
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
