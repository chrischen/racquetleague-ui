// The kiosk as the apps run it (dinkhunt apps/kiosk): the same Kiosk the
// website shows, on the native engine (TauriHost). Rendered by
// src/entry/kiosk-app.tsx, the apps' own bundle (vite.kiosk-app.config.ts).
// A test launch can hand it a video to start a session on by itself.
@genType @react.component
let make = () => {
  let (autostart, setAutostart) = React.useState(() => None)
  React.useEffect0(() => {
    let run = async () => {
      let video = await TauriHost.autopilot()
      setAutostart(_ => Some(video->Option.map(v => KioskHost.SavedVideo(v))))
    }
    run()->ignore
    None
  })
  switch autostart {
  | None => React.null // asking the engine (a moment)
  | Some(autostart) => <Kiosk host=TauriHost.host ?autostart />
  }
}
