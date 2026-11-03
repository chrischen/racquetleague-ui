// Storybook support for Kiosk.stories.tsx; the app never imports this. The
// kiosk takes no props: what a story controls is the world around it, set up
// before it mounts (StoryFixturesServices):
// - camera access: granted (a synthetic court camera and two named USB
//   cameras), denied, or no camera at all;
// - the analysis sidecar on localhost:3003: a stand-in answering with
//   fixture results, or behaving as offline. No story reaches a real one;
// - the kiosk's saved settings in localStorage: test mode, and whether a
//   court calibration is already on file;
// - which start screen it opens on (Kiosk.startScreen);
// - the host: the website's, or one offering what the apps' TauriHost does
//   (no camera picker, capture modes, test mode or FeliCa; a tracker URL
//   kept in memory here) over the website's session;
// - a saved video: the picker answers at once with the synthetic rally clip
//   (the browser's real file dialog cannot be driven from a story);
// - a native preview: the host shows the feed itself, under the page (as the
//   apps do), so court setup works on the host's still of the court camera;
// - Auto-Clip and Record Rallies on from the start (the stand-in tracker
//   follows the synthetic rally loop, so rallies end and bounces settle);
// - a phone moved mid-game: the app's camera is the device's own (its court
//   lasts the session), and the device reports being moved a moment after
//   its court is first set.
open StoryFixturesServices

@val @scope("URL") external objectUrl: blob => string = "createObjectURL"

let withSavedVideo = (host: KioskHost.t): KioskHost.t => {
  ...host,
  pickVideo: Some(async () => Some(({name: "rally.mp4", uri: objectUrl(await testClip())}: KioskHost.savedVideo))),
}

@new external makeBlob: array<string> => DinkHunt.frameBlob = "Blob"

let withNativePreview = (host: KioskHost.t): KioskHost.t => {
  ...host,
  start: async options =>
    await host.start({
      ...options,
      events: {...options.events, onPreview: _ => options.events.onPreview(KioskHost.Native)},
    }),
  court: {
    ...host.court,
    still: Some(async () => Ok(courtStill())),
    // The app's detector runs on its own still; the sidecar stand-in answers any frame.
    suggest: async _ => await DinkHunt.suggestCourt(makeBlob(["still"])),
  },
}

// The device reports being moved a second after the court is first set.
let withDeviceMoves = (host: KioskHost.t): KioskHost.t => {
  ...host,
  start: async options => {
    let moved = ref(false)
    switch await host.start(options) {
    | Ok(session) =>
      Ok({
        ...session,
        courtChecked: () => {
          session.courtChecked()
          if !moved.contents {
            moved := true
            let _ = setTimeout(() => options.events.onCameraMoved([]), 1000)
          }
        },
      })
    | Error(e) => Error(e)
    }
  },
}

// `consent`: the user's answer the app starts with (unasked: the consent screen).
let appLikeHost = (~consent: KioskHost.dataConsent): KioskHost.t => {
  let current = ref(({serverUrl: "http://localhost:3004", devAttest: false}: KioskHost.trackerConfig))
  let answer = ref(consent)
  {
    ...BrowserHost.host,
    capabilities: {
      cameraChoice: true,
      captureModes: false,
      testMode: false,
      downloads: false,
      felica: false,
      courtSetup: true,
      cameraControls: true,
      kitchen: true,
    },
    tracker: Some({
      get: async () => Ok(current.contents),
      set: async url =>
        if url->String.startsWith("http://") || url->String.startsWith("https://") {
          current := {...current.contents, serverUrl: url}
          Ok(current.contents)
        } else {
          Error("Not a tracker URL: " ++ url)
        },
    }),
    privacy: Some({
      consent: async () => answer.contents,
      setConsent: async allow => {
        answer := (allow ? KioskHost.Granted : KioskHost.Declined)
        Ok(answer.contents)
      },
    }),
    app: Some({
      info: async () => Some(({version: "1.0.0", build: "42"}: KioskHost.appInfo)),
      openUrl: url => Console.log2("[story] open", url),
    }),
  }
}

@genType @react.component
let make = (
  ~camera: cameraAccess=#granted,
  ~sidecar: sidecar=#online,
  ~testMode=false,
  ~courtCalibrated=true,
  ~startScreen: [#basic | #full]=#full,
  ~appHost=false,
  ~savedVideo=false,
  ~nativePreview=false,
  ~autoRallies: [#off | #every | #hot]=#off,
  ~deviceMoves=false,
  ~consent: [#unasked | #granted | #declined]=#granted,
) => {
  let (host, _) = React.useState(() => {
    let consent: KioskHost.dataConsent = switch consent {
    | #unasked => Unasked
    | #granted => Granted
    | #declined => Declined
    }
    let host = appHost ? appLikeHost(~consent) : BrowserHost.host
    let host = savedVideo ? withSavedVideo(host) : host
    let host = deviceMoves ? withDeviceMoves(host) : host
    nativePreview ? withNativePreview(host) : host
  })
  // The app's camera is the phone's own.
  useCameraAccess(camera, ~builtIn=appHost)
  useSidecar(sidecar)
  useInstalled(() => {
    setStored(Kiosk.testModeStorageKey, testMode ? Some("1") : None)
    setStored(
      Kiosk.autoRalliesStorageKey,
      Some(
        Kiosk.autoRalliesJson({
          ...KioskHost.defaultAutoRallies,
          on: autoRallies != #off,
          level: autoRallies == #hot ? KioskHost.HotRallies : KioskHost.EveryRally,
        }),
      ),
    )
    setStored(Kiosk.cameraStorageKey, None)
    setStored(CaptureSession.modeStorageKey, None)
    setStored(KioskCourtCalib.cornersStorageKey, courtCalibrated ? anchoredCourt() : None)
    () => ()
  })
  <Kiosk
    host
    startScreen={switch startScreen {
    | #basic => Kiosk.Basic
    | #full => Kiosk.Full
    }}
  />
}
