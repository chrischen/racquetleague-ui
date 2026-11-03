// Kept footage — whole GOPs taken off the ring while play went on — as a clip
// (a rally longer than the ring, auto-clipped whole) or a rally recording's part.

// The GOPs' chunks on their own timeline: the first keyframe at 0.
type laid = {
  video: array<CaptureSession.encodedChunk>,
  audio: array<CaptureSession.encodedChunk>,
  startUs: float, // the first keyframe on the stream clock
  durationUs: float,
}

let lay = (gops: array<CaptureSession.gop>): option<laid> =>
  switch (gops->Array.get(0), gops->Array.last) {
  | (Some(first), Some(last)) => {
      let rebase = (chunk: CaptureSession.encodedChunk) => {
        ...chunk,
        timestampUs: chunk.timestampUs -. first.startUs,
      }
      Some({
        video: gops->Array.flatMap(gop => gop.video)->Array.map(rebase),
        audio: gops->Array.flatMap(gop => gop.audio)->Array.map(rebase),
        startUs: first.startUs,
        durationUs: last.endUs -. first.startUs,
      })
    }
  | _ => None
  }

let videoConfig = (track: CaptureSession.videoTrack): MuxBindings.muxVideoConfig => {
  codec: track.codec,
  width: track.width,
  height: track.height,
  description: ?track.description,
}

let audioConfig = (track: CaptureSession.audioTrack): MuxBindings.muxAudioConfig => {
  containerCodec: track.containerCodec,
  codec: track.codec,
  sampleRate: track.sampleRate,
  numberOfChannels: track.numberOfChannels,
  description: ?track.description,
}

// The laid footage muxed into a standalone MP4, as takeClip returns one.
let clip = async (
  ~videoTrack: CaptureSession.videoTrack,
  ~audioTrack: option<CaptureSession.audioTrack>,
  laid: laid,
): result<CaptureSession.clip, string> => {
  let audio = laid.audio->Array.length > 0 ? audioTrack->Option.map(audioConfig) : None
  switch await MuxBindings.muxClip(
    ~video=videoConfig(videoTrack),
    ~videoChunks=laid.video,
    ~audio,
    ~audioChunks=audio->Option.isSome ? laid.audio : [],
  ) {
  | Ok(blob) =>
    Ok({
      CaptureSession.blob,
      mimeType: "video/mp4",
      durationSeconds: laid.durationUs /. 1_000_000.,
      hasAudio: audio->Option.isSome,
      encoded: Some({
        codec: videoTrack.codec,
        width: videoTrack.width,
        height: videoTrack.height,
        description: videoTrack.description,
        chunks: laid.video,
      }),
      frameTimes: laid.video->Array.map(chunk => chunk.timestampUs /. 1_000_000.),
      startSeconds: laid.startUs /. 1_000_000.,
    })
  | Error(message) => Error(message)
  }
}

// The laid footage as a recording part.
let part = (laid: laid): MuxBindings.recordingPart =>
  MuxBindings.packPart(laid.video, laid.audio, laid.durationUs)
