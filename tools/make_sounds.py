"""Make every sound of the game from scratch, as WAV files.

Usage:
    python3 tools/make_sounds.py assets/sounds

Needs numpy and scipy. Nothing is recorded or downloaded: each sound is noise
and tones shaped here, so the game owns all of them. Each sound draws its chance
from its own name, so it comes out the same every time, whatever else is added
or taken away. Loops end where they begin, so they can repeat without a click.
"""

from __future__ import annotations

import sys
import wave
import zlib
from pathlib import Path
from typing import Callable

import numpy as np
from scipy import signal

RATE = 44100
rng = np.random.default_rng()


# ---------------------------------------------------------------- building blocks


def seconds(length: float) -> np.ndarray:
    return np.arange(round(length * RATE)) / RATE


def noise(length: float) -> np.ndarray:
    return rng.standard_normal(round(length * RATE))


def band(x: np.ndarray, low: float | None, high: float | None, order: int = 2) -> np.ndarray:
    """Butterworth filter: high-pass above `low`, low-pass below `high`."""
    if low and high:
        sos = signal.butter(order, [low, high], "bandpass", fs=RATE, output="sos")
    elif low:
        sos = signal.butter(order, low, "highpass", fs=RATE, output="sos")
    else:
        sos = signal.butter(order, high, "lowpass", fs=RATE, output="sos")
    return signal.sosfilt(sos, x)


def pink(length: float) -> np.ndarray:
    """Noise with equal energy per octave, like most sounds of water."""
    n = round(length * RATE)
    spectrum = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1 / RATE)
    spectrum[1:] /= np.sqrt(f[1:])
    spectrum[0] = 0
    out = np.fft.irfft(spectrum, n)
    return out / np.std(out)


def envelope(t: np.ndarray, attack: float, decay: float) -> np.ndarray:
    """Rises in `attack` seconds, then dies away exponentially."""
    rise = np.clip(t / max(attack, 1e-4), 0, 1)
    return rise * np.exp(-np.maximum(t - attack, 0) / decay)


def place(into: np.ndarray, sound: np.ndarray, at: float, loop: bool = False) -> None:
    """Add `sound` starting at second `at`; in a loop it wraps round to the start."""
    start = int(at * RATE)
    if loop:
        index = (start + np.arange(len(sound))) % len(into)
        np.add.at(into, index, sound)
    else:
        end = min(len(into), start + len(sound))
        into[start:end] += sound[: end - start]


def glide(t: np.ndarray, pitch: np.ndarray) -> np.ndarray:
    """A tone whose pitch (Hz, one value per sample) changes smoothly."""
    return np.sin(2 * np.pi * np.cumsum(pitch) / RATE)


def resonance(t: np.ndarray, modes: list[tuple[float, float, float]]) -> np.ndarray:
    """Ringing of a hard object: (frequency, loudness, seconds to fade) each."""
    out = np.zeros_like(t)
    for freq, loud, fade in modes:
        out += loud * np.sin(2 * np.pi * freq * t + rng.uniform(0, 6.28)) * np.exp(-t / fade)
    return out


def drop(pitch: float, length: float = 0.05) -> np.ndarray:
    """One small drop hitting water: a short tone that slides up."""
    t = seconds(length)
    rise = pitch * (1 + 1.6 * t / length)
    return glide(t, rise) * envelope(t, 0.002, length * 0.25)


def bubble(pitch: float) -> np.ndarray:
    """An air bubble: its note rises as it shrinks."""
    length = rng.uniform(0.02, 0.06)
    t = seconds(length)
    return glide(t, pitch * (1 + 2.2 * t / length)) * envelope(t, 0.001, length * 0.3)


def loop_seam(x: np.ndarray, overlap: float) -> np.ndarray:
    """Fold the extra `overlap` seconds at the end onto the start."""
    n = int(overlap * RATE)
    body = x[:-n].copy()
    fade = np.sin(np.linspace(0, np.pi / 2, n)) ** 2
    body[:n] = body[:n] * fade + x[-n:] * (1 - fade)
    return body


def calm(x: np.ndarray, fade_in: float = 0.003, fade_out: float = 0.02) -> np.ndarray:
    """No click at either end of a one-off sound."""
    x = x.copy()
    a, b = int(fade_in * RATE), int(fade_out * RATE)
    if a:
        x[:a] *= np.linspace(0, 1, a)
    if b:
        x[-b:] *= np.linspace(1, 0, b)
    return x


def loudness(x: np.ndarray, peak: float) -> np.ndarray:
    return x / np.max(np.abs(x)) * peak


# ---------------------------------------------------------------- the sounds
# Loops are made a little longer and folded, one-offs are trimmed and faded.


def surf() -> np.ndarray:
    """Waves breaking on rocks nearby: a roar that builds and drains away."""
    length, extra = 15.0, 1.5
    t = seconds(length + extra)
    # The rumble and fizz of water that never quite settles.
    out = band(pink(length + extra), 60, 500) * 0.6
    out += band(noise(length + extra), 1500, 7000) * 0.06
    for at in [0.4, 5.6, 10.3, 15.4]:
        crash_t = seconds(4.0)
        body = band(pink(4.0), 150, 5000) * envelope(crash_t, 0.35, 0.9)
        hiss = band(noise(4.0), 2000, 9000) * envelope(crash_t - 0.6, 0.5, 1.2) * (crash_t > 0.6) * 0.3
        place(out, (body + hiss) * rng.uniform(0.8, 1.0), at)
    del t
    return loudness(loop_seam(out, extra), 0.7)


def rain() -> np.ndarray:
    """Rain on the sea: a soft hiss made of countless drops, some close by."""
    length, extra = 10.0, 0.5
    out = band(pink(length + extra), 800, 10000) * 0.25
    for _ in range(5000):
        place(out, drop(rng.uniform(1800, 5000), 0.02) * rng.uniform(0.01, 0.05), rng.uniform(0, length + extra - 0.03))
    for _ in range(300):
        place(out, drop(rng.uniform(700, 1600), 0.05) * rng.uniform(0.05, 0.15), rng.uniform(0, length + extra - 0.06))
    return loudness(loop_seam(out, extra), 0.6)


def bubbles() -> np.ndarray:
    """Air rising from an otter below, heard through the water."""
    length, extra = 4.0, 0.3
    out = np.zeros(round((length + extra) * RATE))
    for _ in range(140):
        place(out, bubble(rng.uniform(350, 1100)) * rng.uniform(0.3, 1.0), rng.uniform(0, length + extra - 0.07))
    out = band(out, None, 2500)
    return loudness(loop_seam(out, extra), 0.5)


def paddle() -> np.ndarray:
    """A paw or foot pushing through the surface."""
    t = seconds(0.45)
    swish = band(noise(0.45), 300, 2600) * envelope(t, 0.05, 0.09)
    out = swish
    for _ in range(4):
        place(out, drop(rng.uniform(700, 1400)) * 0.15, rng.uniform(0.05, 0.3))
    return loudness(calm(out), 0.8)


def splash() -> np.ndarray:
    """Diving in or bursting out: a slap, a gush and drops falling back."""
    t = seconds(1.4)
    thump = np.sin(2 * np.pi * 90 * t) * envelope(t, 0.005, 0.06)
    gush = band(noise(1.4), 200, 6000) * envelope(t, 0.012, 0.18)
    tail = band(noise(1.4), 400, 3000) * envelope(t - 0.15, 0.1, 0.25) * (t > 0.15) * 0.35
    out = thump * 0.6 + gush + tail
    for _ in range(30):
        place(out, drop(rng.uniform(500, 2000), 0.04) * rng.uniform(0.05, 0.2), rng.uniform(0.15, 1.0))
    return loudness(calm(out), 0.95)


def plop() -> np.ndarray:
    """Something small dropped into the sea: a hollow bloop."""
    t = seconds(0.35)
    pitch = 260 + 700 * (1 - np.exp(-t / 0.03))
    out = glide(t, pitch) * envelope(t, 0.002, 0.05)
    out += band(noise(0.35), 500, 3000) * envelope(t, 0.003, 0.03) * 0.4
    return loudness(calm(out), 0.75)


def tap() -> np.ndarray:
    """A small stone knocks on a small clam."""
    t = seconds(0.18)
    click = band(noise(0.18), 2000, 12000) * envelope(t, 0.0005, 0.003)
    ring = resonance(t, [(2350, 1.0, 0.018), (3870, 0.6, 0.012), (5600, 0.3, 0.008), (1450, 0.35, 0.03)])
    return loudness(calm(click + ring * 0.5, 0.0005), 0.85)


def knock() -> np.ndarray:
    """A big stone thrown down on a big clam, both paws."""
    t = seconds(0.4)
    click = band(noise(0.4), 800, 7000) * envelope(t, 0.0008, 0.006)
    ring = resonance(t, [(820, 1.0, 0.05), (1340, 0.7, 0.035), (2150, 0.4, 0.02), (3300, 0.2, 0.012)])
    thud = np.sin(2 * np.pi * 110 * t) * envelope(t, 0.002, 0.07)
    return loudness(calm(click + ring * 0.5 + thud * 0.8, 0.0005), 0.95)


def crack() -> np.ndarray:
    """The shell gives way: a crackle of small breaks."""
    t = seconds(0.5)
    out = np.zeros_like(t)
    at = 0.0
    for _ in range(9):
        at += rng.uniform(0.012, 0.05)
        piece_t = seconds(0.05)
        piece = band(noise(0.05), 1500, 9000) * envelope(piece_t, 0.0005, 0.004)
        piece += resonance(piece_t, [(rng.uniform(2500, 4200), 0.4, 0.008)])
        place(out, piece * rng.uniform(0.4, 1.0), at)
    return loudness(calm(out, 0.0005), 0.75)


def munch() -> np.ndarray:
    """Chewing clam: soft wet bites, with a little crunch."""
    t = seconds(0.9)
    out = np.zeros_like(t)
    for i in range(4):
        at = 0.05 + i * 0.2 + rng.uniform(-0.02, 0.02)
        bite_t = seconds(0.12)
        wet = band(noise(0.12), 400, 3500) * envelope(bite_t, 0.01, 0.03)
        crunch = band(noise(0.12), 2500, 8000) * envelope(bite_t, 0.001, 0.008) * 0.5
        place(out, (wet + crunch) * rng.uniform(0.6, 1.0), at)
    return loudness(calm(out), 0.6)


def gulp() -> np.ndarray:
    """Swallowing in one go."""
    t = seconds(0.3)
    pitch = 420 * np.exp(-t / 0.12) + 140
    out = glide(t, pitch) * envelope(t, 0.01, 0.06)
    out += glide(t, pitch * 2.03) * envelope(t, 0.01, 0.04) * 0.3
    out = band(out, None, 1800)
    return loudness(calm(out), 0.6)


def otter_voice(contour: list[tuple[float, float]], length: float, breath: float = 0.25) -> np.ndarray:
    """A squeaky otter voice: a tone with a few overtones, a slight tremble and
    some breath, following a pitch `contour` of (share of the length, Hz)."""
    t = seconds(length)
    share, hz = zip(*contour)
    pitch = np.interp(t / length, share, hz)
    pitch *= 1 + 0.025 * np.sin(2 * np.pi * 7.5 * t)
    out = np.zeros_like(t)
    for k, loud in [(1, 1.0), (2, 0.45), (3, 0.2), (4, 0.08)]:
        out += loud * glide(t, pitch * k)
    out += band(noise(length), 1500, 6000) * breath
    shape = np.sin(np.pi * np.clip(t / length, 0, 1)) ** 0.6
    return out * shape


def whimper() -> np.ndarray:
    """A disappointed little cry, rising and falling."""
    out = otter_voice([(0, 820), (0.25, 1180), (0.55, 1040), (1, 640)], 0.7, 0.3)
    return loudness(calm(band(out, 300, 7000), 0.01, 0.05), 0.5)


def chirp() -> np.ndarray:
    """Glad to hold paws: two quick bright squeaks."""
    out = np.zeros(int(0.42 * RATE))
    place(out, otter_voice([(0, 1100), (0.6, 1650), (1, 1500)], 0.13, 0.12), 0.0)
    place(out, otter_voice([(0, 1200), (0.6, 1850), (1, 1700)], 0.16, 0.12), 0.2)
    return loudness(calm(band(out, 400, 8000)), 0.45)


def call() -> np.ndarray:
    """Calling another otter over: one longer whistle that rises."""
    out = otter_voice([(0, 900), (0.7, 1500), (1, 1400)], 0.35, 0.15)
    return loudness(calm(band(out, 400, 8000)), 0.45)


def click() -> np.ndarray:
    """A soft button press."""
    t = seconds(0.06)
    out = np.sin(2 * np.pi * 1100 * t) * envelope(t, 0.001, 0.012)
    out += band(noise(0.06), 3000, 9000) * envelope(t, 0.0005, 0.002) * 0.3
    return loudness(calm(out, 0.0005, 0.01), 0.35)


def chime() -> np.ndarray:
    """News: two soft bell notes."""
    t = seconds(1.6)
    out = np.zeros_like(t)
    for at, base in [(0.0, 880.0), (0.16, 1318.5)]:
        bell = resonance(t, [(base, 1.0, 0.5), (base * 2.0, 0.3, 0.25), (base * 2.76, 0.12, 0.12)])
        place(out, bell * envelope(t, 0.003, 10), at)
    return loudness(calm(out, 0.001, 0.1), 0.4)


SOUNDS: dict[str, Callable[[], np.ndarray]] = {
    "surf": surf, "rain": rain, "bubbles": bubbles,
    "paddle": paddle, "splash": splash, "plop": plop,
    "tap": tap, "knock": knock, "crack": crack, "munch": munch, "gulp": gulp,
    "whimper": whimper, "chirp": chirp, "call": call,
    "click": click, "chime": chime,
}


def save(path: Path, x: np.ndarray) -> None:
    data = (np.clip(x, -1, 1) * 32767).astype("<i2")
    with wave.open(str(path), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(data.tobytes())


def main() -> None:
    folder = Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    global rng
    for name, make in SOUNDS.items():
        rng = np.random.default_rng(zlib.crc32(name.encode()))
        x = make()
        save(folder / f"{name}.wav", x)
        print(f"{name:8s} {len(x) / RATE:5.2f} s")


if __name__ == "__main__":
    main()
