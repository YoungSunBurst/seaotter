"""Take agy's version of the chosen sounds, as loud as ours were, so the game's balance stays."""
import sys, wave, numpy as np
from pathlib import Path
ours, theirs, out = map(Path, sys.argv[1:4]); picks = sys.argv[4:]
def read(p):
    w = wave.open(str(p)); return np.frombuffer(w.readframes(w.getnframes()), "<i2") / 32768
def loud(x):  # loudest 100 ms
    win = 4410; e = np.convolve(x ** 2, np.ones(win) / win, "valid") if len(x) > win else [np.mean(x ** 2)]
    return np.sqrt(np.max(e))
for n in picks:
    a, b = read(ours / f"{n}.wav"), read(theirs / f"{n}.wav")
    g = loud(a) / loud(b); g = min(g, 10 ** (-1 / 20) / np.abs(b).max())
    y = b * g
    with wave.open(str(out / f"{n}.wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(44100); w.writeframes((y * 32767).round().astype("<i2").tobytes())
    print(f"{n:8} gain {20*np.log10(g):+5.1f} dB  peak {20*np.log10(np.abs(y).max()):5.1f}")
