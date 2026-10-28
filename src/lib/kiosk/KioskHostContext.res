// The kiosk host the UI runs on (KioskHost), for components deep in the tree —
// court setup, clip saving. Kiosk provides it; without a provider (a story of
// a single component) it is the website's BrowserHost.
let context: React.Context.t<KioskHost.t> = React.createContext(BrowserHost.host)

module Provider = {
  let make = React.Context.provider(context)
}

let use = () => React.useContext(context)
