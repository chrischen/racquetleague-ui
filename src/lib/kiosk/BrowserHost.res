// The website's kiosk host (KioskHost; apps/HOST.md in the tails repo): the
// camera through getUserMedia, the WebCodecs rolling buffer (CaptureSession),
// and the tails analysis sidecar (Tails) for the court, the live heat
// stream and the Challenge — the session Kiosk.res used to run itself.
open KioskHost

// The ring's timestamps are in the performance.now() domain, so "now" on the
// stream clock is performanceNow.
@val @scope("performance") external performanceNow: unit => float = "now"

let sleep = (ms: int) =>
  Promise.make((resolve, _reject) => {
    let _ = setTimeout(() => resolve(), ms)
  })

let newStreamSessionId = () =>
  "kiosk-" ++ Date.now()->Float.toString ++ "-" ++ Math.random()->Float.toString->String.sliceToEnd(~start=2)

// A stream counts as live for Challenge when it answered this recently (ms).
let streamLiveWindowMs = 15_000.

// How much of the rolling buffer a Challenge analyzes. Analysis cost is
// per-FRAME (decode + detector; BlurBall resizes to 512x288 internally, so
// clip resolution barely matters) — 8s of 60fps is ~480 frames against the
// full ring's ~1200. Long enough to carry the shots either side of a bounce,
// which is what the shot-finder needs to classify it.
let challengeSeconds = 8.

let pad2 = n => n->Int.toString->String.padStart(2, "0")

let timeLabel = () => {
  let now = Date.make()
  pad2(now->Date.getHours) ++ ":" ++ pad2(now->Date.getMinutes)
}

// When a moment of the stream (stream-clock seconds) happened, to the second.
let momentLabel = (streamSeconds: float) => {
  let at = Date.fromTime(Date.now() -. (performanceNow() -. streamSeconds *. 1000.))
  pad2(at->Date.getHours) ++ ":" ++ pad2(at->Date.getMinutes) ++ ":" ++ pad2(at->Date.getSeconds)
}

// A clip's footage as the ring delivered it, by the clip's URL: what
// joinClips lays end to end (sharing GOPs once). Dropped with the clip.
type clipFootage = {
  gops: array<CaptureSession.gop>,
  videoTrack: CaptureSession.videoTrack,
  audioTrack: option<CaptureSession.audioTrack>,
}
let clipFootage: Dict.t<clipFootage> = Dict.make()

// Delay revocation: a download may still be streaming this blob.
let release = (clip: clip) => {
  clipFootage->Dict.delete(clip.url)
  let _ = setTimeout(() => CaptureSession.revokeObjectURL(clip.url), 60_000)
}

// Rally clips laid end to end, in the order they happened; a GOP two rallies
// share is kept once (RallyRecording).
let joinClips = async (clips: array<clip>): result<clip, string> => {
  let footage = clips->Array.filterMap(clip => clipFootage->Dict.get(clip.url)->Option.map(f => (clip, f)))
  let startOf = ((_, f): (clip, clipFootage)) => f.gops->Array.get(0)->Option.mapOr(infinity, gop => gop.startUs)
  let ordered = footage->Array.toSorted((a, b) => startOf(a) -. startOf(b))
  switch ordered->Array.get(0) {
  | _ if footage->Array.length < clips->Array.length =>
    Error(Lingui.UtilString.t`These clips can no longer be joined.`)
  | None => Error(Lingui.UtilString.t`No rallies to join yet.`)
  | Some((first, head)) => {
    let empty = RallyRecording.start(~id="reel", ~videoTrack=head.videoTrack, ~audioTrack=head.audioTrack)
    if !(ordered->Array.every(((_, f)) => empty->RallyRecording.takes(~videoTrack=f.videoTrack))) {
      Error(Lingui.UtilString.t`Rallies filmed in different camera modes cannot be joined.`)
    } else {
      let reel = ordered->Array.reduce(empty, (reel, (_, f)) => reel->RallyRecording.append(f.gops))
      switch await RallyRecording.compile(reel) {
      | Ok(blob) =>
        Ok({
          url: CaptureSession.createObjectURL(blob),
          view: first.view,
          durationSeconds: reel.durationUs /. 1_000_000.,
          hasAudio: head.audioTrack->Option.isSome,
          capturedAt: timeLabel(),
          frameTimes: reel.frameTimes,
          debug: None,
        })
      | Error(message) => Error(message)
      }
    }
  }
  }
}

let clipOf = (result: CaptureSession.clip, ~view, ~frameTimes, ~debug): clip => {
  url: CaptureSession.createObjectURL(result.blob),
  view,
  durationSeconds: result.durationSeconds,
  hasAudio: result.hasAudio,
  capturedAt: timeLabel(),
  frameTimes,
  debug,
  startedAt: Date.now() -. (performanceNow() -. result.startSeconds *. 1000.),
}

// The confirmed court's analysis region for a view and frame size (what the
// sidecar crops a segment or Challenge clip to).
let courtCrop = (~view, ~width, ~height) =>
  KioskCourt.loadStoredPlaced(~view, ~width, ~height)->Option.flatMap(placed =>
    KioskCourt.cropRegion(placed, width, height)
  )

// ── Cameras ─────────────────────────────────────────────────────────────────

// The video mode a camera choice asks for (1080p by default; the camera's own
// frame rate unless one is chosen).
let videoModeOf = (choice: cameraChoice) =>
  switch choice.mode {
  | Some({width, height, fps}) => UserMedia.Native((width, height), Some(fps))
  | None => UserMedia.Native(UserMedia.nativeVideo, None)
  }

// Acquire a stream, degrading gracefully: exact camera with mic → exact
// camera silent → any camera with mic → any camera silent. A denied mic
// must never cost us the video feed, and a vanished camera falls back to
// the system default.
let acquireStream = async (
  devices,
  ~deviceId: option<string>,
  ~wantAudio: bool,
  ~mode=UserMedia.Native(UserMedia.nativeVideo, None),
) => {
  let attempts = {
    let forDevice = wantAudio ? [(deviceId, true), (deviceId, false)] : [(deviceId, false)]
    switch deviceId {
    | Some(_) => forDevice->Array.concat(wantAudio ? [(None, true), (None, false)] : [(None, false)])
    | None => forDevice
    }
  }
  let rec attempt = async index =>
    switch attempts->Array.get(index) {
    | None => None
    | Some((deviceId, audio)) => {
        let acquired = try {
          Some(await devices->UserMedia.getUserMedia(UserMedia.constraintsFor(~deviceId, ~audio, ~mode)))
        } catch {
        | _ => None
        }
        switch acquired {
        | Some(stream) => Some(stream)
        | None => await attempt(index + 1)
        }
      }
    }
  await attempt(0)
}

let cameras = async () =>
  switch UserMedia.mediaDevices->Nullable.toOption {
  | None => []
  | Some(devices) =>
    try {
      let all = await devices->UserMedia.enumerateDevices
      let videoInputs = all->Array.filter(d => d.kind == "videoinput")
      // Device labels stay blank until camera permission has been granted
      // once; grab and immediately release a throwaway stream so the picker
      // can show real names.
      let needsPriming =
        videoInputs->Array.length > 0 && videoInputs->Array.every(d => d.label == "")
      if needsPriming {
        try {
          let primed = await devices->UserMedia.getUserMedia(
            UserMedia.constraintsFor(~deviceId=None, ~mode=BrowserDefault),
          )
          primed->UserMedia.stopAll
          let all = await devices->UserMedia.enumerateDevices
          all->Array.filter(d => d.kind == "videoinput")
        } catch {
        // Permission denied: fall back to the unlabeled list.
        | _ => videoInputs
        }
      } else {
        videoInputs
      }
    } catch {
    | _ => []
    }
  }

// The standard 16:9 modes a camera can be asked for; those its capabilities
// allow (sizes and rates within its ranges), and always the one it runs.
let standardSizes = [(1280, 720), (1920, 1080), (2560, 1440), (3840, 2160)]
let standardRates = [30, 60]

let modesOf = (caps: UserMedia.trackCapabilities, running: cameraMode): array<cameraMode> => {
  let max = (r: option<UserMedia.range>) => r->Option.flatMap(r => r.max)
  let offered = switch (max(caps.width), max(caps.height)) {
  | (Some(w), Some(h)) =>
    standardSizes->Array.flatMap(((width, height)) =>
      Int.toFloat(width) <= w && Int.toFloat(height) <= h
        ? standardRates
          ->Array.filter(fps => max(caps.frameRate)->Option.mapOr(fps == running.fps, m => Int.toFloat(fps) <= m +. 0.5))
          ->Array.map(fps => {width, height, fps})
        : []
    )
  | _ => []
  }
  let all = offered->Array.some(m => m == running) ? offered : offered->Array.concat([running])
  all->Array.toSorted((a, b) =>
    Int.toFloat((a.width * a.height - b.width * b.height) * 1000 + a.fps - b.fps)
  )
}

// What a running stream's camera is set to.
let cameraOf = (stream: UserMedia.t, ~locked: bool): option<camera> =>
  stream
  ->UserMedia.getVideoTracks
  ->Array.get(0)
  ->Option.flatMap(track => {
    let settings = track->UserMedia.getSettings
    switch (settings.width, settings.height) {
    | (Some(width), Some(height)) => {
        let lens = settings.deviceId->Option.getOr("")
        let zoom = settings.zoom->Option.getOr(1.)
        let key = KioskCourt.cameraViewKey(~lens, ~zoom)
        // A camera built into the device moves with it: its court lasts the session.
        let view = switch settings.facingMode {
        | Some(facing) if facing != "" => KioskCourt.DeviceView(key)
        | _ => KioskCourt.CameraView(key)
        }
        Some({
          lens,
          mode: {width, height, fps: settings.frameRate->Option.mapOr(30., Math.round)->Float.toInt},
          zoom,
          locked,
          view,
          courtOnFile: KioskCourt.loadStoredPlaced(~view, ~width, ~height)->Option.isSome,
        })
      }
    | _ => None
    }
  })

// What the running camera can be set to.
let controlsOf = async (stream: UserMedia.t, camera: camera): cameraControls => {
  let caps = stream->UserMedia.getVideoTracks->Array.get(0)->Option.mapOr(({}: UserMedia.trackCapabilities), UserMedia.getCapabilities)
  let devices = await cameras()
  {
    lenses: devices->Array.mapWithIndex((d, i) => {
      id: d.deviceId,
      label: d.label == "" ? "Camera " ++ (i + 1)->Int.toString : d.label,
    }),
    modes: modesOf(caps, camera.mode),
    zoom: switch caps.zoom {
    | Some({min: ?Some(lo), max: ?Some(hi)}) if hi > lo => Some((lo, hi))
    | _ => None
    },
    zoomStops: [],
    lock: [caps.focusMode, caps.exposureMode]->Array.some(modes =>
      modes->Option.mapOr(false, modes => modes->Array.includes("manual"))
    ),
  }
}

let watchCameras = (onChange: unit => unit) =>
  switch UserMedia.mediaDevices->Nullable.toOption {
  | Some(devices) =>
    devices->UserMedia.addDeviceChangeListener(onChange)
    () => devices->UserMedia.removeDeviceChangeListener(onChange)
  | None => () => ()
  }

// ── Saved videos ────────────────────────────────────────────────────────────

// The browser's file picker (the photo library on a phone), opened from the
// tap. The object URL lives until the session that plays it stops.
let pickVideo: unit => promise<option<savedVideo>> = %raw(`() => new Promise((resolve) => {
  const input = document.createElement("input");
  input.type = "file";
  input.accept = "video/*";
  input.onchange = () => {
    const file = input.files && input.files[0];
    resolve(file ? { name: file.name, uri: URL.createObjectURL(file) } : undefined);
  };
  input.oncancel = () => resolve(undefined);
  input.click();
})`)

// A saved video as the camera: a hidden element plays it (muted, real time)
// and draws each frame into a canvas whose capture stream stands in for
// getUserMedia's, so the buffer, the uploads and court setup take it as is.
// No sound: clips from a saved video are silent. Its playback is reported to
// `onPlayback` and run by `controls` (the canvas stream runs on through a
// seek). No slow motion: the canvas stream is stamped as it is drawn, so a
// slowed video would be a slowed game to the buffer and the tracker. A frame
// step moves by the shortest frame gap seen so far.
type videoFeed = {stream: UserMedia.t, controls: KioskHost.videoControls, stop: unit => unit}
let playVideoAsCamera: (
  string,
  unit => unit,
  KioskHost.playback => unit,
) => promise<videoFeed> = %raw(`async (uri, onEnded, onPlayback) => {
  const video = document.createElement("video");
  video.muted = true;
  video.playsInline = true;
  video.preload = "auto";
  // In the DOM and painted: Safari's requestVideoFrameCallback goes silent otherwise.
  video.style.cssText =
    "position:fixed;left:0;bottom:0;width:1px;height:1px;opacity:0.01;pointer-events:none;z-index:-1";
  document.body.appendChild(video);
  video.src = uri;
  try {
    await new Promise((resolve, reject) => {
      video.onloadedmetadata = resolve;
      video.onerror = () => reject(new Error((video.error && video.error.message) || "the video could not be read"));
    });
    if (!video.videoWidth || !video.videoHeight) throw new Error("the file has no picture");
  } catch (error) {
    video.remove();
    throw error;
  }
  const canvas = document.createElement("canvas");
  canvas.width = video.videoWidth;
  canvas.height = video.videoHeight;
  const context = canvas.getContext("2d");
  const stream = canvas.captureStream();
  let stopped = false;
  let frameGap = 1 / 30;
  let lastMediaTime;
  const draw = (_, metadata) => {
    if (stopped) return;
    context.drawImage(video, 0, 0, canvas.width, canvas.height);
    if (metadata && lastMediaTime !== undefined) {
      const gap = metadata.mediaTime - lastMediaTime;
      if (gap > 0.001 && gap < frameGap) frameGap = gap;
    }
    lastMediaTime = metadata && metadata.mediaTime;
    video.requestVideoFrameCallback(draw);
  };
  video.requestVideoFrameCallback(draw);
  video.onended = () => {
    if (!stopped) onEnded();
  };
  const report = () => {
    if (stopped) return;
    onPlayback({
      position: video.currentTime,
      duration: Number.isFinite(video.duration) ? video.duration : 0,
      playing: !video.paused && !video.ended,
    });
  };
  ["timeupdate", "play", "pause", "seeked", "durationchange", "ended"].forEach((name) =>
    video.addEventListener(name, report),
  );
  await video.play();
  return {
    stream,
    controls: {
      play: () => {
        if (video.ended) video.currentTime = 0;
        video.play().catch(() => {});
      },
      pause: () => video.pause(),
      seek: (t) => {
        const end = Number.isFinite(video.duration) ? video.duration : t;
        video.currentTime = Math.max(0, Math.min(t, end));
      },
      step: (frames) => {
        video.pause();
        const end = Number.isFinite(video.duration) ? video.duration : Infinity;
        video.currentTime = Math.max(0, Math.min(video.currentTime + frames * frameGap, end));
      },
      setRate: undefined,
    },
    stop: () => {
      stopped = true;
      video.pause();
      video.removeAttribute("src");
      video.load();
      video.remove();
      stream.getTracks().forEach((track) => track.stop());
    },
  };
}`)

let errorText: exn => string = %raw(`(e) => {
  const v = e && e.RE_EXN_ID ? e._1 : e;
  return (v && v.message) || String(v);
}`)

// ── The court (the sidecar solves and stores it) ────────────────────────────

let court: court = {
  still: None,
  // The page's own live feed: its points are not followed.
  track: None,
  suggest: async frame =>
    switch frame {
    | Some(blob) => await Tails.suggestCourt(blob)
    | None => Error("no camera frame to detect on")
    },
  preview: (~width, ~height, ~corners, ~frame) =>
    Tails.previewKioskCourt(~width, ~height, ~corners, ~frame?),
  confirm: (~width, ~height, ~corners, ~frame) =>
    Tails.setKioskCourt(~width, ~height, ~corners, ~frame?),
  file: Tails.kioskCourtFile,
}

// ── A session ───────────────────────────────────────────────────────────────

let start = async (options: startOptions): result<session, startError> => {
  let events = options.events
  let stream: ref<option<UserMedia.t>> = ref(None)
  // The court view now: a camera's is the running lens at its zoom (another
  // lens or zoom is another view); a saved video's is its own.
  let currentView = () =>
    switch options.source {
    | Camera(_) =>
      stream.contents
      ->Option.flatMap(current => cameraOf(current, ~locked=false))
      ->Option.mapOr(courtView(options.source), c => c.view)
    | SavedVideo(_) => courtView(options.source)
    }
  let clipOf = (result, ~frameTimes, ~debug) => clipOf(result, ~view=currentView(), ~frameTimes, ~debug)
  let courtCrop = (~width, ~height) => courtCrop(~view=currentView(), ~width, ~height)
  // A saved video's player (its feed stands in for the camera stream).
  let videoFeed: ref<option<videoFeed>> = ref(None)
  let capture: ref<option<CaptureSession.t>> = ref(None)
  // The camera choice the stream was opened with, and whether focus/exposure are held.
  let choice = ref(
    switch options.source {
    | Camera(c) => c
    | SavedVideo(_) => defaultCamera
    },
  )
  let locked = ref(false)
  let clippingReady = ref(false)
  // Which ended rallies become clips (the page sets it at once).
  let rules = ref({...defaultAutoRallies, on: false})
  let stopped = ref(false)
  // The live analysis stream: one upload loop per started ring (a live game's
  // tracker runs throughout — bounce reviews need it); a loop exits when
  // `loopRun` moves on.
  let loopRun = ref(0)
  let streamSessionId = ref(newStreamSessionId())
  let streamCursorUs = ref(-1.)
  let streamLiveAt = ref(neg_infinity)
  // The upload in flight, so a Challenge's tail upload never overtakes it (the
  // server skips frames older than the newest it has seen).
  let streamInFlight: ref<option<promise<unit>>> = ref(None)
  // Every heat reading of the current stream (last ~2 min), for the debug
  // record attached to each auto clip.
  let heatHistory: ref<array<heatSample>> = ref([])
  // The rally in play's footage (its review, Auto-Rallies' clip), and where it
  // started in stream time (None: no rally in play).
  let take = ref(RallyTake.empty)
  let inPlayStart: ref<option<float>> = ref(None)
  // The last ended rally's first frame (its review's): between rallies Check
  // call cuts from it through now, while the buffer still holds it.
  let lastRallyStart: ref<option<float>> = ref(None)
  // What a reply asks of the host (cuts, muxes, reviews) runs here, in order,
  // off the upload path.
  let consumers = ref(Promise.resolve())

  let isCurrent = (session: CaptureSession.t) =>
    switch capture.contents {
    | Some(current) => current === session
    | None => false
    }

  // Save EXACTLY the span the server asked for. (Taking "the last N seconds"
  // when the answer arrives appended the reply latency as dead tail and —
  // capped at the ring's 20 s — cut long rallies' starts: the heated moment.)
  // The clip carries a debug record so the review can replay the heat.
  let saveAutoClip = async (session: CaptureSession.t, span: Tails.clipSpan) => {
    let decidedAt = performanceNow() /. 1000.
    switch await session.takeClip(~range=(span.start, span.end)) {
    | Ok(result) => {
        let debug = {
          samples: heatHistory.contents->Array.filter(sample =>
            sample.t >= span.start -. 10. && sample.t <= decidedAt +. 1.
          ),
          requestedStart: span.start,
          requestedEnd: span.end,
          clipStart: result.startSeconds,
          clipEnd: result.startSeconds +. result.durationSeconds,
          decidedAt,
        }
        if result.startSeconds > span.start +. 0.5 {
          Js.Console.warn2(
            "[kiosk] auto-clip start already left the ring:",
            {"requestedStart": span.start, "clipStart": result.startSeconds, "decidedAt": decidedAt},
          )
        }
        events.onRallyClip(clipOf(result, ~frameTimes=result.frameTimes, ~debug=Some(debug)))
      }
    | Error(error) => Js.Console.error2("[kiosk] auto-clip takeClip failed:", error)
    }
  }

  // The analysis of a stretch of the stream (its detections, already sent),
  // in the clip's full frame, opening on `focus` of its bounces.
  let reviewOf = async (
    result: CaptureSession.clip,
    clip: clip,
    ~streamId,
    ~videoTrack: CaptureSession.videoTrack,
    ~focus: array<Tails.bounce> => option<int>,
  ): challenge => {
    let (nativeW, nativeH) = (videoTrack.width, videoTrack.height)
    switch await Tails.challengeStreamAnalysis(
      ~session=streamId,
      ~start=result.startSeconds,
      ~end_=result.startSeconds +. result.durationSeconds,
    ) {
    | Ok(a) => {
        let a = reprojectAnalysis(a, courtCrop(~width=nativeW, ~height=nativeH))
        {
          clip,
          bounces: a.bounces,
          paths: a.paths,
          kitchen: a.kitchen->Option.getOr([]),
          frameW: nativeW,
          frameH: nativeH,
          fps: a.fps,
          error: None,
          focus: focus(a.bounces),
        }
      }
    | Error(message) => {
        clip,
        bounces: [],
        paths: [],
        kitchen: [],
        frameW: nativeW,
        frameH: nativeH,
        fps: 30.,
        error: Some(message),
        focus: None,
      }
    }
  }

  // A rally that ended, with its footage: its review (Check call's rally
  // list) — and, when Auto-Rallies keeps it, a clip of its own with its heat,
  // its footage remembered for joining.
  let keepRally = async (footage: CaptureSession.footage, {rally, gops}: RallyTake.ended, ~streamId) =>
    switch Footage.lay(gops) {
    | None => ()
    | Some(laid) =>
      switch await Footage.clip(~videoTrack=footage.videoTrack, ~audioTrack=footage.audioTrack, laid) {
      | Error(message) => Js.Console.error2("[kiosk] rally clip mux failed:", message)
      | Ok(result) => {
          lastRallyStart := Some(result.startSeconds)
          // Rallies come seconds apart: each is named by when it ended.
          let reviewClip = {...clipOf(result, ~frameTimes=[], ~debug=None), capturedAt: momentLabel(rally.end)}
          events.onRallyReview(
            await reviewOf(result, reviewClip, ~streamId, ~videoTrack=footage.videoTrack, ~focus=lastBounce),
          )
          if rules.contents->keeps(rally.heat) {
            let debug = {
              samples: heatHistory.contents->Array.filter(sample =>
                sample.t >= rally.keep.start -. 10. && sample.t <= performanceNow() /. 1000. +. 1.
              ),
              requestedStart: rally.keep.start,
              requestedEnd: rally.keep.end,
              clipStart: result.startSeconds,
              clipEnd: result.startSeconds +. result.durationSeconds,
              decidedAt: performanceNow() /. 1000.,
            }
            let clip = {...clipOf(result, ~frameTimes=result.frameTimes, ~debug=Some(debug)), heat: rally.heat}
            clipFootage->Dict.set(clip.url, {gops, videoTrack: footage.videoTrack, audioTrack: footage.audioTrack})
            events.onRallyClip(clip)
          }
        }
      }
    }

  // The rallies a reply reports: each one ended reviewed and kept as
  // Auto-Rallies wants; where the rally in play started (Check call's span).
  let keepRallies = async (session: CaptureSession.t, reply: Tails.streamReply, ~streamId) => {
    let rallies = RallyTake.ofReply(reply)
    inPlayStart :=
      reply.rally
      ->Option.flatMap(rally => rally->Js.Nullable.toOption)
      ->Option.map(rally => rally.keep->Option.mapOr(rally.start, keep => keep.start))
    switch take.contents->RallyTake.want(rallies) {
    | None => take := RallyTake.empty
    | Some({fromUs, afterUs}) =>
      switch session.takeGops(~fromUs, ~afterUs) {
      | Error(_) => take := RallyTake.empty
      | Ok(footage) => {
          let (next, ended) = take.contents->RallyTake.step(rallies, ~taken=footage.gops)
          take := next
          for i in 0 to ended->Array.length - 1 {
            await keepRally(footage, ended->Array.getUnsafe(i), ~streamId)
          }
        }
      }
    }
    // Servers before the rally model name only the clip.
    switch (reply.rallies, reply.clip->Js.Nullable.toOption) {
    | (None, Some(span)) if rules.contents.on => await saveAutoClip(session, span)
    | _ => ()
    }
  }

  // Everything a reply asks of the host, in order.
  let consume = async (session: CaptureSession.t, reply: Tails.streamReply, ~streamId) =>
    await keepRallies(session, reply, ~streamId)

  // One segment to the live stream, cropped like a Challenge; acts on the reply.
  let uploadSegment = async (session: CaptureSession.t, seg: CaptureSession.segment) => {
    let crop = courtCrop(~width=seg.segmentWidth, ~height=seg.segmentHeight)
    switch await Tails.streamSegment(
      seg.segmentBlob,
      ~session=streamSessionId.contents,
      ~t0=seg.segmentStartSeconds,
      ~crop,
      ~threshold=Some(rules.contents.minHeat),
    ) {
    | Ok(reply) => {
        streamLiveAt := performanceNow()
        events.onStreamError(None)
        events.onHeat(Some(reply))
        let sample = {
          t: seg.segmentStartSeconds +. seg.segmentDurationSeconds,
          heat: reply.heat,
          avg: reply.avg,
          threshold: reply.threshold,
          hot: reply.phase == "hot",
          exchanges: reply.exchanges,
          speed: reply.speed->Js.Nullable.toOption,
          receivedAt: performanceNow() /. 1000.,
          processingS: reply.processing_s,
        }
        heatHistory :=
          heatHistory.contents
          ->Array.filter(previous => previous.t > sample.t -. 120.)
          ->Array.concat([sample])
        let streamId = streamSessionId.contents
        consumers :=
          consumers.contents
          ->Promise.then(() => consume(session, reply, ~streamId))
          ->Promise.catch(error => {
            Js.Console.error2("[kiosk] stream reply handling failed:", error)
            Promise.resolve()
          })
        true
      }
    | Error(message) => {
        events.onStreamError(Some(message))
        false
      }
    }
  }

  // The auto-clip loop: upload every GOP as it closes. Each upload waits for the
  // previous reply, so a slow server gets longer segments rather than a queue.
  // Restarted (a fresh stream; the ring's backlog is not analysed — the first
  // segment only positions the cursor) whenever auto-clip or the ring changes.
  let runLoop = () => {
    loopRun := loopRun.contents + 1
    let generation = loopRun.contents
    if options.live && clippingReady.contents && !stopped.contents {
      streamSessionId := newStreamSessionId()
      heatHistory := []
      take := RallyTake.empty
      streamCursorUs := -1.
      events.onHeat(None)
      let alive = () => loopRun.contents == generation && !stopped.contents
      let run = async () => {
        let first = ref(true)
        while alive() {
          switch capture.contents {
          | None => await sleep(1000)
          | Some(session) =>
            switch await session.takeSegment(~afterUs=streamCursorUs.contents, ~includeOpen=false) {
            | Error(_) => await sleep(400)
            | Ok(seg) =>
              streamCursorUs := seg.lastGopUs
              if first.contents {
                first := false
              } else {
                let upload = uploadSegment(session, seg)
                streamInFlight := Some(upload->Promise.thenResolve(_ => ()))
                let ok = await upload
                streamInFlight := None
                if !ok {
                  await sleep(2000)
                }
              }
            }
          }
        }
      }
      run()->ignore
    }
  }

  let detachCapture = () => {
    capture.contents->Option.forEach(session => session.stop())
    capture := None
    clippingReady := false
    events.onClippingReady(false)
    events.onStatus(None)
    runLoop()
  }

  // The ring follows the camera stream: it starts with a live session's
  // stream and restarts when the camera switches (the ring cannot mix chunks
  // from two encoder configs).
  let attachCapture = (currentStream: UserMedia.t) => {
    let session = Capture.makeSession(~mode=options.captureMode, ~onStatus=status =>
      events.onStatus(Some(status))
    )
    capture := Some(session)
    let run = async () =>
      switch await session.start(currentStream) {
      | Ok() =>
        if stopped.contents || !isCurrent(session) {
          session.stop()
        } else {
          clippingReady := true
          events.onClippingReady(true)
          runLoop()
        }
      // The kiosk still works without clipping, but say why it is off: log
      // the reason and drop the status so the UI reads "CLIPPING UNAVAILABLE"
      // instead of a buffer stuck at 0s.
      // (A ring stopped while starting — the camera changed, or the session
      // ended — is no failure.)
      | Error(error) => {
          session.stop()
          if isCurrent(session) && !stopped.contents {
            Js.Console.error2("[kiosk] capture session failed to start:", error)
            events.onStatus(None)
          }
        }
      }
    run()->ignore
  }

  // The camera running, reported with what it can be set to.
  let reportCamera = async () =>
    switch (options.source, stream.contents) {
    | (Camera(_), Some(current)) =>
      switch cameraOf(current, ~locked=locked.contents) {
      | Some(camera) => events.onCamera(camera, await controlsOf(current, camera))
      | None => ()
      }
    | _ => ()
    }

  // The view's stored court to the sidecar, which analyses the stream on its
  // one court (a view without one waits for court setup).
  let sendCourt = async () =>
    switch stream.contents->Option.flatMap(current => cameraOf(current, ~locked=false)) {
    | Some({view, mode: {width, height}}) =>
      switch KioskCourt.loadStoredPlaced(~view, ~width, ~height) {
      | Some(placed) => {
          let p = KioskCourt.solvePayload(placed, ~nativeW=width, ~nativeH=height)
          switch await Tails.setKioskCourt(~width=p.width, ~height=p.height, ~corners=p.corners, ~frame=p.frame) {
          | Ok(_) => ()
          | Error(message) => Js.Console.warn2("[kiosk] stored court not sent:", message)
          }
        }
      | None => ()
      }
    | None => ()
    }

  let applyZoom = async (current: UserMedia.t, zoom: float) =>
    switch current->UserMedia.getVideoTracks->Array.get(0) {
    | Some(track) if (track->UserMedia.getCapabilities).zoom->Option.isSome =>
      try {
        await track->UserMedia.applyConstraints({advanced: [{zoom: zoom}]})
      } catch {
      | exn => Js.Console.warn2("[kiosk] zoom not applied:", errorText(exn))
      }
    | _ => ()
    }

  // Lens, mode and zoom. A saved video's session keeps its video (the choice
  // applies to the next live one). A new lens or mode reopens the camera and
  // restarts the ring; a zoom applies to the running camera. Either way the
  // view changes: the stream restarts on its court.
  let setCamera = async (next: cameraChoice) =>
    switch (options.testMode, options.source, stream.contents, UserMedia.mediaDevices->Nullable.toOption) {
    | (true, _, _, _) | (_, SavedVideo(_), _, _) | (_, _, None, _) => Ok()
    | (_, _, Some(_), None) => Error(CameraUnavailable)
    | (_, _, Some(previous), Some(devices)) => {
        let reopen = next.lens != choice.contents.lens || next.mode != choice.contents.mode
        let opened = if reopen {
          switch await acquireStream(devices, ~deviceId=next.lens, ~wantAudio=options.live, ~mode=videoModeOf(next)) {
          | None => Error(CameraUnavailable)
          | Some(fresh) => {
              if options.live {
                detachCapture()
              }
              previous->UserMedia.stopAll
              stream := Some(fresh)
              locked := false
              events.onPreview(Video(fresh))
              Ok(fresh)
            }
          }
        } else {
          Ok(previous)
        }
        switch opened {
        | Error(e) => Error(e)
        | Ok(current) => {
            choice := next
            if reopen || next.zoom != (cameraOf(current, ~locked=false)->Option.mapOr(1., c => c.zoom)) {
              await applyZoom(current, next.zoom)
            }
            await sendCourt()
            if reopen && options.live {
              attachCapture(current)
            } else {
              runLoop() // the same ring, a new view: a fresh stream on its court
            }
            await reportCamera()
            Ok()
          }
        }
      }
    }

  // The court's centre (fractions of the frame), where a court is on file.
  let courtCentre = () =>
    stream.contents
    ->Option.flatMap(current => cameraOf(current, ~locked=false))
    ->Option.flatMap(({view, mode: {width, height}}) =>
      KioskCourt.loadStoredPlaced(~view, ~width, ~height)->Option.flatMap(placed =>
        KioskCourt.cropRegion(placed, width, height)->Option.map(r => {
          UserMedia.x: (Int.toFloat(r.x) +. Int.toFloat(r.width) /. 2.) /. Int.toFloat(width),
          y: (Int.toFloat(r.y) +. Int.toFloat(r.height) /. 2.) /. Int.toFloat(height),
        })
      )
    )

  // Hold focus and exposure — first settled on `point` where the camera takes
  // a point of interest — or let them run again.
  let hold = async (on: bool, point) =>
    switch stream.contents->Option.flatMap(current => current->UserMedia.getVideoTracks->Array.get(0)) {
    | None => Error("no camera")
    | Some(track) => {
        let caps = track->UserMedia.getCapabilities
        let offers = (modes: option<array<string>>, mode) =>
          modes->Option.mapOr(false, modes => modes->Array.includes(mode)) ? Some(mode) : None
        try {
          if on {
            switch (offers(caps.focusMode, "single-shot"), offers(caps.exposureMode, "single-shot")) {
            | (None, None) => ()
            | (focusMode, exposureMode) => {
                await track->UserMedia.applyConstraints({
                  advanced: [{?focusMode, ?exposureMode, pointsOfInterest: ?point->Option.map(p => [p])}],
                })
                await sleep(1200) // let it settle on the point before holding there
              }
            }
            await track->UserMedia.applyConstraints({
              advanced: [{focusMode: ?offers(caps.focusMode, "manual"), exposureMode: ?offers(caps.exposureMode, "manual")}],
            })
          } else {
            await track->UserMedia.applyConstraints({
              advanced: [
                {
                  focusMode: ?offers(caps.focusMode, "continuous"),
                  exposureMode: ?offers(caps.exposureMode, "continuous"),
                },
              ],
            })
          }
          locked := on
          await reportCamera()
          Ok()
        } catch {
        | exn => Error(errorText(exn))
        }
      }
    }

  // The lock aims at the court's centre; a tap on the picture at its point.
  let lockFocus = on => hold(on, on ? courtCentre() : None)
  let focusAt = (x, y) => hold(true, Some({UserMedia.x: x, y}))

  let setAutoRallies = (next: autoRallies) => rules := next

  let takeClip = async () =>
    switch capture.contents {
    | None => Error(NothingBuffered)
    | Some(session) =>
      switch await session.takeClip() {
      | Ok(result) => {
          let clip = clipOf(result, ~frameTimes=result.frameTimes, ~debug=None)
          // Its footage too, so it can join others into one video.
          let endUs = RallyTake.us(result.startSeconds +. result.durationSeconds)
          switch session.takeGops(~fromUs=RallyTake.us(result.startSeconds), ~afterUs=neg_infinity) {
          | Ok(footage) =>
            clipFootage->Dict.set(
              clip.url,
              {
                gops: footage.gops->Array.filter(gop => gop.startUs < endUs),
                videoTrack: footage.videoTrack,
                audioTrack: footage.audioTrack,
              },
            )
          | Error(_) => ()
          }
          Ok(clip)
        }
      | Error(error) => {
          Js.Console.error2("[kiosk] takeClip failed:", error)
          Error(ClipFailed("takeClip failed"))
        }
      }
    }

  // Challenge: freeze the buffer into a clip, analyse it on the sidecar, and
  // return its ground bounces. The clip is reviewable even when analysis
  // fails (the error rides along).
  let challenge = async () =>
    if options.testMode {
      // Fixed test clip: fetch it for playback, analyze it BY NAME on the
      // server (it already holds the file — nothing to upload).
      switch await Tails.fetchTestClip() {
      | Ok(blobData) => {
          let url = CaptureSession.createObjectURL(blobData)
          let duration = await Tails.urlDuration(url)
          let analysis = await Tails.testChallengeAnalysis()
          let clip = {
            url,
            view: currentView(),
            durationSeconds: duration,
            hasAudio: false,
            capturedAt: timeLabel(),
            // A test clip has no capture timeline of its own: the server's
            // per-frame timestamps of the same file map analysis time onto
            // the video. Without them the overlay assumed analysis time IS
            // video time and trailed the ball (measured: 0.30 s by 15 s on a
            // 14-18 ms variable-rate export analysed at 58.84 fps).
            frameTimes: switch analysis {
            | Ok(a) => a.frameTimes
            | Error(_) => []
            },
            debug: None,
          }
          let (bounces, paths, frameW, frameH, fps, error) = switch analysis {
          | Ok(a) => (a.bounces, a.paths, a.width, a.height, a.fps, None)
          | Error(message) => ([], [], 1920, 1080, 30., Some(message))
          }
          Ok({clip, bounces, paths, kitchen: [], frameW, frameH, fps, error, focus: None})
        }
      | Error(message) => {
          Js.Console.error2("[kiosk] test clip fetch failed:", message)
          Error(TestClipMissing(message))
        }
      }
    } else {
      switch capture.contents {
      | None => Error(ChallengeClipFailed)
      | Some(session) =>
        // With auto-clip streaming, the server has already detected the
        // buffer: send only the not-yet-uploaded tail (after any upload in
        // flight, never overtaking it) and answer from the stream.
        let streamLive = performanceNow() -. streamLiveAt.contents < streamLiveWindowMs
        if streamLive {
          switch streamInFlight.contents {
          | Some(pending) => await pending
          | None => ()
          }
          switch await session.takeSegment(~afterUs=streamCursorUs.contents, ~includeOpen=true) {
          | Ok(seg) => {
              let _ = await uploadSegment(session, seg)
            }
          | Error(_) => ()
          }
        }
        // The rally in play from its start (Check call's rally); between
        // rallies the last one from its start, through now, while the buffer
        // holds it (a cut starting later than asked has lost it); else the
        // last seconds.
        let inPlay = inPlayStart.contents
        let lastSeconds = () => session.takeClip(~seconds=challengeSeconds)
        let (cut, rallyStart) = switch (inPlay, lastRallyStart.contents) {
        | (Some(start), _) => (await session.takeClip(~range=(start, performanceNow() /. 1000.)), inPlay)
        | (None, Some(start)) =>
          switch await session.takeClip(~range=(start, performanceNow() /. 1000.)) {
          | Ok(result) if result.startSeconds <= start +. 1e-6 => (Ok(result), Some(start))
          | _ => (await lastSeconds(), None)
          }
        | (None, None) => (await lastSeconds(), None)
        }
        switch cut {
        | Ok(result) => {
            // Stream answers are in real seconds from the clip's start: an
            // empty frame table is the identity timeline.
            let clip = clipOf(result, ~frameTimes=streamLive ? [] : result.frameTimes, ~debug=None)
            // Crop to the court's analysis region (the same rectangle the
            // calibration was sent in) before upload; the full clip stays
            // for playback and the results are shifted back afterwards.
            let (nativeW, nativeH) = switch result.encoded {
            | Some(enc) => (enc.width, enc.height)
            | None => (1920, 1080)
            }
            let crop =
              result.encoded->Option.flatMap(enc => courtCrop(~width=enc.width, ~height=enc.height))
            let (bounces, paths, frameW, frameH, fps, error) = if streamLive {
              switch await Tails.challengeStreamAnalysis(
                ~session=streamSessionId.contents,
                ~start=result.startSeconds,
                ~end_=result.startSeconds +. result.durationSeconds,
              ) {
              | Ok(a) => {
                  let a = reprojectAnalysis(a, crop)
                  (a.bounces, a.paths, nativeW, nativeH, a.fps, None)
                }
              | Error(message) => ([], [], nativeW, nativeH, 30., Some(message))
              }
            } else {
              let analysisBlob = switch (crop, result.encoded) {
              | (Some(rect), Some(enc)) => await ClipCrop.crop(enc, rect)
              | _ => Ok(result.blob)
              }
              switch analysisBlob {
              | Error(message) => ([], [], nativeW, nativeH, 30., Some("crop failed: " ++ message))
              | Ok(blob) =>
                switch await Tails.challengeBounces(blob) {
                | Ok((_upload, a)) => {
                    let a = reprojectAnalysis(a, crop)
                    (a.bounces, a.paths, nativeW, nativeH, a.fps, None)
                  }
                | Error(message) => ([], [], nativeW, nativeH, 30., Some(message))
                }
              }
            }
            Ok({
              clip,
              bounces,
              paths,
              kitchen: [],
              frameW,
              frameH,
              fps,
              error,
              focus: rallyStart->Option.flatMap(_ => lastBounce(bounces)),
            })
          }
        | Error(error) => {
            Js.Console.error2("[kiosk] challenge takeClip failed:", error)
            Error(ChallengeClipFailed)
          }
        }
      }
    }

  let stop = () => {
    stopped := true
    loopRun := loopRun.contents + 1
    capture.contents->Option.forEach(session => session.stop())
    capture := None
    videoFeed.contents->Option.forEach(feed => feed.stop())
    videoFeed := None
    switch options.source {
    | SavedVideo({uri}) => CaptureSession.revokeObjectURL(uri)
    | Camera(_) => stream.contents->Option.forEach(UserMedia.stopAll)
    }
    stream := None
  }

  let session = {
    setCamera,
    lockFocus,
    focusAt,
    // No motion sensing here: a page cannot tell a moved device (DeviceMotion
    // needs a prompt on iOS) — the apps do.
    courtChecked: () => (),
    setAutoRallies,
    // No people model in a page: no kitchen contacts (`capabilities.kitchen`).
    setKitchen: _ => (),
    // A page's clips are the camera's picture alone (`capabilities.sound`).
    setSound: _ => (),
    takeClip,
    challenge,
    video: None,
    zoom: None,
    stop,
  }
  // The feed is up: show it and, in a live game, start the ring on it.
  let begin = (first: UserMedia.t) => {
    stream := Some(first)
    events.onPreview(Video(first))
    if options.live {
      attachCapture(first)
    }
    let report = async () => {
      if choice.contents.zoom != 1. {
        await applyZoom(first, choice.contents.zoom)
      }
      if options.live {
        await sendCourt()
      }
      await reportCamera()
    }
    report()->ignore
    Ok(session)
  }
  switch (options.testMode, options.source) {
  // No camera required: the placeholder court renders, the buffer stays
  // empty, and Challenge uses the server's fixed test clip.
  | (true, _) => {
      events.onPreview(NoFeed)
      Ok(session)
    }
  | (false, SavedVideo({uri})) =>
    switch await playVideoAsCamera(uri, () => events.onVideoEnded(), events.onPlayback) {
    | feed => {
        videoFeed := Some(feed)
        begin(feed.stream)->Result.map(session => {...session, video: Some(feed.controls)})
      }
    | exception exn => {
        CaptureSession.revokeObjectURL(uri)
        Error(VideoUnreadable(errorText(exn)))
      }
    }
  | (false, Camera(wanted)) =>
    switch UserMedia.mediaDevices->Nullable.toOption {
    | None => Error(CameraUnavailable)
    | Some(devices) =>
      switch await acquireStream(devices, ~deviceId=wanted.lens, ~wantAudio=options.live, ~mode=videoModeOf(wanted)) {
      | None => Error(CameraUnavailable)
      | Some(first) => begin(first)
      }
    }
  }
}

// The analysis sidecar answering, and the court stored in this browser.
let health = async (): health => {
  service: (await Tails.healthz())->Result.map(() => {version: None, devAttest: false}),
  court: switch KioskCourt.storedFrameSize(~view=KioskCourt.CameraView("")) {
  | Some((width, height)) => CourtOnFile({width, height})
  | None => NoCourt
  },
}

// The Web Share API with the clip as a file (Safari, mobile browsers); None
// where the browser cannot share files (most desktop browsers).
let prepareShare: clip => promise<option<unit => promise<bool>>> = %raw(`async (clip) => {
  if (typeof navigator === "undefined" || !navigator.canShare) return undefined;
  try {
    const blob = await (await fetch(clip.url)).blob();
    const file = new File([blob], "courtside-rally.mp4", { type: blob.type || "video/mp4" });
    if (!navigator.canShare({ files: [file] })) return undefined;
    return async () => {
      try {
        await navigator.share({ files: [file] });
        return true;
      } catch (_) {
        return false;
      }
    };
  } catch (_) {
    return undefined;
  }
}`)

let host: t = {
  capabilities: {
    cameraChoice: true,
    captureModes: true,
    testMode: true,
    downloads: true,
    felica: true,
    courtSetup: true,
    cameraControls: true,
    kitchen: false,
    sound: false,
  },
  health,
  tracker: None,
  cameras,
  watchCameras,
  court,
  start,
  release,
  pickVideo: Some(pickVideo),
  prepareShare,
  joinClips,
  deviceExport: None,
  kiosk: None,
  library: None,
  privacy: None,
  language: None,
  app: None,
  videoProcess: None,
  recorder: None,
}
