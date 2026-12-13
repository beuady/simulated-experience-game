#!/usr/bin/env python3
"""Synthesise a seamless morning-loop BGM for 早点 (code-made, no external assets).

72 BPM, 8 bars, Cmaj7–Am7–Fmaj7–G7 with a pentatonic melody, soft pad, bass and
light percussion. The composition is rendered with a 1.5 s tail that is
cross-faded into the head, so the .ogg loops without a seam.
"""
import sys
import wave

import numpy as np

SR = 44100
BPM = 72.0
BEAT = 60.0 / BPM
BAR = 4.0 * BEAT
BARS = 8
LOOP = BAR * BARS
TAIL = 1.5
TOTAL = LOOP + TAIL
N = int(round(TOTAL * SR))
t = np.arange(N, dtype=np.float64) / SR

CHORDS = [
    [48, 52, 55, 59],  # Cmaj7
    [45, 48, 52, 55],  # Am7
    [41, 45, 48, 52],  # Fmaj7
    [43, 47, 50, 53],  # G7
    [48, 52, 55, 59],
    [45, 48, 52, 55],
    [50, 53, 57, 60],  # Dm7
    [43, 47, 50, 53],
]
ROOTS = [36, 33, 29, 31, 36, 33, 38, 31]
MELODY = [
    [(76, 0.0, 1.0), (79, 1.5, 0.5), (81, 2.5, 1.0)],
    [(79, 0.0, 0.75), (76, 1.0, 0.75), (74, 2.0, 1.0)],
    [(72, 0.0, 1.0), (76, 1.5, 0.5), (79, 2.5, 1.0)],
    [(77, 0.0, 1.0), (76, 1.5, 0.5), (74, 2.5, 1.0)],
    [(76, 0.0, 1.0), (79, 1.5, 0.5), (81, 2.5, 1.0)],
    [(81, 0.0, 0.75), (79, 1.0, 0.75), (76, 2.0, 1.0)],
    [(77, 0.0, 1.0), (74, 1.5, 0.5), (72, 2.5, 1.0)],
    [(74, 0.0, 1.0), (76, 1.0, 0.5), (79, 1.5, 1.0), (74, 2.75, 0.75)],
]


def hz(midi):
    return 440.0 * 2.0 ** ((midi - 69) / 12.0)


def tone(freq, start, dur, amp, attack, release, harmonic=0.0):
    x = t - start
    env = np.zeros(N)
    a = (x >= 0) & (x < attack)
    env[a] = x[a] / attack
    body_end = max(attack, dur - release)
    b = (x >= attack) & (x < body_end)
    env[b] = 1.0
    if release > 0.0:
        r = (x >= body_end) & (x < dur)
        env[r] = (dur - x[r]) / release
    phase = 2.0 * np.pi * freq * x
    sig = np.sin(phase)
    if harmonic > 0.0:
        sig = sig + harmonic * np.sin(2.0 * phase)
    return amp * env * sig


def main(path):
    rng = np.random.default_rng(1)
    buf = np.zeros(N)
    for bar in range(BARS):
        start = bar * BAR
        for midi in CHORDS[bar]:
            buf += tone(hz(midi), start, BAR, 0.045, 0.35, 0.55, 0.08)
        buf += tone(hz(ROOTS[bar]), start, BAR, 0.11, 0.04, 0.7)
        for midi, off, dur in MELODY[bar]:
            length = dur * BEAT
            buf += tone(hz(midi), start + off * BEAT, length, 0.13, 0.006, min(0.35, length * 0.6), 0.25)
        for beat in (0.0, 2.0):
            x = t - (start + beat * BEAT)
            seg = (x >= 0) & (x < 0.18)
            xseg = x[seg]
            phase = 2.0 * np.pi * (55.0 * xseg - (17.0 / (2.0 * 0.18)) * xseg ** 2)
            buf[seg] += 0.16 * np.exp(-xseg / 0.06) * np.sin(phase)
        for beat in (0.5, 1.5, 2.5, 3.5):
            x = t - (start + beat * BEAT)
            seg = (x >= 0) & (x < 0.05)
            noise = rng.standard_normal(int(seg.sum()))
            noise = np.diff(noise, prepend=0.0)
            buf[seg] += 0.02 * np.exp(-x[seg] / 0.012) * noise

    loop_n = int(round(LOOP * SR))
    tail_n = N - loop_n
    out = buf[:loop_n].copy()
    for i in range(tail_n):
        w = i / tail_n
        out[i] = out[i] * w + buf[loop_n + i] * (1.0 - w)

    out = np.tanh(out * 1.2)
    peak = float(np.max(np.abs(out)))
    if peak > 0.0:
        out *= 0.6 / peak
    pcm = (np.clip(out, -1.0, 1.0) * 32767.0).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print(f"wrote {path}: {LOOP:.2f}s loop, {len(pcm)} samples")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "assets/audio/morning_loop.wav")
