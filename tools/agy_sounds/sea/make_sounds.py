#!/usr/bin/env python3
"""Synthesize calm sea-otter ambient and swimming sounds from scratch.

Generates three mono 44.1 kHz 16-bit PCM WAV files in this directory:
  - sea.wav    (30.0 s seamless loop): calm open sea bed with slow swells & distant laps
  - lap.wav    (20.0 s seamless loop): gentle sparse close-up water laps & soft gurgles
  - paddle.wav (0.45 s one-shot):      soft surface paw/foot swimming stroke
"""

from pathlib import Path
import wave

import numpy as np
from scipy import signal

SR = 44100
OUT_DIR = Path(__file__).resolve().parent


def db_to_lin(db: float) -> float:
    return float(10.0 ** (db / 20.0))


def periodic_shaped_noise(
    n: int,
    sr: int,
    rng: np.random.Generator,
    mag_fn,
) -> np.ndarray:
    """Strictly periodic Gaussian noise with arbitrary smooth magnitude spectrum."""
    freqs = np.fft.rfftfreq(n, d=1.0 / sr)
    spec = rng.standard_normal(len(freqs)) + 1j * rng.standard_normal(len(freqs))
    spec[0] = 0.0
    if n % 2 == 0:
        spec[-1] = spec[-1].real
    mag = mag_fn(freqs)
    mag[0] = 0.0
    x = np.fft.irfft(spec * mag, n=n)
    std = np.std(x)
    if std > 0:
        x /= std
    return x


def periodic_smooth_curve(
    n: int,
    sr: int,
    rng: np.random.Generator,
    min_period_s: float,
    max_period_s: float,
    slope: float = 0.85,
) -> np.ndarray:
    """Smooth, strictly periodic modulation curve (~[-1, 1], zero mean)."""
    dur = n / sr
    freqs = np.fft.rfftfreq(n, d=1.0 / sr)
    spec = np.zeros(len(freqs), dtype=np.complex128)
    k_min = max(1, int(np.ceil(dur / max_period_s)))
    k_max = max(k_min, int(np.floor(dur / min_period_s)))
    for k in range(k_min, min(k_max + 1, len(freqs) - 1)):
        phase = rng.uniform(0.0, 2.0 * np.pi)
        amp = (1.0 / (k**slope)) * rng.uniform(0.65, 1.35)
        spec[k] = amp * np.exp(1j * phase)
    curve = np.fft.irfft(spec, n=n)
    std = np.std(curve)
    if std > 0:
        curve /= std
    return np.tanh(curve * 0.72) / np.tanh(0.72)


def circular_sosfiltfilt(sos: np.ndarray, x: np.ndarray) -> np.ndarray:
    """Zero-phase SOS filter preserving exact circular loop continuity."""
    n = len(x)
    x3 = np.concatenate([x, x, x])
    y3 = signal.sosfiltfilt(sos, x3)
    return y3[n : 2 * n]


def add_circular(buf: np.ndarray, event: np.ndarray, start_idx: int) -> None:
    """Add an event into a loop buffer with circular wrap-around."""
    n = len(buf)
    idx = (start_idx + np.arange(len(event))) % n
    buf[idx] += event


def smooth_envelope(
    n: int,
    sr: int,
    attack_s: float,
    release_s: float,
    power: float = 1.4,
) -> np.ndarray:
    """Asymmetric raised-cosine envelope starting and ending strictly at 0."""
    env = np.ones(n, dtype=np.float64)
    n_att = min(max(1, int(round(attack_s * sr))), n)
    n_rel = min(max(1, int(round(release_s * sr))), n)
    t_att = np.linspace(0.0, 1.0, n_att, endpoint=False)
    env[:n_att] *= (0.5 - 0.5 * np.cos(np.pi * t_att)) ** power
    t_rel = np.linspace(0.0, 1.0, n_rel, endpoint=True)
    env[n - n_rel :] *= (0.5 + 0.5 * np.cos(np.pi * t_rel)) ** power
    env[0] = 0.0
    env[-1] = 0.0
    return env


def make_band_noise(
    n: int,
    sr: int,
    rng: np.random.Generator,
    f_lo: float,
    f_hi: float,
    tilt: float = 0.85,
) -> np.ndarray:
    """Short smooth band-limited noise burst (unit RMS)."""
    pad = max(n * 2, 4096)
    freqs = np.fft.rfftfreq(pad, d=1.0 / sr)
    spec = rng.standard_normal(len(freqs)) + 1j * rng.standard_normal(len(freqs))
    spec[0] = 0.0
    hp = (freqs / f_lo) ** 3 / np.sqrt(1.0 + (freqs / f_lo) ** 6)
    lp = 1.0 / np.sqrt(1.0 + (freqs / f_hi) ** 6)
    pink = 1.0 / ((freqs + 40.0) ** tilt)
    mag = hp * lp * pink
    mag[0] = 0.0
    x = np.fft.irfft(spec * mag, n=pad)[:n]
    rms = np.sqrt(np.mean(x**2))
    if rms > 0:
        x /= rms
    return x


def make_minnaert_bubble(
    sr: int,
    rng: np.random.Generator,
    f0: float,
    xi: float = 0.10,
    damping_scale: float = 1.6,
    attack_ms: float = 1.8,
) -> np.ndarray:
    """Physically-based damped Minnaert water bubble (Van Den Doel 2005).

    Radius r ~= 3.0 / f0 (meters); physical damping d = 0.13/r + 0.0072*r^(-3/2),
    scaled up slightly for near-surface / fur damping so bubbles sound soft and liquid.
    """
    r = 3.0 / max(f0, 120.0)
    d = (0.13 / r + 0.0072 * (r**-1.5)) * damping_scale
    tau = 1.0 / d
    dur = float(np.clip(tau * 6.5 + attack_ms / 1000.0, 0.012, 0.12))
    n = int(round(dur * sr))
    t = np.arange(n, dtype=np.float64) / sr

    # Gentle upward pitch glide characteristic of real surface/rising bubbles
    f_inst = f0 * (1.0 + xi * d * t)
    f_inst = np.minimum(f_inst, f0 * 1.45)
    phase = 2.0 * np.pi * np.cumsum(f_inst) / sr + rng.uniform(0.0, 2.0 * np.pi)

    att_s = max(0.0008, attack_ms / 1000.0)
    att = np.minimum(1.0, t / att_s)
    att = 0.5 - 0.5 * np.cos(np.pi * att)
    dec = np.exp(-d * t)

    end_taper = np.ones(n)
    n_end = min(int(0.004 * sr), n // 3)
    if n_end > 1:
        end_taper[-n_end:] = 0.5 + 0.5 * np.cos(np.pi * np.linspace(0.0, 1.0, n_end))

    sig = np.sin(phase) * att * dec * end_taper
    sig[0] = 0.0
    sig[-1] = 0.0
    return sig


def add_bubble_cloud(
    buf: np.ndarray,
    sr: int,
    rng: np.random.Generator,
    start_idx: int,
    dur_s: float,
    count: int,
    f_min: float,
    f_max: float,
    amp: float,
    circular: bool = True,
    xi_range=(0.08, 0.14),
    damping_range=(1.4, 2.3),
    time_shape: str = "beta",
) -> None:
    """Scatter a physically-weighted micro-cloud of soft water bubbles into buf."""
    for _ in range(count):
        if time_shape == "beta":
            u = rng.beta(1.8, 2.6)
        else:
            u = rng.uniform(0.0, 1.0)
        offset = int(round(u * dur_s * sr))

        # Log-uniform frequency sampling weighted toward warmer mid frequencies
        log_f = rng.uniform(np.log(f_min), np.log(f_max))
        f0 = float(np.exp(log_f))

        # Larger (lower-f) bubbles carry slightly more energy; higher ones stay whisper-soft
        size_weight = (f_min / f0) ** 0.55
        b = make_minnaert_bubble(
            sr,
            rng,
            f0=f0,
            xi=float(rng.uniform(*xi_range)),
            damping_scale=float(rng.uniform(*damping_range)),
            attack_ms=float(rng.uniform(1.2, 2.8)),
        )
        gain = amp * size_weight * float(rng.uniform(0.55, 1.25))
        if circular:
            add_circular(buf, b * gain, start_idx + offset)
        else:
            pos = start_idx + offset
            if 0 <= pos < len(buf):
                end = min(len(buf), pos + len(b))
                buf[pos:end] += b[: end - pos] * gain


def write_wav_16bit(
    path: Path,
    audio: np.ndarray,
    sr: int = SR,
    dither_rng: np.random.Generator | None = None,
    exact_zero_edges: bool = False,
) -> None:
    """Write mono 16-bit PCM WAV, strictly enforcing peak <= -1 dBFS."""
    max_peak = db_to_lin(-1.05)
    peak = float(np.max(np.abs(audio)))
    if peak > max_peak:
        audio = audio * (max_peak / peak)

    scaled = audio * 32767.0
    if dither_rng is not None:
        dither = dither_rng.uniform(-0.5, 0.5, len(scaled)) + dither_rng.uniform(
            -0.5, 0.5, len(scaled)
        )
        if exact_zero_edges:
            edge = min(int(0.005 * sr), len(scaled) // 4)
            mask = np.ones(len(scaled))
            mask[:edge] = np.linspace(0.0, 1.0, edge)
            mask[-edge:] = np.linspace(1.0, 0.0, edge)
            dither *= mask
        scaled = scaled + dither

    pcm = np.clip(np.round(scaled), -32768, 32767).astype("<i2")
    if exact_zero_edges:
        pcm[0] = 0
        pcm[-1] = 0

    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())


def make_sea(sr: int = SR) -> np.ndarray:
    """30 s seamless loop: calm open sea bed, slow gentle swells, faint distant islet laps."""
    rng = np.random.default_rng(104729)
    dur_s = 30.0
    n = int(round(dur_s * sr))

    # 1) Warm low ocean swell body (65-260 Hz): calm, grounded, no engine/cabin sub-rumble
    def mag_deep(f):
        hp = (f / 68.0) ** 4 / np.sqrt(1.0 + (f / 68.0) ** 8)
        lp = 1.0 / np.sqrt(1.0 + (f / 260.0) ** 4)
        tilt = 1.0 / ((f + 60.0) ** 0.95)
        return hp * lp * tilt

    deep_noise = periodic_shaped_noise(n, sr, rng, mag_deep)

    # 2) Silky open-water wash (180-820 Hz): the main recognizable "soft sea" breath
    def mag_mid(f):
        hp = (f / 170.0) ** 3 / np.sqrt(1.0 + (f / 170.0) ** 6)
        lp = 1.0 / np.sqrt(1.0 + (f / 780.0) ** 4)
        tilt = 1.0 / ((f + 80.0) ** 0.85)
        return hp * lp * tilt

    mid_noise = periodic_shaped_noise(n, sr, rng, mag_mid)

    # 3) Soft silky water-surface sheen (520-1650 Hz, steep rolloff above 1.9 kHz -> zero hiss!)
    def mag_sheen(f):
        hp = (f / 500.0) ** 3 / np.sqrt(1.0 + (f / 500.0) ** 6)
        lp = 1.0 / np.sqrt(1.0 + (f / 1550.0) ** 6)
        tilt = 1.0 / ((f + 120.0) ** 1.05)
        return hp * lp * tilt

    sheen_noise = periodic_shaped_noise(n, sr, rng, mag_sheen)

    # Slow, organic, non-periodic-feeling circular swell curves (periods 6-15 s)
    swell_main = periodic_smooth_curve(n, sr, rng, min_period_s=6.0, max_period_s=15.0, slope=0.9)
    swell_alt = periodic_smooth_curve(n, sr, rng, min_period_s=5.0, max_period_s=15.0, slope=0.85)
    swell_surf = periodic_smooth_curve(n, sr, rng, min_period_s=4.5, max_period_s=10.0, slope=0.8)

    # Gentle crest lag: surface wash softens in slightly after the deep swell rises
    swell_mid = 0.65 * np.roll(swell_main, int(round(0.55 * sr))) + 0.35 * swell_alt
    swell_sheen = 0.60 * np.roll(swell_main, int(round(0.95 * sr))) + 0.40 * swell_surf

    gain_deep = 10.0 ** ((1.20 * swell_main) / 20.0)
    gain_mid = 10.0 ** ((1.95 * swell_mid) / 20.0)
    gain_sheen = 10.0 ** ((2.60 * swell_sheen) / 20.0)

    sea = (
        0.84 * deep_noise * gain_deep
        + 0.54 * mid_noise * gain_mid
        + 0.125 * sheen_noise * gain_sheen
    )

    # 4) Occasional faint distant laps against far rocky islets (sparse, irregular, soft)
    distant_times = [2.6, 7.8, 12.1, 17.9, 22.4, 27.3]
    for t0 in distant_times:
        start = int(round(t0 * sr))
        ev_dur = float(rng.uniform(0.90, 1.55))
        n_ev = int(round(ev_dur * sr))
        # Distant soft wash (air absorbs crisp highs, leaving gentle 220-1050 Hz water curl)
        lap_wash = make_band_noise(
            n_ev, sr, rng, float(rng.uniform(180.0, 260.0)), float(rng.uniform(760.0, 1150.0)), tilt=0.95
        )
        env = smooth_envelope(
            n_ev,
            sr,
            attack_s=ev_dur * float(rng.uniform(0.26, 0.38)),
            release_s=ev_dur * float(rng.uniform(0.48, 0.64)),
            power=1.5,
        )
        add_circular(sea, lap_wash * env * float(rng.uniform(0.14, 0.22)), start)

        # Tiny whisper of distant foaming/bubbling curl (very soft, muffled by distance)
        add_bubble_cloud(
            sea,
            sr,
            rng,
            start_idx=start + int(round(0.12 * ev_dur * sr)),
            dur_s=ev_dur * 0.55,
            count=int(rng.integers(10, 18)),
            f_min=360.0,
            f_max=1100.0,
            amp=0.055,
            circular=True,
            xi_range=(0.06, 0.11),
            damping_range=(1.8, 2.8),
        )

    # Gentle circular protective filtering (clean sub-50 Hz, zero fatiguing hiss above ~2.1 kHz)
    sos_hp = signal.butter(3, 52.0, btype="highpass", fs=sr, output="sos")
    sos_lp = signal.butter(3, 2100.0, btype="lowpass", fs=sr, output="sos")
    sea = circular_sosfiltfilt(sos_hp, sea)
    sea = circular_sosfiltfilt(sos_lp, sea)

    sea -= np.mean(sea)
    rms = np.sqrt(np.mean(sea**2))
    sea *= db_to_lin(-24.0) / rms
    return sea


def make_lap(sr: int = SR) -> np.ndarray:
    """20 s seamless loop: sparse, unhurried close-by calm waves lapping against otter & fur."""
    rng = np.random.default_rng(209717)
    dur_s = 20.0
    n = int(round(dur_s * sr))
    out = np.zeros(n, dtype=np.float64)

    # Ultra-soft close water-surface presence (keeps quiet pauses silky and avoids harsh contrast)
    def mag_under(f):
        hp = (f / 110.0) ** 3 / np.sqrt(1.0 + (f / 110.0) ** 6)
        lp = 1.0 / np.sqrt(1.0 + (f / 720.0) ** 4)
        return hp * lp / ((f + 70.0) ** 0.95)

    under = periodic_shaped_noise(n, sr, rng, mag_under)
    under_mod = 10.0 ** ((1.6 * periodic_smooth_curve(n, sr, rng, 3.5, 10.0)) / 20.0)
    out += under * under_mod * 0.042

    # Sparse, unhurried, irregular close-up laps & gurgles.
    # Seam at 0.0/20.0 s sits naturally in a calm lull between t=18.2 s and t=0.85 s for spotless level match.
    events = [
        (0.85, "fur_lap", 0.85),
        (2.40, "gurgle", 0.68),
        (4.55, "roll", 0.92),
        (5.45, "fur_lap", 0.62),  # gentle double-lap cluster
        (7.90, "gurgle", 0.74),
        (9.85, "fur_lap", 0.88),
        (11.95, "roll", 0.84),
        (13.10, "gurgle", 0.64),
        (15.65, "fur_lap", 0.90),
        (17.75, "roll", 0.78),
    ]

    for t0, kind, weight in events:
        start = int(round(t0 * sr))

        if kind == "fur_lap":
            # Soft small wave lapping & wetting buoyant otter fur
            ev_dur = float(rng.uniform(0.36, 0.54))
            n_ev = int(round(ev_dur * sr))
            # Gentle low-mid water contact (rounded attack, soft against fur)
            contact = make_band_noise(
                n_ev, sr, rng, float(rng.uniform(155.0, 220.0)), float(rng.uniform(620.0, 900.0)), tilt=0.9
            )
            env = smooth_envelope(
                n_ev, sr, attack_s=float(rng.uniform(0.042, 0.074)), release_s=ev_dur * 0.74, power=1.5
            )
            add_circular(out, contact * env * 0.22 * weight, start)

            # Soft wet fur shimmer (brief, smooth, silky 420-1650 Hz)
            sh_dur = ev_dur * 0.84
            n_sh = int(round(sh_dur * sr))
            shimmer = make_band_noise(
                n_sh, sr, rng, float(rng.uniform(400.0, 560.0)), float(rng.uniform(1200.0, 1700.0)), tilt=1.0
            )
            sh_env = smooth_envelope(n_sh, sr, attack_s=0.048, release_s=sh_dur * 0.72, power=1.55)
            add_circular(out, shimmer * sh_env * 0.11 * weight, start + int(round(0.025 * sr)))

            # Physically-modeled wet micro-bubble splash-let (warm, unhurried, unmistakably water)
            add_bubble_cloud(
                out,
                sr,
                rng,
                start_idx=start + int(round(0.022 * sr)),
                dur_s=ev_dur * 0.76,
                count=int(rng.integers(10, 17)),
                f_min=420.0,
                f_max=1800.0,
                amp=0.115 * weight,
                circular=True,
                xi_range=(0.07, 0.13),
                damping_range=(1.7, 2.6),
            )

        elif kind == "roll":
            # Slow small wave gently rolling under & along the floating body
            ev_dur = float(rng.uniform(0.62, 0.92))
            n_ev = int(round(ev_dur * sr))
            body = make_band_noise(
                n_ev, sr, rng, float(rng.uniform(115.0, 170.0)), float(rng.uniform(460.0, 700.0)), tilt=0.95
            )
            body_env = smooth_envelope(
                n_ev, sr, attack_s=ev_dur * 0.26, release_s=ev_dur * 0.62, power=1.5
            )
            add_circular(out, body * body_env * 0.23 * weight, start)

            # Trailing wet ripple + soft rolling bubbles
            add_bubble_cloud(
                out,
                sr,
                rng,
                start_idx=start + int(round(0.07 * sr)),
                dur_s=ev_dur * 0.78,
                count=int(rng.integers(11, 18)),
                f_min=360.0,
                f_max=1650.0,
                amp=0.095 * weight,
                circular=True,
                xi_range=(0.07, 0.12),
                damping_range=(1.6, 2.5),
            )

        else:  # "gurgle"
            # Quiet, cozy close water gurgle/eddy beside the otter's fur
            ev_dur = float(rng.uniform(0.46, 0.72))
            n_ev = int(round(ev_dur * sr))
            eddy = make_band_noise(
                n_ev, sr, rng, float(rng.uniform(145.0, 210.0)), float(rng.uniform(580.0, 880.0)), tilt=0.95
            )
            eddy_env = smooth_envelope(
                n_ev, sr, attack_s=ev_dur * 0.25, release_s=ev_dur * 0.64, power=1.5
            )
            add_circular(out, eddy * eddy_env * 0.16 * weight, start)

            # Unhurried, warm resonant liquid gurgle (medium bubbles + tiny soft surface bubbles)
            add_bubble_cloud(
                out,
                sr,
                rng,
                start_idx=start + int(round(0.035 * sr)),
                dur_s=ev_dur * 0.74,
                count=int(rng.integers(6, 10)),
                f_min=350.0,
                f_max=1050.0,
                amp=0.13 * weight,
                circular=True,
                xi_range=(0.08, 0.14),
                damping_range=(1.45, 2.1),
                time_shape="uniform",
            )
            add_bubble_cloud(
                out,
                sr,
                rng,
                start_idx=start + int(round(0.055 * sr)),
                dur_s=ev_dur * 0.76,
                count=int(rng.integers(7, 12)),
                f_min=820.0,
                f_max=1800.0,
                amp=0.062 * weight,
                circular=True,
                xi_range=(0.07, 0.12),
                damping_range=(1.85, 2.7),
            )

    # Clean circular HP (no thump) and warm LP (silky liquid detail, zero harsh fizz)
    sos_hp = signal.butter(3, 85.0, btype="highpass", fs=sr, output="sos")
    sos_lp = signal.butter(3, 2350.0, btype="lowpass", fs=sr, output="sos")
    out = circular_sosfiltfilt(sos_hp, out)
    out = circular_sosfiltfilt(sos_lp, out)

    out -= np.mean(out)
    # Soft gentle level: peak around -13.0 dBFS
    peak = float(np.max(np.abs(out)))
    out *= db_to_lin(-13.0) / peak
    return out


def make_paddle(sr: int = SR) -> np.ndarray:
    """0.45 s one-shot: soft swimming paw/foot stroke at the surface, swish + small gurgle."""
    rng = np.random.default_rng(314159)
    dur_s = 0.45
    n = int(round(dur_s * sr))
    out = np.zeros(n, dtype=np.float64)

    # 1) Soft hydrodynamic water push (rounded entry, smooth downward pull, no thump)
    n_push = int(round(0.35 * sr))
    push_hi = make_band_noise(n_push, sr, rng, 160.0, 480.0, tilt=0.9)
    push_lo = make_band_noise(n_push, sr, rng, 105.0, 300.0, tilt=0.95)
    u = np.linspace(0.0, 1.0, n_push)
    push = push_hi * (1.0 - 0.65 * u) + push_lo * (0.35 + 0.65 * u)
    push_env = smooth_envelope(n_push, sr, attack_s=0.068, release_s=0.24, power=1.5)
    out[:n_push] += push * push_env * 0.35

    # 2) Silky surface swish / turbulent water sheet (warm 340-1450 Hz, stays soft when pitched up)
    sw_start = int(round(0.028 * sr))
    n_sw = int(round(0.37 * sr))
    swish = make_band_noise(n_sw, sr, rng, 340.0, 1450.0, tilt=0.95)
    sw_env = smooth_envelope(n_sw, sr, attack_s=0.075, release_s=0.25, power=1.55)
    t_sw = np.arange(n_sw) / sr
    eddy = 0.86 + 0.14 * np.sin(2.0 * np.pi * 15.0 * t_sw + 0.5)
    out[sw_start : sw_start + n_sw] += swish * sw_env * eddy * 0.24

    # 3) Liquid wake & subtle trailing gurgle:
    #    Soft micro-bubble texture gives organic wetness without any prominent tone
    #    that could become tiring when repeated every 0.6-1.0 s.
    add_bubble_cloud(
        out,
        sr,
        rng,
        start_idx=int(round(0.048 * sr)),
        dur_s=0.25,
        count=20,
        f_min=480.0,
        f_max=1800.0,
        amp=0.095,
        circular=False,
        xi_range=(0.07, 0.12),
        damping_range=(1.8, 2.7),
        time_shape="beta",
    )
    # Small gentle trailing gurgle (5 warm, heavily damped bubbles tucked softly into the wake)
    add_bubble_cloud(
        out,
        sr,
        rng,
        start_idx=int(round(0.130 * sr)),
        dur_s=0.18,
        count=5,
        f_min=380.0,
        f_max=860.0,
        amp=0.105,
        circular=False,
        xi_range=(0.08, 0.13),
        damping_range=(1.65, 2.3),
        time_shape="uniform",
    )

    # Warm padded zero-phase filtering (no sub-85 Hz thump, gentle rolloff > 2.0 kHz for pitch-up safety)
    pad = int(0.05 * sr)
    padded = np.pad(out, (pad, pad))
    sos_hp = signal.butter(3, 85.0, btype="highpass", fs=sr, output="sos")
    sos_lp = signal.butter(3, 2050.0, btype="lowpass", fs=sr, output="sos")
    padded = signal.sosfiltfilt(sos_hp, padded)
    padded = signal.sosfiltfilt(sos_lp, padded)
    out = padded[pad : pad + n]

    # Clean click-free zero start and smooth decay before 0.45 s
    edge_env = smooth_envelope(n, sr, attack_s=0.032, release_s=0.095, power=1.55)
    out *= edge_env
    out[0] = 0.0
    out[-1] = 0.0

    # Gentle comfortable peak (-12.0 dBFS)
    peak = float(np.max(np.abs(out)))
    out *= db_to_lin(-12.0) / peak
    return out


def main() -> None:
    dither_rng = np.random.default_rng(999983)

    sea = make_sea(SR)
    write_wav_16bit(OUT_DIR / "sea.wav", sea, SR, dither_rng=dither_rng, exact_zero_edges=False)

    lap = make_lap(SR)
    write_wav_16bit(OUT_DIR / "lap.wav", lap, SR, dither_rng=dither_rng, exact_zero_edges=False)

    paddle = make_paddle(SR)
    write_wav_16bit(OUT_DIR / "paddle.wav", paddle, SR, dither_rng=dither_rng, exact_zero_edges=True)

    print("Generated sea.wav, lap.wav, paddle.wav")


if __name__ == "__main__":
    main()
