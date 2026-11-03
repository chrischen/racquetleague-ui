// The rally recording: each rally's footage kept as a PART (its encoded bytes
// in one Blob — which the browser may page to disk — and an index of its
// chunks), and the parts laid end to end into one MP4 when the recording is
// opened or saved. Dead time is cut by construction: each part starts where
// the previous one ended.
//
// The output streams into Blob pieces (no fast start: the metadata goes at the
// end), so compiling an hour of rallies never holds the file in one buffer.

import { loadMediabunny, type MuxAudioConfig, type MuxChunk, type MuxVideoConfig } from "./muxLoader";

export type PartChunk = {
  offset: number; // byte offset of its data in the part's Blob
  length: number;
  timestampUs: number; // on the part's own timeline (its first keyframe = 0)
  durationUs: number;
  isKey: boolean;
};

export type RecordingPart = {
  bytes: Blob;
  video: PartChunk[];
  audio: PartChunk[];
  durationUs: number;
};

// A part from a rally's chunks, already rebased onto its own timeline.
export function packPart(video: MuxChunk[], audio: MuxChunk[], durationUs: number): RecordingPart {
  let offset = 0;
  const index = (chunks: MuxChunk[]): PartChunk[] =>
    chunks.map((chunk) => {
      const entry = {
        offset,
        length: chunk.bytes.byteLength,
        timestampUs: chunk.timestampUs,
        durationUs: chunk.durationUs,
        isKey: chunk.isKey,
      };
      offset += chunk.bytes.byteLength;
      return entry;
    });
  const videoIndex = index(video);
  const audioIndex = index(audio);
  const bytes = new Blob([...video, ...audio].map((chunk) => chunk.bytes as BlobPart));
  return { bytes, video: videoIndex, audio: audioIndex, durationUs };
}

// Collects a StreamTarget's writes as Blob pieces. Writes are sequential but
// for patches over what was already written (the mdat size, at finalize),
// which replace those bytes in place.
class BlobPieces {
  private pieces: { position: number; blob: Blob }[] = [];
  private size = 0;

  write(data: Uint8Array, position: number) {
    const blob = new Blob([data as BlobPart]);
    const end = position + data.byteLength;
    if (position >= this.size) {
      if (position > this.size) throw new Error(`recording write leaves a hole at ${this.size}`);
      this.pieces.push({ position, blob });
      this.size = end;
      return;
    }
    const kept: { position: number; blob: Blob }[] = [];
    for (const piece of this.pieces) {
      const pieceEnd = piece.position + piece.blob.size;
      if (pieceEnd <= position || piece.position >= end) {
        kept.push(piece);
        continue;
      }
      if (piece.position < position) {
        kept.push({ position: piece.position, blob: piece.blob.slice(0, position - piece.position) });
      }
      if (pieceEnd > end) {
        kept.push({ position: end, blob: piece.blob.slice(end - piece.position) });
      }
    }
    kept.push({ position, blob });
    kept.sort((a, b) => a.position - b.position);
    this.pieces = kept;
    this.size = Math.max(this.size, end);
  }

  blob(): Blob {
    return new Blob(
      this.pieces.map((piece) => piece.blob),
      { type: "video/mp4" },
    );
  }
}

// The parts laid end to end as one MP4: part k starts where part k-1 ended.
export async function compileRecording(
  video: MuxVideoConfig,
  audio: MuxAudioConfig | undefined,
  parts: RecordingPart[],
): Promise<Blob> {
  const { Output, Mp4OutputFormat, StreamTarget, EncodedVideoPacketSource, EncodedAudioPacketSource, EncodedPacket } =
    await loadMediabunny();
  const pieces = new BlobPieces();
  const writable = new WritableStream<{ type: "write"; data: Uint8Array; position: number }>({
    write: (chunk) => pieces.write(chunk.data, chunk.position),
  });
  const output = new Output({
    format: new Mp4OutputFormat({ fastStart: false }),
    target: new StreamTarget(writable),
  });
  const videoSource = new EncodedVideoPacketSource("avc");
  output.addVideoTrack(videoSource);
  const withAudio = audio !== undefined && parts.some((part) => part.audio.length > 0);
  const audioSource = withAudio && audio ? new EncodedAudioPacketSource(audio.containerCodec) : null;
  if (audioSource) output.addAudioTrack(audioSource);
  await output.start();

  const videoMeta = {
    decoderConfig: {
      codec: video.codec,
      codedWidth: video.width,
      codedHeight: video.height,
      description: video.description,
    },
  };
  const audioMeta = audio
    ? {
        decoderConfig: {
          codec: audio.codec,
          sampleRate: audio.sampleRate,
          numberOfChannels: audio.numberOfChannels,
          description: audio.description,
        },
      }
    : undefined;

  let baseUs = 0;
  let firstVideo = true;
  let firstAudio = true;
  for (const part of parts) {
    const bytes = new Uint8Array(await part.bytes.arrayBuffer());
    const packet = (chunk: PartChunk) =>
      new EncodedPacket(
        bytes.subarray(chunk.offset, chunk.offset + chunk.length),
        chunk.isKey ? "key" : "delta",
        (baseUs + chunk.timestampUs) / 1e6,
        Math.max(0, chunk.durationUs) / 1e6,
      );
    // Interleaved by time, so the muxer never holds a whole part waiting for
    // the other track.
    let a = 0;
    for (const chunk of part.video) {
      while (audioSource && a < part.audio.length && part.audio[a].timestampUs <= chunk.timestampUs) {
        await audioSource.add(packet(part.audio[a]), firstAudio ? audioMeta : undefined);
        firstAudio = false;
        a++;
      }
      await videoSource.add(packet(chunk), firstVideo ? videoMeta : undefined);
      firstVideo = false;
    }
    while (audioSource && a < part.audio.length) {
      await audioSource.add(packet(part.audio[a]), firstAudio ? audioMeta : undefined);
      firstAudio = false;
      a++;
    }
    baseUs += part.durationUs;
  }
  await output.finalize(); // closes the stream
  return pieces.blob();
}
