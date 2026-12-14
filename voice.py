"""Decode bounded Telegram voice notes in memory. No remote transcription."""
import io
import json
import sys

MAX_BYTES = 5_000_000
MAX_SECONDS = 120


def load_model(prepare=False):
    from faster_whisper import WhisperModel

    return WhisperModel("small", device="cpu", compute_type="int8",
                        local_files_only=not prepare, cpu_threads=4)


def decode(payload):
    if not payload.startswith(b"OggS") or len(payload) > MAX_BYTES:
        raise ValueError("Invalid voice note")
    import av
    import numpy as np

    chunks = []
    samples = 0
    with av.open(io.BytesIO(payload), format="ogg") as source:
        track = source.streams.audio[0]
        if track.codec_context.name not in ("opus", "libopus"):
            raise ValueError("Opus required")
        resampler = av.AudioResampler(format="s16", layout="mono", rate=16000)
        for frame in source.decode(track):
            for mono in resampler.resample(frame):
                samples += mono.samples
                if samples > 16000 * MAX_SECONDS:
                    raise ValueError("Recording too long")
                chunks.append(mono.to_ndarray().reshape(-1))
    if not chunks:
        raise ValueError("Empty recording")
    return np.concatenate(chunks).astype(np.float32) / 32768.0


def transcribe(payload):
    audio = decode(payload)
    segments, _ = load_model().transcribe(audio, beam_size=3, vad_filter=True,
                                          condition_on_previous_text=False)
    text = "".join(segment.text for segment in segments).strip()
    if not text or len(text.encode("utf-16-le")) > 7200:
        raise ValueError("Invalid transcript length")
    return text


if __name__ == "__main__":
    if sys.argv[1:] == ["--prepare"]:
        load_model(prepare=True)
    else:
        try:
            print(json.dumps({"text": transcribe(sys.stdin.buffer.read(MAX_BYTES + 1))}))
        except Exception:
            print(json.dumps({"error": "voiceError"}))
            sys.exit(1)
