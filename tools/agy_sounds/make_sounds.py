#!/usr/bin/env python3
"""Procedural sound-effect synthesizer for a calm sea-otter game.

Generates 16 mono 16-bit 44100 Hz WAV files completely from scratch using
numpy and scipy signal processing. No external samples or recordings are used.
"""

from __future__ import annotations

import os
import wave
import numpy as np
from scipy import signal

SR = 44100
OUT_DIR = os.path.dirname(os.path.abspath(__file__))


# ---------------------------------------------------------------------------
# Core DSP utilities
# ---------------------------------------------------------------------------

def db_to_lin(db: float) -> float:
    return float(10.0 ** (db / 20.0))


def write_wav_mono16(filename: str, audio: np.ndarray, sr: int = SR) -> str:
    """Write float audio in [-1, 1] as 44100 Hz mono 16-bit PCM WAV."""
    path = os.path.join(OUT_DIR, filename)
    clipped = np.clip(audio, -1.0, 1.0)
    # Use symmetric int16 scaling (32767) and round cleanly
    pcm = np.rint(clipped * 32767.0).astype(np.int16)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    return path


def dc_block(x: np.ndarray, cutoff_hz: float = 25.0, periodic: bool = False) -> np.ndarray:
    sos = signal.butter(2, cutoff_hz, btype="highpass", fs=SR, output="sos")
    if periodic:
        return periodic_sosfilt(sos, x)
    return signal.sosfilt(sos, x)


def soft_limit(x: np.ndarray, drive: float = 1.0) -> np.ndarray:
    """Gentle tanh saturation for organic warmth without hard clipping."""
    if drive <= 0:
        return x
    return np.tanh(x * drive) / np.tanh(drive)


def normalize_peak(x: np.ndarray, target_dbfs: float = -2.0) -> np.ndarray:
    peak = float(np.max(np.abs(x)))
    if peak < 1e-12:
        return x.copy()
    target = db_to_lin(min(target_dbfs, -1.05))
    return x * (target / peak)


def apply_edge_fades(x: np.ndarray, fade_in_ms: float = 4.0, fade_out_ms: float = 12.0) -> np.ndarray:
    """Smooth raised-cosine fade-in and fade-out to prevent start/end clicks."""
    out = x.copy()
    n = len(out)
    n_in = min(int(SR * fade_in_ms / 1000.0), n // 2)
    n_out = min(int(SR * fade_out_ms / 1000.0), n // 2)
    if n_in > 1:
        w = 0.5 * (1.0 - np.cos(np.linspace(0.0, np.pi, n_in)))
        out[:n_in] *= w
    elif n_in == 1:
        out[0] = 0.0
    if n_out > 1:
        w = 0.5 * (1.0 + np.cos(np.linspace(0.0, np.pi, n_out)))
        out[-n_out:] *= w
    elif n_out == 1:
        out[-1] = 0.0
    # Guarantee exact zero endpoints on one-shots
    out[0] = 0.0
    out[-1] = 0.0
    return out


def periodic_sosfilt(sos: np.ndarray, x: np.ndarray) -> np.ndarray:
    """Apply an IIR SOS filter to a periodic signal so output wraps seamlessly."""
    n = len(x)
    # Run filter across two full cycles (or enough warm-up) and take the last cycle
    pad = min(n, SR * 4)
    if pad < SR:
        # Ensure at least 1 s of periodic warm-up by tiling
        reps = int(np.ceil((SR * 2) / n)) + 1
        tiled = np.tile(x, reps)
        return signal.sosfilt(sos, tiled)[-n:]
    ext = np.concatenate([x[-pad:], x])
    return signal.sosfilt(sos, ext)[pad:]


def periodic_colored_noise(n: int, rng: np.random.Generator, exponent: float = 0.0) -> np.ndarray:
    """Generate exactly periodic noise with 1/f^(exponent/2) amplitude spectrum.

    exponent=0 -> white, exponent=1 -> pink, exponent=2 -> brown/red.
    """
    white = rng.standard_normal(n)
    spec = np.fft.rfft(white)
    freqs = np.fft.rfftfreq(n, d=1.0 / SR)
    scale = np.ones_like(freqs)
    scale[0] = 0.0  # zero DC
    if exponent != 0.0:
        scale[1:] = np.maximum(freqs[1:], 1.0) ** (-0.5 * exponent)
    y = np.fft.irfft(spec * scale, n=n)
    std = np.std(y)
    if std > 1e-12:
        y /= std
    return y


def add_circular(buf: np.ndarray, grain: np.ndarray, start_idx: int) -> None:
    """Circularly overlap-add grain into buf modulo len(buf)."""
    n = len(buf)
    m = len(grain)
    start = start_idx % n
    end = start + m
    if end <= n:
        buf[start:end] += grain
    else:
        first = n - start
        buf[start:] += grain[:first]
        rem = m - first
        # Handle rare case where grain > buf
        pos = first
        while rem > 0:
            chunk = min(rem, n)
            buf[:chunk] += grain[pos:pos + chunk]
            pos += chunk
            rem -= chunk


def add_linear(buf: np.ndarray, grain: np.ndarray, start_idx: int) -> None:
    """Linearly overlap-add grain into buf with bounds checking."""
    n = len(buf)
    m = len(grain)
    if start_idx >= n or start_idx + m <= 0:
        return
    src_start = max(0, -start_idx)
    dst_start = max(0, start_idx)
    length = min(m - src_start, n - dst_start)
    buf[dst_start:dst_start + length] += grain[src_start:src_start + length]


def bp_filter(x: np.ndarray, low: float, high: float, order: int = 3, periodic: bool = False) -> np.ndarray:
    nyq = 0.5 * SR
    lo = max(15.0, min(low, nyq - 200.0))
    hi = max(lo + 20.0, min(high, nyq - 50.0))
    sos = signal.butter(order, [lo, hi], btype="bandpass", fs=SR, output="sos")
    return periodic_sosfilt(sos, x) if periodic else signal.sosfilt(sos, x)


def lp_filter(x: np.ndarray, cutoff: float, order: int = 3, periodic: bool = False) -> np.ndarray:
    nyq = 0.5 * SR
    fc = max(20.0, min(cutoff, nyq - 50.0))
    sos = signal.butter(order, fc, btype="lowpass", fs=SR, output="sos")
    return periodic_sosfilt(sos, x) if periodic else signal.sosfilt(sos, x)


def hp_filter(x: np.ndarray, cutoff: float, order: int = 2, periodic: bool = False) -> np.ndarray:
    nyq = 0.5 * SR
    fc = max(15.0, min(cutoff, nyq - 50.0))
    sos = signal.butter(order, fc, btype="highpass", fs=SR, output="sos")
    return periodic_sosfilt(sos, x) if periodic else signal.sosfilt(sos, x)


def minnaert_bubble(
    f0: float,
    dur: float,
    rise_ratio: float = 0.35,
    rise_tau: float | None = None,
    decay_tau: float | None = None,
    attack_ms: float = 1.8,
    warmth: float = 0.05,
) -> np.ndarray:
    """Physically modeled Minnaert gas bubble / cavity oscillation.

    Frequency rises exponentially from f0 toward f0*(1 + rise_ratio) as the
    bubble forms/rises, while amplitude decays exponentially.
    """
    n = max(16, int(SR * dur))
    t = np.arange(n, dtype=np.float64) / SR
    if rise_tau is None:
        rise_tau = max(0.008, dur * 0.35)
    if decay_tau is None:
        decay_tau = max(0.005, dur * 0.25)

    # Instantaneous frequency: f(t) = f0 * (1 + rise_ratio * (1 - exp(-t / rise_tau)))
    # Analytical integral for clean phase:
    phase = 2.0 * np.pi * f0 * (
        (1.0 + rise_ratio) * t - rise_ratio * rise_tau * (1.0 - np.exp(-t / rise_tau))
    )
    sig = np.sin(phase)
    if warmth > 0.0:
        sig += warmth * np.sin(2.0 * phase + 0.3)

    # Smooth attack + exponential decay + gentle tail window
    atk_s = max(1e-4, attack_ms / 1000.0)
    env = (1.0 - np.exp(-t / atk_s)) * np.exp(-t / decay_tau)
    # Cosine taper on last 15% so grain ends smoothly at 0
    tail_n = max(8, int(n * 0.15))
    env[-tail_n:] *= 0.5 * (1.0 + np.cos(np.linspace(0.0, np.pi, tail_n)))
    return sig * env


def resonant_peak(x: np.ndarray, freq: float, q: float, periodic: bool = False) -> np.ndarray:
    """Second-order resonant bandpass filter (constant peak gain = 1)."""
    w0 = 2.0 * np.pi * min(freq, 0.45 * SR) / SR
    alpha = np.sin(w0) / (2.0 * max(q, 0.5))
    b = np.array([alpha, 0.0, -alpha], dtype=np.float64)
    a = np.array([1.0 + alpha, -2.0 * np.cos(w0), 1.0 - alpha], dtype=np.float64)
    sos = signal.tf2sos(b, a)
    return periodic_sosfilt(sos, x) if periodic else signal.sosfilt(sos, x)


def periodic_skew_pulse(t: np.ndarray, period: float, center: float, rise_s: float, fall_s: float) -> np.ndarray:
    """Smooth asymmetric bell pulse wrapped periodically modulo `period`."""
    # Shortest signed cyclic distance from center
    dt = (t - center + 0.5 * period) % period - 0.5 * period
    out = np.zeros_like(t)
    # Rising side (dt <= 0)
    mask_r = (dt <= 0.0) & (dt > -rise_s)
    u_r = (dt[mask_r] + rise_s) / rise_s  # 0 -> 1
    out[mask_r] = 0.5 * (1.0 - np.cos(np.pi * u_r)) ** 1.3
    # Falling side (dt > 0)
    mask_f = (dt > 0.0) & (dt < fall_s)
    u_f = dt[mask_f] / fall_s  # 0 -> 1
    out[mask_f] = (0.5 * (1.0 + np.cos(np.pi * u_f))) ** 1.6
    return out


# ---------------------------------------------------------------------------
# Individual Sound Generators
# ---------------------------------------------------------------------------

def make_surf() -> np.ndarray:
    """surf.wav (15 s, LOOP): Distant waves breaking on rocks with rumble and fizz."""
    rng = np.random.default_rng(101)
    dur = 15.0
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR

    # Independent periodic noise beds for 4 frequency bands
    n_rumble = bp_filter(periodic_colored_noise(n, rng, exponent=1.8), 32.0, 150.0, order=3, periodic=True)
    n_roar = bp_filter(periodic_colored_noise(n, rng, exponent=1.1), 130.0, 680.0, order=3, periodic=True)
    n_wash = bp_filter(periodic_colored_noise(n, rng, exponent=0.7), 550.0, 2600.0, order=3, periodic=True)
    n_fizz = bp_filter(periodic_colored_noise(n, rng, exponent=0.2), 2000.0, 6200.0, order=3, periodic=True)

    # Normalize each band to unit RMS so mixing gains are predictable
    for arr in (n_rumble, n_roar, n_wash, n_fizz):
        arr /= (np.sqrt(np.mean(arr ** 2)) + 1e-12)

    # Two natural asymmetric wave cycles over 15 s (one fuller, one gentler)
    w1_roar = periodic_skew_pulse(t, dur, center=3.6, rise_s=2.8, fall_s=4.5)
    w2_roar = 0.72 * periodic_skew_pulse(t, dur, center=10.8, rise_s=2.4, fall_s=4.2)
    env_roar = 0.28 + 0.85 * np.clip(w1_roar + w2_roar, 0.0, 1.2)

    # Wash peaks slightly after the deep roar as water surges over rocks
    w1_wash = periodic_skew_pulse(t, dur, center=4.15, rise_s=2.2, fall_s=5.0)
    w2_wash = 0.68 * periodic_skew_pulse(t, dur, center=11.3, rise_s=1.9, fall_s=4.6)
    env_wash = 0.22 + 0.88 * np.clip(w1_wash + w2_wash, 0.0, 1.2)

    # Fizz peaks during the drain/recede phase, plus soft constant bed between waves
    w1_fizz = periodic_skew_pulse(t, dur, center=5.1, rise_s=1.8, fall_s=5.4)
    w2_fizz = 0.65 * periodic_skew_pulse(t, dur, center=12.2, rise_s=1.6, fall_s=4.8)
    # Gentle organic micro-flutter on foam fizz (exact integer cycles per 15s)
    flutter = 1.0 + 0.12 * np.sin(2.0 * np.pi * (9.0 / dur) * t + 0.5) + 0.08 * np.sin(2.0 * np.pi * (17.0 / dur) * t)
    env_fizz = (0.24 + 0.72 * np.clip(w1_fizz + w2_fizz, 0.0, 1.2)) * flutter

    # Constant low ocean rumble with slow gentle swell
    env_rumble = (
        0.72
        + 0.26 * (w1_roar + 0.8 * w2_roar)
        + 0.08 * np.sin(2.0 * np.pi * (1.0 / dur) * t + 1.1)
    )

    # Smooth the envelopes slightly just in case
    mix = (
        0.52 * env_rumble * n_rumble
        + 0.44 * env_roar * n_roar
        + 0.30 * env_wash * n_wash
        + 0.12 * env_fizz * n_fizz
    )

    # Distance air-absorption warmth (gentle lowpass rolloff above 5.2 kHz)
    mix = lp_filter(mix, 5200.0, order=2, periodic=True)
    mix = dc_block(mix, 28.0, periodic=True)
    mix = soft_limit(mix, drive=0.6)
    return normalize_peak(mix, target_dbfs=-3.0)


def make_rain() -> np.ndarray:
    """rain.wav (10 s, LOOP): Steady rain on open sea — soft hiss + closer drops."""
    rng = np.random.default_rng(102)
    dur = 10.0
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR

    # 1. Soft steady sea-rain bed (warm mid-body + silky high hiss, never harsh)
    bed_mid = bp_filter(periodic_colored_noise(n, rng, exponent=0.9), 260.0, 1600.0, order=2, periodic=True)
    bed_hi = bp_filter(periodic_colored_noise(n, rng, exponent=0.35), 1400.0, 6800.0, order=2, periodic=True)
    bed_mid /= np.sqrt(np.mean(bed_mid ** 2)) + 1e-12
    bed_hi /= np.sqrt(np.mean(bed_hi ** 2)) + 1e-12

    # Very subtle slow breathing of rain curtain (exact periodic cycles)
    curtain = (
        1.0
        + 0.055 * np.sin(2.0 * np.pi * (1.0 / dur) * t + 0.4)
        + 0.035 * np.sin(2.0 * np.pi * (2.0 / dur) * t + 2.1)
    )
    out = curtain * (0.22 * bed_mid + 0.28 * bed_hi)

    # 2. Countless tiny mid-distance water drops (granular patter on sea surface)
    n_micro = 900
    for _ in range(n_micro):
        start = int(rng.integers(0, n))
        gdur = rng.uniform(0.006, 0.015)
        gn = max(24, int(SR * gdur))
        gt = np.arange(gn, dtype=np.float64) / SR
        noise = rng.standard_normal(gn)
        fc = rng.uniform(1600.0, 5200.0)
        grain = resonant_peak(noise, fc, q=rng.uniform(1.8, 4.0))
        env = (1.0 - np.exp(-gt / 0.0008)) * np.exp(-gt / rng.uniform(0.0018, 0.0045))
        grain *= env
        peak = np.max(np.abs(grain))
        if peak > 1e-9:
            grain *= rng.uniform(0.04, 0.14) / peak
        add_circular(out, grain, start)

    # 3. Closer individual raindrops falling onto water (tick + tiny soft Minnaert bloop)
    n_close = 42
    for i in range(n_close):
        start = int(rng.integers(0, n))
        # Make ~14 drops slightly closer and clearer amid the steady hiss
        is_near = i < 14
        amp = rng.uniform(0.28, 0.50) if is_near else rng.uniform(0.12, 0.28)

        # Tiny water-impact tick
        tn = int(SR * 0.008)
        tt = np.arange(tn, dtype=np.float64) / SR
        tick = resonant_peak(rng.standard_normal(tn), rng.uniform(1900.0, 4200.0), q=2.4)
        tick *= np.exp(-tt / 0.0017)
        tp = np.max(np.abs(tick))
        if tp > 1e-9:
            add_circular(out, tick * (amp * 0.50 / tp), start)

        # Delicate water-drop bubble resonance 2-5 ms later
        f0 = rng.uniform(760.0, 1750.0) if is_near else rng.uniform(1050.0, 2400.0)
        bdur = rng.uniform(0.022, 0.044) if is_near else rng.uniform(0.015, 0.032)
        bub = minnaert_bubble(
            f0=f0,
            dur=bdur,
            rise_ratio=rng.uniform(0.26, 0.48),
            rise_tau=bdur * 0.30,
            decay_tau=bdur * 0.24,
            attack_ms=1.4,
            warmth=0.0,
        )
        delay = int(SR * rng.uniform(0.002, 0.005))
        add_circular(out, bub * (amp * 0.58), start + delay)

    # Gentle air warmth & seamless DC block
    out = lp_filter(out, 6600.0, order=2, periodic=True)
    out = dc_block(out, 30.0, periodic=True)
    out = soft_limit(out, drive=0.6)
    return normalize_peak(out, target_dbfs=-3.8)


def make_bubbles() -> np.ndarray:
    """bubbles.wav (4 s, LOOP): Rising underwater bubbles heard muffled from above."""
    rng = np.random.default_rng(103)
    dur = 4.0
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR

    out = np.zeros(n, dtype=np.float64)

    # Subtle muffled underwater water-churn bed
    churn_noise = bp_filter(periodic_colored_noise(n, rng, exponent=1.5), 75.0, 380.0, order=3, periodic=True)
    churn_noise /= np.sqrt(np.mean(churn_noise ** 2)) + 1e-12
    churn_mod = (
        0.55
        + 0.25 * np.sin(2.0 * np.pi * (2.0 / dur) * t + 0.3)
        + 0.20 * np.sin(2.0 * np.pi * (3.0 / dur) * t + 1.8)
    )
    out += 0.14 * churn_mod * churn_noise

    # Generate 5 organic bubble clusters rising across the 4 s loop
    cluster_centers = [0.35, 1.15, 1.95, 2.75, 3.55]
    for ci, c_time in enumerate(cluster_centers):
        # Mix of deeper/larger bubbles and smaller surface-reaching bubbles
        count = int(rng.integers(11, 17))
        for j in range(count):
            t_ev = (c_time + rng.normal(0.0, 0.26)) % dur
            start = int(t_ev * SR)
            kind = rng.random()
            if kind < 0.38:
                # Deeper, larger, heavily muffled bubble
                f0 = rng.uniform(190.0, 390.0)
                bdur = rng.uniform(0.055, 0.095)
                rise = rng.uniform(0.18, 0.35)
                amp = rng.uniform(0.32, 0.62)
                b = minnaert_bubble(f0, bdur, rise_ratio=rise, decay_tau=bdur * 0.28, attack_ms=3.0, warmth=0.04)
                b = lp_filter(b, 650.0, order=2)
            elif kind < 0.80:
                # Medium rising bubble
                f0 = rng.uniform(370.0, 740.0)
                bdur = rng.uniform(0.032, 0.062)
                rise = rng.uniform(0.25, 0.52)
                amp = rng.uniform(0.22, 0.48)
                b = minnaert_bubble(f0, bdur, rise_ratio=rise, decay_tau=bdur * 0.25, attack_ms=2.0, warmth=0.03)
                b = lp_filter(b, 1050.0, order=2)
            else:
                # Smaller bubble reaching near surface (subtle blup)
                f0 = rng.uniform(700.0, 1180.0)
                bdur = rng.uniform(0.018, 0.036)
                rise = rng.uniform(0.28, 0.55)
                amp = rng.uniform(0.12, 0.28)
                b = minnaert_bubble(f0, bdur, rise_ratio=rise, decay_tau=bdur * 0.22, attack_ms=1.5, warmth=0.02)
                b = lp_filter(b, 1450.0, order=2)
            add_circular(out, b * amp, start)

            # Tiny muffled water-movement puff accompanying larger bubbles
            if kind < 0.35 and rng.random() < 0.5:
                pn = int(SR * 0.04)
                pt = np.arange(pn, dtype=np.float64) / SR
                puff = bp_filter(rng.standard_normal(pn), 140.0, 520.0, order=2)
                puff *= np.sin(np.pi * pt / 0.04) ** 2
                pp = np.max(np.abs(puff))
                if pp > 1e-9:
                    add_circular(out, puff * (0.09 / pp), start)

    # Unify everything under the "heard from just above the water surface, muffled" filter
    out = lp_filter(out, 1250.0, order=3, periodic=True)
    out = dc_block(out, 35.0, periodic=True)
    out = soft_limit(out, drive=0.7)
    return normalize_peak(out, target_dbfs=-3.2)


def make_paddle() -> np.ndarray:
    """paddle.wav (0.45 s): One gentle otter paw/foot stroke pushing surface water."""
    rng = np.random.default_rng(104)
    dur = 0.45
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR

    # Wet liquid displacement bands (warmer & more aquatic, less airy hiss)
    band_low = bp_filter(rng.standard_normal(n), 95.0, 340.0, order=3)
    band_mid = bp_filter(rng.standard_normal(n), 280.0, 920.0, order=3)
    band_wet = bp_filter(rng.standard_normal(n), 780.0, 2200.0, order=3)

    for b in (band_low, band_mid, band_wet):
        b /= np.sqrt(np.mean(b ** 2)) + 1e-12

    # Organic sloshing amplitude ripple (simulates water turbulence around paw)
    slosh_mod = 1.0 + 0.28 * np.sin(2.0 * np.pi * 13.0 * t + 0.3) + 0.16 * np.sin(2.0 * np.pi * 21.0 * t)
    env_low = np.exp(-((t - 0.10) / 0.075) ** 2) * np.clip(t / 0.025, 0.0, 1.0)
    env_mid = np.exp(-((t - 0.155) / 0.090) ** 2) * np.clip(t / 0.030, 0.0, 1.0) * slosh_mod
    env_wet = np.exp(-((t - 0.205) / 0.100) ** 2) * np.clip((t - 0.03) / 0.05, 0.0, 1.0)

    out = 0.56 * env_low * band_low + 0.46 * env_mid * band_mid + 0.20 * env_wet * band_wet

    # Soft paw-dip water cavity glug at stroke onset
    dip1 = minnaert_bubble(f0=165.0, dur=0.11, rise_ratio=0.45, decay_tau=0.034, attack_ms=7.0, warmth=0.05)
    dip2 = minnaert_bubble(f0=240.0, dur=0.085, rise_ratio=0.55, decay_tau=0.026, attack_ms=5.0, warmth=0.04)
    add_linear(out, dip1 * 0.46, int(SR * 0.035))
    add_linear(out, dip2 * 0.34, int(SR * 0.085))

    # Rich cluster of wet surface-churning bubbles & ripples during the push and trail
    for i in range(18):
        t_b = rng.uniform(0.06, 0.37)
        # Deeper churn bubbles early, lighter trickle droplets late
        if t_b < 0.20:
            f0 = rng.uniform(240.0, 680.0)
            bdur = rng.uniform(0.028, 0.060)
            amp = rng.uniform(0.20, 0.42)
        else:
            f0 = rng.uniform(520.0, 1450.0)
            bdur = rng.uniform(0.016, 0.038)
            amp = rng.uniform(0.10, 0.26) * np.exp(-(t_b - 0.18) / 0.16)
        b = minnaert_bubble(f0, bdur, rise_ratio=rng.uniform(0.28, 0.62), decay_tau=bdur * 0.24, attack_ms=1.8)
        b = lp_filter(b, 1850.0, order=2)
        add_linear(out, b * amp, int(t_b * SR))

    out = lp_filter(out, 3100.0, order=2)
    out = dc_block(out, 30.0)
    out = soft_limit(out, drive=0.75)
    out = apply_edge_fades(out, fade_in_ms=10.0, fade_out_ms=35.0)
    return normalize_peak(out, target_dbfs=-2.5)


def make_splash() -> np.ndarray:
    """splash.wav (1.4 s): Otter diving in or bursting out: slap, gush, falling drops."""
    rng = np.random.default_rng(105)
    dur = 1.4
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR
    out = np.zeros(n, dtype=np.float64)

    # 1. Initial slap / body impact (0.00 - 0.18 s)
    slap_low = bp_filter(rng.standard_normal(n), 65.0, 260.0, order=3)
    slap_mid = bp_filter(rng.standard_normal(n), 280.0, 2200.0, order=3)
    slap_low /= np.sqrt(np.mean(slap_low ** 2)) + 1e-12
    slap_mid /= np.sqrt(np.mean(slap_mid ** 2)) + 1e-12

    env_slap_l = (1.0 - np.exp(-t / 0.008)) * np.exp(-t / 0.075)
    env_slap_m = (1.0 - np.exp(-t / 0.005)) * np.exp(-t / 0.048)
    out += 0.65 * env_slap_l * slap_low + 0.55 * env_slap_m * slap_mid

    # Soft submerged displacement thump
    thump_f = 135.0 * np.exp(-t / 0.08) + 60.0
    thump_phase = 2.0 * np.pi * np.cumsum(thump_f) / SR
    out += 0.35 * np.sin(thump_phase) * (1.0 - np.exp(-t / 0.006)) * np.exp(-t / 0.065)

    # 2. Main turbulent gush / plunge wash (0.03 - 0.90 s)
    gush_lo = bp_filter(rng.standard_normal(n), 150.0, 650.0, order=3)
    gush_mi = bp_filter(rng.standard_normal(n), 550.0, 2200.0, order=3)
    gush_hi = bp_filter(rng.standard_normal(n), 1800.0, 5200.0, order=3)
    for g in (gush_lo, gush_mi, gush_hi):
        g /= np.sqrt(np.mean(g ** 2)) + 1e-12

    # Swelling then draining gush envelope
    t_g = np.maximum(0.0, t - 0.025)
    env_g_lo = (1.0 - np.exp(-t_g / 0.055)) * np.exp(-t_g / 0.24)
    env_g_mi = (1.0 - np.exp(-t_g / 0.075)) * np.exp(-t_g / 0.29)
    env_g_hi = (1.0 - np.exp(-t_g / 0.095)) * np.exp(-t_g / 0.26)
    # Organic churning modulation
    churn_lfo = 1.0 + 0.18 * np.sin(2.0 * np.pi * 6.5 * t) + 0.12 * np.sin(2.0 * np.pi * 11.2 * t + 0.8)
    out += churn_lfo * (0.48 * env_g_lo * gush_lo + 0.42 * env_g_mi * gush_mi + 0.22 * env_g_hi * gush_hi)

    # Dense underwater churn bubbles during the gush (0.05 - 0.65 s)
    for _ in range(30):
        tb = rng.uniform(0.04, 0.58)
        f0 = rng.uniform(180.0, 880.0)
        bdur = rng.uniform(0.03, 0.08)
        b = minnaert_bubble(f0, bdur, rise_ratio=rng.uniform(0.25, 0.6), decay_tau=bdur * 0.26, attack_ms=2.0)
        b = lp_filter(b, 1600.0, order=2)
        fade_w = np.exp(-max(0.0, tb - 0.15) / 0.30)
        add_linear(out, b * rng.uniform(0.14, 0.34) * fade_w, int(tb * SR))

    # 3. Falling drops & spray landing back on the sea (0.32 - 1.32 s)
    drop_times = np.sort(rng.beta(1.6, 2.3, size=48) * 0.98 + 0.30)
    for td in drop_times:
        amp = rng.uniform(0.10, 0.30) * np.exp(-max(0.0, td - 0.45) / 0.55)
        # Drop impact tick
        tn = int(SR * 0.008)
        tt = np.arange(tn, dtype=np.float64) / SR
        tick = resonant_peak(rng.standard_normal(tn), rng.uniform(1800.0, 4800.0), q=2.2)
        tick *= np.exp(-tt / 0.0018)
        tp = np.max(np.abs(tick))
        if tp > 1e-9:
            add_linear(out, tick * (amp * 0.6 / tp), int(td * SR))

        # Cute falling-drop bloop
        f0 = rng.uniform(550.0, 2100.0)
        bdur = rng.uniform(0.018, 0.048)
        bub = minnaert_bubble(f0, bdur, rise_ratio=rng.uniform(0.25, 0.55), decay_tau=bdur * 0.24, attack_ms=1.4)
        add_linear(out, bub * (amp * 0.65), int((td + 0.003) * SR))

    out = lp_filter(out, 6200.0, order=2)
    out = dc_block(out, 28.0)
    out = soft_limit(out, drive=0.85)
    out = apply_edge_fades(out, fade_in_ms=5.0, fade_out_ms=65.0)
    return normalize_peak(out, target_dbfs=-1.6)


def make_plop() -> np.ndarray:
    """plop.wav (0.35 s): Small clam shell / stone dropped into sea: hollow bloop."""
    rng = np.random.default_rng(106)
    dur = 0.35
    n = int(SR * dur)
    out = np.zeros(n, dtype=np.float64)

    # 1. Soft water-entry tick (0.000 - 0.022 s)
    en = int(SR * 0.025)
    et = np.arange(en, dtype=np.float64) / SR
    entry_hi = bp_filter(rng.standard_normal(en), 1100.0, 3600.0, order=2)
    entry_hi *= (1.0 - np.exp(-et / 0.0012)) * np.exp(-et / 0.0045)
    ep = np.max(np.abs(entry_hi))
    if ep > 1e-9:
        add_linear(out, entry_hi * (0.28 / ep), int(SR * 0.004))

    entry_lo = bp_filter(rng.standard_normal(en), 180.0, 520.0, order=2)
    entry_lo *= (1.0 - np.exp(-et / 0.002)) * np.exp(-et / 0.007)
    elp = np.max(np.abs(entry_lo))
    if elp > 1e-9:
        add_linear(out, entry_lo * (0.22 / elp), int(SR * 0.004))

    # 2. Primary hollow cavity collapse bloop (Minnaert chirp ~270 -> 760 Hz)
    main_bloop = minnaert_bubble(
        f0=265.0,
        dur=0.16,
        rise_ratio=1.85,
        rise_tau=0.042,
        decay_tau=0.032,
        attack_ms=3.5,
        warmth=0.06,
    )
    # Give it a hollow aquatic body resonance
    main_bloop = bp_filter(main_bloop, 180.0, 1400.0, order=2)
    add_linear(out, main_bloop * 1.15, int(SR * 0.018))

    # Subtle secondary deeper cavity resonance slightly earlier
    sub_bloop = minnaert_bubble(
        f0=195.0,
        dur=0.08,
        rise_ratio=0.75,
        rise_tau=0.025,
        decay_tau=0.020,
        attack_ms=3.0,
        warmth=0.02,
    )
    add_linear(out, sub_bloop * 0.25, int(SR * 0.010))

    # 3. Tiny rebound droplet & gentle water ripple decay (0.09 - 0.30 s)
    for td, f0, amp in [(0.105, 1180.0, 0.16), (0.165, 1520.0, 0.09), (0.215, 960.0, 0.06)]:
        b = minnaert_bubble(f0, 0.045, rise_ratio=0.45, decay_tau=0.014, attack_ms=1.5, warmth=0.0)
        add_linear(out, b * amp, int(SR * td))

    # Soft quiet splash-ring noise tail
    rn = int(SR * 0.22)
    rt = np.arange(rn, dtype=np.float64) / SR
    ring = bp_filter(rng.standard_normal(rn), 450.0, 1800.0, order=2)
    ring *= (1.0 - np.exp(-rt / 0.015)) * np.exp(-rt / 0.055)
    rp = np.max(np.abs(ring))
    if rp > 1e-9:
        add_linear(out, ring * (0.09 / rp), int(SR * 0.025))

    out = dc_block(out, 30.0)
    out = soft_limit(out, drive=0.7)
    out = apply_edge_fades(out, fade_in_ms=3.0, fade_out_ms=25.0)
    return normalize_peak(out, target_dbfs=-2.0)


def make_tap() -> np.ndarray:
    """tap.wav (0.2 s): Small stone knocking on a small clam shell on otter's chest."""
    rng = np.random.default_rng(107)
    dur = 0.20
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR
    out = np.zeros(n, dtype=np.float64)

    # Shift impact slightly after t=0 (3 ms) so attack is ultra-clean and click-free
    t0 = 0.003
    ts = np.maximum(0.0, t - t0)
    active = (t >= t0).astype(np.float64)

    # 1. Crisp stone-on-shell contact click (mineral transient)
    click_n = bp_filter(rng.standard_normal(n), 1800.0, 6400.0, order=3)
    click_env = active * (1.0 - np.exp(-ts / 0.0005)) * np.exp(-ts / 0.0024)
    click_sig = click_n * click_env
    cp = np.max(np.abs(click_sig))
    if cp > 1e-9:
        out += 0.72 * click_sig / cp

    # 2. Modal shell + pebble body resonances (tightly chest-damped, stony-calcified)
    modes = [
        # (freq_hz, amp, decay_s)
        (860.0, 0.42, 0.015),
        (1460.0, 0.56, 0.012),
        (2310.0, 0.50, 0.009),
        (3490.0, 0.32, 0.0065),
        (4820.0, 0.16, 0.0045),
    ]
    atk = 1.0 - np.exp(-ts / 0.0006)
    for freq, amp, tau in modes:
        f_inst = freq * (1.0 + 0.018 * np.exp(-ts / 0.0025))
        phase = 2.0 * np.pi * np.cumsum(f_inst) / SR
        out += active * amp * np.sin(phase) * atk * np.exp(-ts / tau)

    # 3. Soft chest/fur cushioned low thump (very gentle, grounds the tap)
    f_chest = 210.0 * np.exp(-ts / 0.016) + 120.0
    p_chest = 2.0 * np.pi * np.cumsum(f_chest) / SR
    out += active * 0.26 * np.sin(p_chest) * (1.0 - np.exp(-ts / 0.002)) * np.exp(-ts / 0.018)

    out = lp_filter(out, 7200.0, order=2)
    out = dc_block(out, 35.0)
    out = soft_limit(out, drive=0.8)
    out = apply_edge_fades(out, fade_in_ms=2.0, fade_out_ms=20.0)
    return normalize_peak(out, target_dbfs=-1.8)


def make_knock() -> np.ndarray:
    """knock.wav (0.4 s): Big stone thrown with both paws on a big clam: heavy knock + thud."""
    rng = np.random.default_rng(108)
    dur = 0.40
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR
    out = np.zeros(n, dtype=np.float64)

    t0 = 0.004
    ts = np.maximum(0.0, t - t0)
    active = (t >= t0).astype(np.float64)

    # 1. Heavy stone-shell impact transient (crisp rocky grit + slight double-contact)
    imp_n = bp_filter(rng.standard_normal(n), 600.0, 4200.0, order=3)
    imp_env = active * (1.0 - np.exp(-ts / 0.0008)) * np.exp(-ts / 0.0055)
    t2 = np.maximum(0.0, t - (t0 + 0.0032))
    imp_env += 0.36 * (t >= t0 + 0.0032) * (1.0 - np.exp(-t2 / 0.0007)) * np.exp(-t2 / 0.0042)
    imp_sig = imp_n * imp_env
    ip = np.max(np.abs(imp_sig))
    if ip > 1e-9:
        out += 0.72 * imp_sig / ip

    # 2. Heavier, lower big-clam + big-stone modal resonances (damped, rocky)
    modes = [
        (370.0, 0.48, 0.034),
        (640.0, 0.56, 0.024),
        (1060.0, 0.44, 0.017),
        (1690.0, 0.30, 0.011),
        (2650.0, 0.16, 0.007),
    ]
    atk = 1.0 - np.exp(-ts / 0.0012)
    for freq, amp, tau in modes:
        f_inst = freq * (1.0 + 0.02 * np.exp(-ts / 0.004))
        phase = 2.0 * np.pi * np.cumsum(f_inst) / SR
        out += active * amp * np.sin(phase) * atk * np.exp(-ts / tau)

    # 3. Deep, satisfying chest + floating-on-water cushioned thud
    f_thud = 148.0 * np.exp(-ts / 0.038) + 68.0
    p_thud = 2.0 * np.pi * np.cumsum(f_thud) / SR
    thud = np.sin(p_thud) * (1.0 - np.exp(-ts / 0.003)) * np.exp(-ts / 0.068)
    out += active * 0.72 * thud

    # Subtle low muffled body/water rumble following the heavy whack
    rumble = bp_filter(rng.standard_normal(n), 55.0, 190.0, order=3)
    rumble *= active * (1.0 - np.exp(-ts / 0.008)) * np.exp(-ts / 0.085)
    rp = np.max(np.abs(rumble))
    if rp > 1e-9:
        out += 0.25 * rumble / rp

    out = lp_filter(out, 5800.0, order=2)
    out = dc_block(out, 28.0)
    out = soft_limit(out, drive=0.9)
    out = apply_edge_fades(out, fade_in_ms=2.5, fade_out_ms=35.0)
    return normalize_peak(out, target_dbfs=-1.5)


def make_crack() -> np.ndarray:
    """crack.wav (0.5 s): Clam shell breaking open: short crackle of small breaks."""
    rng = np.random.default_rng(109)
    dur = 0.50
    n = int(SR * dur)
    out = np.zeros(n, dtype=np.float64)

    def make_micro_break(fc: float, dur_s: float, decay_s: float, amp: float, woody: float = 0.4) -> np.ndarray:
        gn = max(32, int(SR * dur_s))
        gt = np.arange(gn, dtype=np.float64) / SR
        # Sharp brittle impulse burst
        brittle = bp_filter(rng.standard_normal(gn), fc * 0.65, min(fc * 1.9, 8200.0), order=2)
        env = (1.0 - np.exp(-gt / 0.0004)) * np.exp(-gt / decay_s)
        sig = brittle * env
        sp = np.max(np.abs(sig))
        if sp > 1e-9:
            sig /= sp
        # Short calcified shell-shard modal ring
        ring = np.zeros(gn, dtype=np.float64)
        for mult, r_amp, r_tau in [(1.0, 0.5, decay_s * 1.6), (1.67, 0.3, decay_s * 1.1), (2.41, 0.16, decay_s * 0.7)]:
            f = min(fc * mult * 0.75, 7500.0)
            ring += r_amp * np.sin(2.0 * np.pi * f * gt) * (1.0 - np.exp(-gt / 0.0005)) * np.exp(-gt / r_tau)
        comb = (1.0 - woody) * sig + woody * ring
        cp = np.max(np.abs(comb))
        return comb * (amp / (cp + 1e-9))

    # Structured cascade of brittle fractures: initial decisive crack + splintering burst + settling clinks
    events = [
        # (time_s, center_hz, dur_s, decay_s, amp, woody)
        (0.012, 1900.0, 0.055, 0.0065, 0.95, 0.42),  # main fracture snap
        (0.028, 3100.0, 0.035, 0.0038, 0.68, 0.30),  # fast secondary split
        (0.046, 2400.0, 0.040, 0.0045, 0.78, 0.36),
        (0.068, 3800.0, 0.030, 0.0032, 0.52, 0.25),
        (0.095, 2200.0, 0.048, 0.0055, 0.88, 0.40),  # shell hinge giving way!
        (0.112, 4200.0, 0.028, 0.0030, 0.58, 0.24),
        (0.132, 2900.0, 0.035, 0.0040, 0.64, 0.32),
        (0.162, 3600.0, 0.030, 0.0032, 0.45, 0.28),
        (0.198, 2600.0, 0.038, 0.0042, 0.52, 0.38),
        (0.245, 1750.0, 0.045, 0.0060, 0.36, 0.48),  # shell halves settling
        (0.305, 1450.0, 0.045, 0.0070, 0.24, 0.52),  # gentle final shell clink
    ]
    for ev_t, fc, edur, edec, amp, woody in events:
        grain = make_micro_break(fc, edur, edec, amp, woody)
        add_linear(out, grain, int(ev_t * SR))

    # Subtle low-mid shell-body pop at the main hinge break
    bn = int(SR * 0.06)
    bt = np.arange(bn, dtype=np.float64) / SR
    body = np.sin(2.0 * np.pi * (320.0 * bt)) * (1.0 - np.exp(-bt / 0.0015)) * np.exp(-bt / 0.015)
    add_linear(out, body * 0.26, int(0.012 * SR))
    add_linear(out, body * 0.22, int(0.095 * SR))

    # Subtle wet clam-release squelch right as shell opens (0.14 - 0.34 s)
    wn = int(SR * 0.16)
    wt = np.arange(wn, dtype=np.float64) / SR
    wet = bp_filter(rng.standard_normal(wn), 750.0, 2200.0, order=3)
    wet *= np.sin(np.pi * wt / 0.16) ** 2
    wp = np.max(np.abs(wet))
    if wp > 1e-9:
        add_linear(out, wet * (0.14 / wp), int(0.14 * SR))

    out = lp_filter(out, 7800.0, order=2)
    out = dc_block(out, 35.0)
    out = soft_limit(out, drive=0.85)
    out = apply_edge_fades(out, fade_in_ms=2.0, fade_out_ms=35.0)
    return normalize_peak(out, target_dbfs=-1.6)


def make_munch() -> np.ndarray:
    """munch.wav (0.9 s): Otter chewing clam meat: a few soft wet bites, a little crunch."""
    rng = np.random.default_rng(110)
    dur = 0.90
    n = int(SR * dur)
    out = np.zeros(n, dtype=np.float64)

    # 3 cosy rhythmic bites over 0.9 s
    bites = [
        # (start_s, scale, pitch_mult)
        (0.06, 0.92, 1.00),
        (0.34, 1.00, 1.07),
        (0.61, 0.84, 0.94),
    ]

    for b_start, b_scale, p_mult in bites:
        bn = int(SR * 0.25)
        bt = np.arange(bn, dtype=np.float64) / SR
        bite = np.zeros(bn, dtype=np.float64)

        # 1. Soft cosy jaw-close muffled "nom" thump (gentle rounded attack)
        f_jaw = (210.0 * p_mult) * np.exp(-bt / 0.036) + 105.0
        p_jaw = 2.0 * np.pi * np.cumsum(f_jaw) / SR
        jaw = np.sin(p_jaw) * (1.0 - np.exp(-bt / 0.016)) * np.exp(-((bt - 0.045) / 0.045) ** 2)
        bite += 0.38 * jaw

        # 2. Juicy wet squelch (warm resonant mouth-cavity sweep + liquid texture)
        wet_raw = rng.standard_normal(bn)
        f1 = resonant_peak(wet_raw, 540.0 * p_mult, q=3.5)
        f2 = resonant_peak(wet_raw, 1180.0 * p_mult, q=4.2)
        f3 = resonant_peak(wet_raw, 1950.0 * p_mult, q=3.6)
        env_w1 = np.exp(-((bt - 0.050) / 0.036) ** 2)
        env_w2 = np.exp(-((bt - 0.088) / 0.042) ** 2)
        env_w3 = np.exp(-((bt - 0.125) / 0.038) ** 2)
        squelch = 0.68 * env_w1 * f1 + 0.62 * env_w2 * f2 + 0.32 * env_w3 * f3
        sp = np.max(np.abs(squelch))
        if sp > 1e-9:
            bite += 0.62 * squelch / sp

        # Wet saliva / juicy micro-bubbles & tiny lip-smacks inside the bite
        for _ in range(8):
            mt = rng.uniform(0.025, 0.175)
            mf = rng.uniform(620.0, 1850.0) * p_mult
            mb = minnaert_bubble(mf, 0.024, rise_ratio=rng.uniform(0.25, 0.55), decay_tau=0.0065, attack_ms=1.4, warmth=0.03)
            add_linear(bite, mb * rng.uniform(0.16, 0.34), int(mt * SR))

        # 3. A little gentle crunch (cluster of delicate, soft crunches)
        for _ in range(8):
            ct = rng.uniform(0.024, 0.115)
            cn = int(SR * 0.014)
            ct_arr = np.arange(cn, dtype=np.float64) / SR
            cr = bp_filter(rng.standard_normal(cn), 1600.0 * p_mult, 4100.0 * p_mult, order=2)
            cr *= (1.0 - np.exp(-ct_arr / 0.0010)) * np.exp(-ct_arr / rng.uniform(0.0018, 0.0036))
            cp = np.max(np.abs(cr))
            if cp > 1e-9:
                add_linear(bite, cr * (rng.uniform(0.11, 0.24) / cp), int(ct * SR))

        add_linear(out, bite * b_scale, int(b_start * SR))

    out = lp_filter(out, 4400.0, order=2)
    out = dc_block(out, 30.0)
    out = soft_limit(out, drive=0.75)
    out = apply_edge_fades(out, fade_in_ms=8.0, fade_out_ms=40.0)
    return normalize_peak(out, target_dbfs=-2.5)


def make_gulp() -> np.ndarray:
    """gulp.wav (0.3 s): Swallowing a small clam in one go, cute."""
    rng = np.random.default_rng(111)
    dur = 0.30
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR
    out = np.zeros(n, dtype=np.float64)

    # 1. Soft wet intake ("gl-") 0.005 - 0.085 s
    t_in = np.maximum(0.0, t - 0.006)
    f_in = 390.0 - 150.0 * (1.0 - np.exp(-t_in / 0.032))
    p_in = 2.0 * np.pi * np.cumsum(f_in) / SR
    env_in = (t >= 0.006) * np.exp(-((t - 0.042) / 0.026) ** 2)
    out += 0.42 * (np.sin(p_in) + 0.18 * np.sin(2.0 * p_in)) * env_in

    # Soft wet friction noise during the intake
    wn = bp_filter(rng.standard_normal(n), 550.0, 1750.0, order=3)
    wn /= np.max(np.abs(wn)) + 1e-12
    out += 0.24 * wn * np.exp(-((t - 0.055) / 0.032) ** 2)

    # 2. Cute hollow throat-swallow pitch arc ("-ulp!"): rises briskly then drops warmly
    # Center around t = 0.125 s: 215 Hz -> 520 Hz -> 235 Hz
    t_sw = np.maximum(0.0, t - 0.055)
    rise_bump = np.exp(-((t - 0.132) / 0.040) ** 2)
    f_sw = 205.0 + 310.0 * rise_bump - 30.0 * np.clip((t - 0.15) / 0.10, 0.0, 1.0)
    p_sw = 2.0 * np.pi * np.cumsum(f_sw) / SR
    # Warm vocal/throat waveform (fundamental + soft 2nd & 3rd harmonics, filtered through throat formant)
    sw_raw = np.sin(p_sw) + 0.24 * np.sin(2.0 * p_sw + 0.4) + 0.08 * np.sin(3.0 * p_sw)
    sw_filt = lp_filter(sw_raw, 1050.0, order=2)
    env_sw = (t >= 0.055) * (1.0 - np.exp(-t_sw / 0.018)) * np.exp(-((t - 0.135) / 0.058) ** 2)
    out += 0.95 * sw_filt * env_sw

    # 3. Tiny cute liquid bubble/lip-close pop at the end (~0.195 s)
    end_bub = minnaert_bubble(f0=620.0, dur=0.042, rise_ratio=0.38, decay_tau=0.012, attack_ms=2.0, warmth=0.04)
    add_linear(out, end_bub * 0.22, int(0.185 * SR))

    out = lp_filter(out, 2800.0, order=2)
    out = dc_block(out, 30.0)
    out = soft_limit(out, drive=0.75)
    out = apply_edge_fades(out, fade_in_ms=5.0, fade_out_ms=25.0)
    return normalize_peak(out, target_dbfs=-2.0)


def otter_voice_synth(
    t: np.ndarray,
    f0_contour: np.ndarray,
    amp_env: np.ndarray,
    rng: np.random.Generator,
    harm_weights: tuple[float, ...] = (1.0, 0.28, 0.10, 0.03),
    breathiness: float = 0.22,
    vibrato_hz: float = 6.2,
    vibrato_depth: float = 0.012,
    formants: tuple[tuple[float, float, float], ...] = ((1350.0, 1.8, 0.55), (2550.0, 2.2, 0.22)),
    lpf_hz: float = 3600.0,
) -> np.ndarray:
    """Shared gentle sea-otter vocal synthesizer (soft glottal + formants + airy breath)."""
    n = len(t)
    # Organic micro-jitter (slow smoothed random pitch drift) + gentle vibrato
    drift = lp_filter(rng.standard_normal(n), 12.0, order=2)
    drift /= np.std(drift) + 1e-12
    vib = vibrato_depth * np.sin(2.0 * np.pi * vibrato_hz * t + rng.uniform(0, 2 * np.pi))
    f_inst = f0_contour * (1.0 + vib + 0.007 * drift)
    phase = 2.0 * np.pi * np.cumsum(f_inst) / SR

    # Soft harmonic glottal source with warm upper rolloff (never shrill or electronic)
    src = np.zeros(n, dtype=np.float64)
    for k, w in enumerate(harm_weights, start=1):
        nyq_guard = np.clip(1.0 - (k * f_inst - 2900.0) / 2200.0, 0.0, 1.0)
        src += w * nyq_guard * np.sin(k * phase)

    # Subtle shimmer amplitude micro-variation so voice feels furry & alive
    shimmer = 1.0 + 0.06 * lp_filter(rng.standard_normal(n), 18.0, order=2)

    # Blend direct warmth with gentle vocal-tract formant resonances
    voiced = 0.55 * src
    for f_c, q, gain in formants:
        voiced += gain * resonant_peak(src, f_c, q=q)

    # Soft airy breath noise (filtered warmly around vocal tract)
    breath_raw = bp_filter(rng.standard_normal(n), 850.0, 3400.0, order=2)
    breath_raw /= np.sqrt(np.mean(breath_raw ** 2)) + 1e-12
    breath = breathiness * breath_raw * (amp_env ** 0.78)

    sig = voiced * amp_env * shimmer + breath
    sig = lp_filter(sig, lpf_hz, order=2)
    return sig


def make_whimper() -> np.ndarray:
    """whimper.wav (0.7 s): Sad little high sea-otter cry when it found nothing."""
    rng = np.random.default_rng(112)
    dur = 0.70
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR

    # Tender, fragile otter whimper contour: gentle pleading rise (1060 -> 1250 Hz)
    # followed by a wistful downward sigh (-> 790 Hz)
    u = np.clip((t - 0.025) / 0.61, 0.0, 1.0)
    plead = 190.0 * np.sin(np.pi * np.clip(u / 0.36, 0.0, 1.0)) * (u < 0.36)
    droop = 1060.0 - 270.0 * (u ** 1.25)
    f0 = droop + plead

    # Soft rounded pleading swell + sighing decay with fragile tremolo
    t_v = np.maximum(0.0, t - 0.025)
    atk = 1.0 - np.exp(-t_v / 0.075)
    rel = np.exp(-np.maximum(0.0, t - 0.22) / 0.165)
    trem = 1.0 + 0.09 * np.sin(2.0 * np.pi * 6.5 * t)
    env = (t >= 0.025) * atk * rel * trem
    env *= 0.5 * (1.0 + np.cos(np.pi * np.clip((t - 0.55) / 0.13, 0.0, 1.0)))

    sig = otter_voice_synth(
        t,
        f0_contour=f0,
        amp_env=env,
        rng=rng,
        harm_weights=(1.0, 0.32, 0.11, 0.03),
        breathiness=0.26,
        vibrato_hz=6.2,
        vibrato_depth=0.018,
        formants=((1180.0, 1.8, 0.55), (2350.0, 2.2, 0.22)),
        lpf_hz=3100.0,
    )

    sig = dc_block(sig, 80.0)
    sig = soft_limit(sig, drive=0.55)
    sig = apply_edge_fades(sig, fade_in_ms=14.0, fade_out_ms=42.0)
    # Gentle level so high voice stays sweet and never startling
    return normalize_peak(sig, target_dbfs=-4.8)


def make_chirp() -> np.ndarray:
    """chirp.wav (0.4 s): Happy: two quick bright squeaks when holding paws."""
    rng = np.random.default_rng(113)
    dur = 0.40
    n = int(SR * dur)
    out = np.zeros(n, dtype=np.float64)

    # Chirp 1: bouncy joyful upward arch (0.015 - 0.155 s)
    c1_n = int(SR * 0.14)
    t1 = np.arange(c1_n, dtype=np.float64) / SR
    u1 = t1 / 0.14
    f1 = 1180.0 + 640.0 * np.sin(np.pi * np.clip(u1 * 1.12, 0.0, 1.0)) ** 0.85 - 100.0 * (u1 ** 2)
    env1 = (1.0 - np.exp(-t1 / 0.018)) * (np.sin(np.pi * u1) ** 0.85)
    s1 = otter_voice_synth(
        t1,
        f0_contour=f1,
        amp_env=env1,
        rng=rng,
        harm_weights=(1.0, 0.24, 0.08, 0.02),
        breathiness=0.18,
        vibrato_hz=8.0,
        vibrato_depth=0.009,
        formants=((1650.0, 1.8, 0.52), (3050.0, 2.2, 0.18)),
        lpf_hz=3700.0,
    )
    add_linear(out, s1 * 0.88, int(0.015 * SR))

    # Chirp 2: slightly higher & brighter joyful squeak (0.185 - 0.370 s)
    c2_n = int(SR * 0.185)
    t2 = np.arange(c2_n, dtype=np.float64) / SR
    u2 = t2 / 0.185
    f2 = 1360.0 + 700.0 * (1.0 - np.exp(-u2 / 0.34)) - 130.0 * np.clip((u2 - 0.65) / 0.35, 0.0, 1.0) ** 1.5
    env2 = (1.0 - np.exp(-t2 / 0.020)) * (np.sin(np.pi * u2) ** 0.80)
    s2 = otter_voice_synth(
        t2,
        f0_contour=f2,
        amp_env=env2,
        rng=rng,
        harm_weights=(1.0, 0.22, 0.07, 0.02),
        breathiness=0.18,
        vibrato_hz=8.5,
        vibrato_depth=0.010,
        formants=((1850.0, 1.8, 0.52), (3250.0, 2.2, 0.18)),
        lpf_hz=3900.0,
    )
    add_linear(out, s2 * 1.0, int(0.185 * SR))

    out = dc_block(out, 100.0)
    out = soft_limit(out, drive=0.55)
    out = apply_edge_fades(out, fade_in_ms=8.0, fade_out_ms=26.0)
    return normalize_peak(out, target_dbfs=-4.8)


def make_call() -> np.ndarray:
    """call.wav (0.35 s): Calling another otter over: longer, rising whistle-like squeak."""
    rng = np.random.default_rng(114)
    dur = 0.35
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR

    # Friendly rising S-curve whistle: 1020 Hz -> 1920 Hz
    u = np.clip((t - 0.018) / 0.295, 0.0, 1.0)
    s_curve = 0.5 * (1.0 - np.cos(np.pi * (u ** 0.92)))
    f0 = 1020.0 + 900.0 * s_curve

    # Smooth breathy onset, friendly sustained rising call, feather-light release
    t_v = np.maximum(0.0, t - 0.018)
    atk = 1.0 - np.exp(-t_v / 0.042)
    rel = 0.5 * (1.0 + np.cos(np.pi * np.clip((t - 0.22) / 0.115, 0.0, 1.0)))
    env = (t >= 0.018) * atk * rel

    # Whistle-like: purer fundamental, airy breath, gentle warmth
    sig = otter_voice_synth(
        t,
        f0_contour=f0,
        amp_env=env,
        rng=rng,
        harm_weights=(1.0, 0.14, 0.04, 0.01),
        breathiness=0.20,
        vibrato_hz=7.0,
        vibrato_depth=0.010,
        formants=((1580.0, 1.7, 0.45), (2900.0, 2.2, 0.15)),
        lpf_hz=3500.0,
    )

    sig = dc_block(sig, 100.0)
    sig = soft_limit(sig, drive=0.55)
    sig = apply_edge_fades(sig, fade_in_ms=10.0, fade_out_ms=26.0)
    return normalize_peak(sig, target_dbfs=-4.8)


def make_click() -> np.ndarray:
    """click.wav (0.06 s): Soft cosy UI button press."""
    rng = np.random.default_rng(115)
    dur = 0.06
    n = int(SR * dur)
    t = np.arange(n, dtype=np.float64) / SR
    out = np.zeros(n, dtype=np.float64)

    t0 = 0.0015
    ts = np.maximum(0.0, t - t0)
    active = (t >= t0).astype(np.float64)

    # 1. Warm tactile pebble/droplet body pop (quick gentle upward pitch pop)
    f_pop = 640.0 + 290.0 * (1.0 - np.exp(-ts / 0.0055))
    p_pop = 2.0 * np.pi * np.cumsum(f_pop) / SR
    body = np.sin(p_pop) * (1.0 - np.exp(-ts / 0.0012)) * np.exp(-ts / 0.0095)
    # Soft woody overtone
    over = 0.28 * np.sin(2.0 * np.pi * 1580.0 * ts) * (1.0 - np.exp(-ts / 0.0008)) * np.exp(-ts / 0.0042)
    out += active * (0.85 * body + over)

    # 2. Gentle rounded fingertip touch puff
    puff = bp_filter(rng.standard_normal(n), 900.0, 2900.0, order=2)
    puff *= active * (1.0 - np.exp(-ts / 0.0008)) * np.exp(-ts / 0.0028)
    pp = np.max(np.abs(puff))
    if pp > 1e-9:
        out += 0.26 * puff / pp

    out = lp_filter(out, 4500.0, order=2)
    out = dc_block(out, 40.0)
    out = apply_edge_fades(out, fade_in_ms=1.0, fade_out_ms=8.0)
    return normalize_peak(out, target_dbfs=-3.2)


def make_chime() -> np.ndarray:
    """chime.wav (1.6 s): New announcement arrived: two soft bell notes (D5 -> A5)."""
    rng = np.random.default_rng(116)
    dur = 1.60
    n = int(SR * dur)
    out = np.zeros(n, dtype=np.float64)

    def soft_bell_note(freq: float, note_dur: float, amp: float) -> np.ndarray:
        gn = int(SR * note_dur)
        gt = np.arange(gn, dtype=np.float64) / SR
        sig = np.zeros(gn, dtype=np.float64)

        # Gentle felt-mallet bell partials (warm celesta/sea-glass bell)
        partials = [
            # (ratio, rel_amp, decay_s, atk_s)
            (1.000, 1.00, 0.56, 0.0045),
            (1.0018, 0.22, 0.52, 0.0060),  # tiny gentle shimmer beating
            (2.000, 0.24, 0.28, 0.0035),
            (2.756, 0.075, 0.14, 0.0025),  # classic subtle bell overtone
            (3.000, 0.085, 0.16, 0.0028),
            (4.020, 0.030, 0.075, 0.0020),
        ]
        for ratio, r_amp, tau, atk in partials:
            f = freq * ratio
            if f < 0.45 * SR:
                env = (1.0 - np.exp(-gt / atk)) * np.exp(-gt / tau)
                sig += r_amp * np.sin(2.0 * np.pi * f * gt) * env

        # Soft felt-mallet kiss transient
        mallet = bp_filter(rng.standard_normal(gn), freq * 1.4, min(freq * 4.5, 6000.0), order=2)
        mallet *= (1.0 - np.exp(-gt / 0.0018)) * np.exp(-gt / 0.0075)
        mp = np.max(np.abs(mallet))
        if mp > 1e-9:
            sig += 0.085 * mallet / mp

        # Gentle cosine tail taper at very end
        tail = int(SR * 0.12)
        if tail < gn:
            sig[-tail:] *= 0.5 * (1.0 + np.cos(np.linspace(0.0, np.pi, tail)))
        return sig * amp

    # Two warm ascending notes: D5 (587.33 Hz) -> A5 (880.00 Hz), friendly perfect fifth
    note1 = soft_bell_note(587.33, note_dur=1.45, amp=0.82)
    note2 = soft_bell_note(880.00, note_dur=1.34, amp=0.92)
    add_linear(out, note1, int(0.015 * SR))
    add_linear(out, note2, int(0.245 * SR))

    out = lp_filter(out, 6800.0, order=2)
    out = dc_block(out, 30.0)
    out = soft_limit(out, drive=0.55)
    out = apply_edge_fades(out, fade_in_ms=4.0, fade_out_ms=80.0)
    return normalize_peak(out, target_dbfs=-2.2)


# ---------------------------------------------------------------------------
# Main entry point
# ---------------------------------------------------------------------------

GENERATORS = [
    ("surf.wav", make_surf),
    ("rain.wav", make_rain),
    ("bubbles.wav", make_bubbles),
    ("paddle.wav", make_paddle),
    ("splash.wav", make_splash),
    ("plop.wav", make_plop),
    ("tap.wav", make_tap),
    ("knock.wav", make_knock),
    ("crack.wav", make_crack),
    ("munch.wav", make_munch),
    ("gulp.wav", make_gulp),
    ("whimper.wav", make_whimper),
    ("chirp.wav", make_chirp),
    ("call.wav", make_call),
    ("click.wav", make_click),
    ("chime.wav", make_chime),
]


def main() -> None:
    for filename, fn in GENERATORS:
        audio = fn()
        path = write_wav_mono16(filename, audio, SR)
        peak_db = 20.0 * np.log10(max(float(np.max(np.abs(audio))), 1e-12))
        print(f"Wrote {os.path.basename(path):14s}  {len(audio)/SR:5.2f} s  peak {peak_db:6.2f} dBFS")


if __name__ == "__main__":
    main()
