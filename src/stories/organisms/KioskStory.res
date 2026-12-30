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

@new external makeBlob: array<string> => Tails.frameBlob = "Blob"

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
    suggest: async _ => await Tails.suggestCourt(makeBlob(["still"])),
  },
}

// A processed video for the editor: half an hour, a rally every 55 s (10–34 s
// long, heats spread over 0–1 by a fixed pattern), the rolling heat rising
// through each, playing the synthetic rally clip.
let storyProcessed = async (~name, ~uri, ~recording): KioskHost.processedVideo => {
  let rallies = Array.fromInitializer(~length=32, i => {
    let start = 20. +. i->Int.toFloat *. 55.
    let length = 10. +. ((i * 7)->mod(25))->Int.toFloat
    let heat = ((i * 37)->mod(100))->Int.toFloat /. 100.
    ({start, end: start +. length, heat, keep: (start -. 1.5, start +. length +. 1.5)}: KioskHost.videoRally)
  })
  let heat =
    rallies->Array.flatMap(r =>
      Array.fromInitializer(~length=6, k => {
        let f = k->Int.toFloat /. 5.
        (r.start +. f *. (r.end -. r.start), r.heat *. Math.min(1., f *. 1.2))
      })->Array.concat([(snd(r.keep), 0.)])
    )
  {
    name,
    uri,
    url: Some(objectUrl(await testClip())),
    width: 1280,
    height: 720,
    duration: 1800.,
    rallies,
    heat,
    recording,
  }
}

// Record mode: the camera "records" at once and zooms from 0.5× to 8×, and
// the recording it stops on is the synthetic rally clip; two recordings wait
// to be exported, the first read already. Reading a video takes a moment and
// answers storyProcessed; making a video from it is the apps' (it fails here).
let withRecorder = (host: KioskHost.t): KioskHost.t => {
  let waiting = ref([
    ({
      name: "Recording-20261112-181502.mov",
      uri: "story://Recording-20261112-181502.mov",
      duration: 2722.,
      bytes: 6.1e9,
      recordedAt: Date.makeWithYMDHM(~year=2026, ~month=10, ~date=12, ~hours=18, ~minutes=15)->Date.getTime,
      poster: None,
      processed: true,
    }: KioskHost.recording),
    {
      name: "Recording-20261110-093011.mov",
      uri: "story://Recording-20261110-093011.mov",
      duration: 754.,
      bytes: 1.7e9,
      recordedAt: Date.makeWithYMDHM(~year=2026, ~month=10, ~date=10, ~hours=9, ~minutes=30)->Date.getTime,
      poster: None,
      processed: false,
    },
  ])
  let zoom = ref(({min: 0.5, max: 8., stops: [0.5, 1., 4.], now: 1.}: KioskHost.cameraZoom))
  {
    ...host,
    videoProcess: Some({
      run: async (~onStage) => {
        onStage(KioskHost.Detecting({done: 0.5}))
        onStage(KioskHost.Tracking)
        Ok(await storyProcessed(~name="Recording-now.mov", ~uri="story://Recording-now.mov", ~recording=true))
      },
      cancel: () => (),
      reopen: async uri => Ok(await storyProcessed(~name=uri, ~uri, ~recording=true)),
      trail: async _ => None,
      slice: async _ => Error("Making a video runs in the apps."),
      close: () => (),
    }),
    recorder: Some({
      open_: async (~camera as _, ~onEnded as _) =>
        Ok(({width: 1920, height: 1080, fps: 60., sound: true, zoom: zoom.contents}: KioskHost.recorderInfo)),
      record: async () => Ok(),
      stop: async () =>
        Ok({
          KioskHost.name: "Recording-now.mov",
          uri: objectUrl(await testClip()),
          duration: 42.,
          bytes: 9.5e7,
          recordedAt: Date.now(),
          poster: None,
          processed: false,
        }),
      close: () => (),
      zoom: async wanted => {
        zoom := {...zoom.contents, now: Math.min(8., Math.max(0.5, wanted))}
        Some(zoom.contents)
      },
      dim: on => Console.log2("[story] dim", on),
      focusAt: async (x, y) => {
        Console.log3("[story] focus at", x, y)
        Ok()
      },
      releaseFocus: async () => Ok(),
      list: async () => waiting.contents,
      delete: async gone =>
        waiting := waiting.contents->Array.filter(r => !(gone->Array.some(g => g.uri == r.uri))),
      save: async recording => {
        Console.log2("[story] save recording", recording.uri)
        Ok()
      },
      share: async recording => {
        Console.log2("[story] share recording", recording.uri)
        Ok(true)
      },
    }),
  }
}

// The apps' back camera: it zooms across its lenses (0.5× to 8×, stops at
// 0.5×, 1×, 4×) while the court is framed, and lets a set court go (Reframe).
let withLensZoom = (host: KioskHost.t): KioskHost.t => {
  let zoom = ref(({min: 0.5, max: 8., stops: [0.5, 1., 4.], now: 1.}: KioskHost.cameraZoom))
  {
    ...host,
    start: async options => {
      let lensy = ((camera: KioskHost.camera), (controls: KioskHost.cameraControls)) => (
        {...camera, zoom: zoom.contents.now, courtOnFile: false},
        {...controls, zoom: Some((zoom.contents.min, zoom.contents.max)), zoomStops: zoom.contents.stops},
      )
      let events = {
        ...options.events,
        onCamera: (camera, controls) => {
          let (camera, controls) = lensy(camera, controls)
          options.events.onCamera(camera, controls)
        },
      }
      switch await host.start({...options, events}) {
      | Ok(session) =>
        Ok({
          ...session,
          lensZoom: {
            zoom: async wanted => {
              zoom := {...zoom.contents, now: Math.min(8., Math.max(0.5, wanted))}
              Some(zoom.contents)
            },
            reframe: () => (),
          },
        })
      | Error(e) => Error(e)
      }
    },
  }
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
  // The language choice, kept here only: the story's page stays in English.
  let language = ref(None)
  // A library of four kept clips (stills only), on a device whose clips the
  // labeler takes: one is there already; sending the others takes a moment.
  let poster = "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 9'><rect width='16' height='9' fill='%23234'/></svg>"
  let kept = ref(
    [("a", KioskHost.Sent), ("b", NotSent), ("c", NotSent), ("d", NotSent)]->Array.mapWithIndex((
      (id, labeler),
      i,
    ): KioskHost.keptClip => {
      clip: {
        url: "story:clip-" ++ id,
        view: KioskCourt.DeviceView(""),
        durationSeconds: 8. +. i->Int.toFloat,
        hasAudio: false,
        capturedAt: "10:0" ++ i->Int.toString,
        frameTimes: [],
        debug: None,
        heat: 0.6 +. 0.1 *. i->Int.toFloat,
        createdAt: Date.now() -. i->Int.toFloat *. 60000.,
        poster,
      },
      session: "s1",
      bytes: 4e6,
      exported: false,
      shared: false,
      labeler,
    }),
  )
  let mark = (urls, state) =>
    kept := kept.contents->Array.map(k => urls->Array.includes(k.clip.url) ? {...k, labeler: state} : k)
  let library: KioskHost.library = {
    list: async () => (kept.contents, kept.contents->Array.reduce(0., (sum, k) => sum +. k.bytes)),
    delete: async gone => kept := kept.contents->Array.filter(k => !(gone->Array.some(c => c.url == k.clip.url))),
    labeler: Some({
      who: async (): KioskHost.contributor => {device: Some("0123456789abcdef"), clips: Some(true)},
      send: async clips => {
        let urls = clips->Array.map(c => c.url)
        mark(urls, Queued)
        let _ = setTimeout(() => mark(urls, Sent), 2500)
      },
      problem: () => None,
    }),
  }
  {
    ...BrowserHost.host,
    library: Some(library),
    capabilities: {
      cameraChoice: true,
      captureModes: false,
      testMode: false,
      downloads: false,
      felica: false,
      courtSetup: true,
      cameraControls: true,
      kitchen: true,
      sound: true,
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
    language: Some({
      choice: () => language.contents,
      automatic: async () => "en",
      choose: async choice => language := choice,
    }),
    app: Some({
      info: async () => Some(({version: "1.0.0", build: "42", languages: ["en-US"]}: KioskHost.appInfo)),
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
  ~recorder=false,
  ~lensZoom=false,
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
    let host = recorder ? withRecorder(host) : host
    let host = lensZoom ? withLensZoom(host) : host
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
