// A Record Rallies run (KioskHost.recording) as a host keeps it: each ended
// rally's footage as a part, laid end to end into one video when it is opened.

type t = {
  id: string,
  videoTrack: CaptureSession.videoTrack,
  audioTrack: option<CaptureSession.audioTrack>,
  parts: array<MuxBindings.recordingPart>,
  rallies: int,
  durationUs: float,
  // Every frame's time in the video (seconds), for frame-exact playback.
  frameTimes: array<float>,
  // The newest keyframe recorded: rallies close together share GOPs, which
  // the recording keeps once.
  lastKeyUs: float,
}

let start = (~id, ~videoTrack, ~audioTrack) => {
  id,
  videoTrack,
  audioTrack,
  parts: [],
  rallies: 0,
  durationUs: 0.,
  frameTimes: [],
  lastKeyUs: neg_infinity,
}

// Whether footage of these tracks can join it (a camera switch cannot).
let takes = (recording: t, ~videoTrack: CaptureSession.videoTrack) =>
  recording.videoTrack.codec == videoTrack.codec &&
  recording.videoTrack.width == videoTrack.width &&
  recording.videoTrack.height == videoTrack.height

// The recording with a rally's footage after it.
let append = (recording: t, gops: array<CaptureSession.gop>): t => {
  let fresh = gops->Array.filter(gop => gop.startUs > recording.lastKeyUs)
  let rallies = gops->Array.length > 0 ? recording.rallies + 1 : recording.rallies
  switch (Footage.lay(fresh), fresh->Array.last) {
  | (Some(laid), Some(newest)) => {
      ...recording,
      parts: recording.parts->Array.concat([Footage.part(laid)]),
      rallies,
      durationUs: recording.durationUs +. laid.durationUs,
      frameTimes: recording.frameTimes->Array.concat(
        laid.video->Array.map(chunk => (recording.durationUs +. chunk.timestampUs) /. 1_000_000.),
      ),
      lastKeyUs: newest.startUs,
    }
  | _ => {...recording, rallies}
  }
}

// The video of it so far.
let compile = (recording: t) =>
  MuxBindings.compileRecording(
    ~video=Footage.videoConfig(recording.videoTrack),
    ~audio=recording.audioTrack->Option.map(Footage.audioConfig),
    ~parts=recording.parts,
  )
