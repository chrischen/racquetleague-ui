@genType
let \"Component" = ClipSharePage.make

type params = {shareId: string, lang: option<string>}
module LoaderArgs = {
  type t = {
    params: params,
    request: Router.RouterRequest.t,
  }
}

let loadMessages = Lingui.loadMessages({
  en: Lingui.import("../../locales/src/components/pages/ClipSharePage.re/en"),
  ja: Lingui.import("../../locales/src/components/pages/ClipSharePage.re/ja"),
  th: Lingui.import("../../locales/src/components/pages/ClipSharePage.re/th"),
  zhTW: Lingui.import("../../locales/src/components/pages/ClipSharePage.re/zh-TW"),
  zhCN: Lingui.import("../../locales/src/components/pages/ClipSharePage.re/zh-CN"),
  ko: Lingui.import("../../locales/src/components/pages/ClipSharePage.re/ko"),
  vi: Lingui.import("../../locales/src/components/pages/ClipSharePage.re/vi"),
})

// The clip's links are asked by the page, in the browser (they are signed for
// an hour); the loader carries the share id and the page's messages.
@genType
let loader = async ({params}: LoaderArgs.t) => {
  (RelaySSRUtils.ssr ? Some(await Localized.loadMessages(params.lang, loadMessages)) : None)->ignore
  {
    WaitForMessages.data: params.shareId,
    i18nLoaders: ?(
      RelaySSRUtils.ssr ? None : Some(Localized.loadMessages(params.lang, loadMessages))
    ),
  }
}
