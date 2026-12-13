#!/usr/bin/env python3
"""Synthesise the game's interaction SFX (code-made, no external assets)."""
import sys
from pathlib import Path

import numpy as np
import wave

SR = 44100


def env(n, attack=0.004, decay=0.18):
    t = np.arange(n) / SR
    e = np.ones(n)
    a = int(attack * SR)
    if a > 0:
        e[:a] = np.linspace(0.0, 1.0, a)
    return e * np.exp(-t / decay)


def sine(f, dur, amp=0.45, attack=0.004, decay=0.18, harm=0.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    sig = np.sin(2 * np.pi * f * t)
    if harm:
        sig = sig + harm * np.sin(4 * np.pi * f * t)
    return amp * env(n, attack, decay) * sig


def square(f, dur, amp=0.3, attack=0.003, decay=0.1):
    n = int(dur * SR)
    t = np.arange(n) / SR
    return amp * env(n, attack, decay) * np.sign(np.sin(2 * np.pi * f * t))


def delayed(sig, seconds):
    return np.pad(sig, (int(seconds * SR), 0))


def mix(*parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[: len(p)] += p
    return out


def write(path, sig):
    peak = float(np.max(np.abs(sig))) or 1.0
    sig = np.tanh(sig / peak * 1.2) * 0.5
    pcm = (sig * 32767.0).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def main(outdir):
    out = Path(outdir)
    out.mkdir(parents=True, exist_ok=True)
    sounds = {
        "open": mix(sine(523, 0.28, 0.5, 0.004, 0.22), delayed(sine(784, 0.22, 0.4, 0.004, 0.18), 0.08)),
        "coin": mix(sine(880, 0.08, 0.45, 0.002, 0.06), delayed(sine(1320, 0.1, 0.35, 0.002, 0.08), 0.055)),
        "goal": mix(
            sine(660, 0.3, 0.4, 0.004, 0.22),
            delayed(sine(880, 0.3, 0.35, 0.004, 0.22), 0.09),
            delayed(sine(1100, 0.35, 0.3, 0.004, 0.24), 0.18),
        ),
        "leave": square(170, 0.16, 0.3, 0.003, 0.1),
        "tick": sine(700, 0.035, 0.35, 0.002, 0.03),
        "settle": mix(sine(440, 0.35, 0.35, 0.006, 0.28), sine(554, 0.35, 0.3, 0.006, 0.28)),
        "protect": mix(sine(440, 0.3, 0.35, 0.006, 0.24), delayed(sine(554, 0.3, 0.3, 0.006, 0.24), 0.12)),
    }
    for name, sig in sounds.items():
        write(out / f"{name}.wav", sig)
        print("wrote", out / f"{name}.wav")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "assets/audio/sfx")
