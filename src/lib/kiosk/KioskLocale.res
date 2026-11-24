// The language the kiosk speaks: the user's choice (Settings → Language) or,
// left automatic, the first of the device's languages (most preferred first, as
// BCP 47 tags) that it is translated into — the locales of lingui.config.ts —
// else English. Chinese goes by its script: Traditional (Hant, or written for
// Taiwan, Hong Kong or Macau) is zh-TW, Simplified (Hans, or any other) zh-CN.

// Each locale with its name in its own language (the language picker's).
let languages = [
  ("en", "English"),
  ("ja", "日本語"),
  ("ko", "한국어"),
  ("th", "ไทย"),
  ("vi", "Tiếng Việt"),
  ("zh-CN", "简体中文"),
  ("zh-TW", "繁體中文"),
]

let locales = languages->Array.map(((locale, _)) => locale)

// A locale's own name (the locale itself if it is not one of the kiosk's).
let nameOf = locale =>
  languages->Array.find(((l, _)) => l == locale)->Option.mapOr(locale, ((_, name)) => name)

// The kiosk's locale for one language tag (`ja-JP`, `zh-Hant-HK`, `zh_TW`), if it has one.
let ofTag = (tag: string): option<string> => {
  let parts = tag->String.replaceAll("_", "-")->String.toLowerCase->String.split("-")
  switch parts->Array.get(0) {
  | Some("zh") => {
      let traditional = parts->Array.some(part => ["hant", "tw", "hk", "mo"]->Array.includes(part))
      Some(traditional ? "zh-TW" : "zh-CN")
    }
  | Some(language) => locales->Array.find(locale => locale == language)
  | None => None
  }
}

// The device's languages' locale: the first the kiosk has, else English.
@genType
let pick = (languages: array<string>): string => languages->Array.findMap(ofTag)->Option.getOr("en")

// The kiosk's locale: the user's `choice`, else the device's `languages'`.
@genType
let resolve = (choice: option<string>, languages: array<string>): string =>
  switch choice {
  | Some(locale) if locales->Array.includes(locale) => locale
  | _ => pick(languages)
  }

// Where the choice is kept (the page's storage: the device's alone).
let storageKey = "kiosk.language"

@val @scope("localStorage") external getStoredItem: string => Nullable.t<string> = "getItem"
@val @scope("localStorage") external setStoredItem: (string, string) => unit = "setItem"
@val @scope("localStorage") external removeStoredItem: string => unit = "removeItem"

// The user's choice, if one is kept.
@genType
let chosen = (): option<string> =>
  try getStoredItem(storageKey)->Nullable.toOption catch {
  | _ => None
  }

// The choice kept (None: automatic again).
let keep = (choice: option<string>) =>
  try switch choice {
  | Some(locale) => setStoredItem(storageKey, locale)
  | None => removeStoredItem(storageKey)
  } catch {
  | _ => ()
  }
