#!/usr/bin/env python3
"""Deterministically generate chime WAV assets and a 1s silent WAV for iOS."""

from __future__ import annotations

import math
import os
import struct
import wave
from pathlib import Path

SAMPLE_RATE = 44100
CHANNELS = 1
SAMPLE_WIDTH = 2  # 16-bit PCM
MAX_INT16 = 32767


def _clamp_sample(value: float) -> int:
    scaled = int(round(max(-1.0, min(1.0, value)) * MAX_INT16))
    return max(-32768, min(MAX_INT16, scaled))


def _write_wav(path: Path, samples: list[float]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    pcm = struct.pack(f"<{len(samples)}h", *(_clamp_sample(s) for s in samples))
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(CHANNELS)
        wf.setsampwidth(SAMPLE_WIDTH)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm)


def _generate_tone(
    freq_hz: float,
    duration_s: float,
    amplitude: float,
    attack_s: float = 0.005,
    decay_rate: float = 0.0,
    release_s: float = 0.01,
    harmonics: tuple[tuple[float, float, float], ...] = ((1.0, 1.0, 0.0),),
) -> list[float]:
    total = int(round(duration_s * SAMPLE_RATE))
    attack_n = max(1, int(round(attack_s * SAMPLE_RATE)))
    release_n = max(1, int(round(release_s * SAMPLE_RATE)))
    out: list[float] = []
    for i in range(total):
        t = i / SAMPLE_RATE
        env = 1.0
        if i < attack_n:
            env *= i / attack_n
        if decay_rate > 0.0:
            env *= math.exp(-decay_rate * t)
        if i >= total - release_n:
            env *= (total - 1 - i) / max(1, release_n)
        val = 0.0
        for ratio, gain, h_decay in harmonics:
            h_env = math.exp(-h_decay * t) if h_decay > 0.0 else 1.0
            val += gain * h_env * math.sin(2.0 * math.pi * (freq_hz * ratio) * t)
        out.append(amplitude * env * val)
    return out


def _silence(duration_s: float) -> list[float]:
    return [0.0] * int(round(duration_s * SAMPLE_RATE))


def generate_time_signal() -> list[float]:
    """Japanese time signal style: pi - pi - poon (~1.25s)."""
    samples: list[float] = []
    samples.extend(
        _generate_tone(
            freq_hz=440.0,
            duration_s=0.12,
            amplitude=0.72,
            attack_s=0.005,
            decay_rate=4.5,
            release_s=0.012,
            harmonics=((1.0, 1.0, 0.0), (2.0, 0.08, 12.0)),
        )
    )
    samples.extend(_silence(0.23))
    samples.extend(
        _generate_tone(
            freq_hz=440.0,
            duration_s=0.12,
            amplitude=0.72,
            attack_s=0.005,
            decay_rate=4.5,
            release_s=0.012,
            harmonics=((1.0, 1.0, 0.0), (2.0, 0.08, 12.0)),
        )
    )
    samples.extend(_silence(0.23))
    samples.extend(
        _generate_tone(
            freq_hz=880.0,
            duration_s=0.50,
            amplitude=0.78,
            attack_s=0.005,
            decay_rate=3.8,
            release_s=0.025,
            harmonics=((1.0, 1.0, 0.0), (2.0, 0.12, 9.0)),
        )
    )
    samples.extend(_silence(0.05))
    return samples


def generate_soft_bell() -> list[float]:
    """Warm bell on D5 (587.33 Hz) with natural overtone decay (~1.10s)."""
    return _generate_tone(
        freq_hz=587.33,
        duration_s=1.10,
        amplitude=0.62,
        attack_s=0.006,
        decay_rate=3.4,
        release_s=0.04,
        harmonics=(
            (1.0, 1.0, 0.0),
            (2.0, 0.34, 4.2),
            (3.0, 0.14, 7.5),
        ),
    )


def generate_two_tone() -> list[float]:
    """Soft two-tone chime: E5 (659.25 Hz) -> C5 (523.25 Hz) (~1.00s)."""
    first = _generate_tone(
        freq_hz=659.25,
        duration_s=0.38,
        amplitude=0.60,
        attack_s=0.006,
        decay_rate=4.6,
        release_s=0.025,
        harmonics=(
            (1.0, 1.0, 0.0),
            (2.0, 0.25, 6.0),
            (3.0, 0.08, 9.0),
        ),
    )
    second = _generate_tone(
        freq_hz=523.25,
        duration_s=0.62,
        amplitude=0.62,
        attack_s=0.006,
        decay_rate=3.6,
        release_s=0.04,
        harmonics=(
            (1.0, 1.0, 0.0),
            (2.0, 0.28, 5.0),
            (3.0, 0.10, 8.0),
        ),
    )
    total = int(round(1.00 * SAMPLE_RATE))
    overlap_start = int(round(0.32 * SAMPLE_RATE))
    samples = [0.0] * total
    for i, s in enumerate(first):
        if i < total:
            samples[i] += s
    for i, s in enumerate(second):
        idx = overlap_start + i
        if idx < total:
            samples[idx] += s
    peak = max((abs(s) for s in samples), default=1.0)
    if peak > 0.92:
        scale = 0.92 / peak
        samples = [s * scale for s in samples]
    return samples


def main() -> None:
    root = Path(__file__).resolve().parent.parent
    android_raw = root / "android" / "app" / "src" / "main" / "res" / "raw"
    ios_sounds = root / "ios" / "Runner" / "Sounds"

    chimes = {
        "chime_time_signal.wav": generate_time_signal(),
        "chime_soft_bell.wav": generate_soft_bell(),
        "chime_two_tone.wav": generate_two_tone(),
    }

    for filename, samples in chimes.items():
        _write_wav(android_raw / filename, samples)
        _write_wav(ios_sounds / filename, samples)

    _write_wav(ios_sounds / "silence_1s.wav", _silence(1.00))

    print(f"Generated chimes in {android_raw} and {ios_sounds}{os.linesep}")


if __name__ == "__main__":
    main()
