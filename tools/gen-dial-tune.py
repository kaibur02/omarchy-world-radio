#!/usr/bin/env python3
"""Generate assets/dial-tune.wav for World Radio Surf mode."""

import math
import os
import random
import struct
import sys
import wave

SAMPLE_RATE = 22050
DURATION_S = 0.140
ATTACK_S = 0.022
TARGET_PEAK_DBFS = -14.0
SEED = 20260927


def generate_dial_tune(out_path: str = "assets/dial-tune.wav") -> None:
    rng = random.Random(SEED)
    n_samples = int(SAMPLE_RATE * DURATION_S)
    attack_n = int(SAMPLE_RATE * ATTACK_S)
    dt = 1.0 / SAMPLE_RATE

    # 1-pole high-pass (450 Hz) + cascaded 2-pole low-pass (2400 Hz)
    rc_hp = 1.0 / (2.0 * math.pi * 450.0)
    a_hp = rc_hp / (rc_hp + dt)
    rc_lp = 1.0 / (2.0 * math.pi * 2400.0)
    a_lp = dt / (rc_lp + dt)

    x_prev = hp = lp1 = lp2 = 0.0
    phase = 0.0
    buf = []

    for i in range(n_samples):
        t = i / (n_samples - 1)

        # Stage 1: Warm bandpass-filtered analog static
        white = rng.uniform(-1.0, 1.0)
        hp = a_hp * (hp + white - x_prev)
        x_prev = white
        lp1 += a_lp * (hp - lp1)
        lp2 += a_lp * (lp1 - lp2)

        # Stage 2: Subtle downward heterodyne sweep (980 -> 580 Hz)
        freq = 980.0 - 400.0 * t
        phase += 2.0 * math.pi * freq * dt
        sweep = math.sin(phase) * (math.sin(math.pi * t) ** 1.5)

        # Stage 3: Asymmetric raised-cosine envelope (click-free fade-in/out)
        if i < attack_n:
            env = 0.5 * (1.0 - math.cos(math.pi * i / attack_n))
        else:
            u = (i - attack_n) / (n_samples - 1 - attack_n)
            env = (0.5 * (1.0 + math.cos(math.pi * u))) ** 1.25

        buf.append((lp2 + 0.18 * sweep) * env)

    # Stage 4: Remove DC offset and normalize to target peak dBFS (no clipping)
    mean = sum(buf) / n_samples
    buf = [s - mean for s in buf]
    peak = max(abs(s) for s in buf) or 1.0
    scale = (10.0 ** (TARGET_PEAK_DBFS / 20.0)) / peak
    pcm = [max(-32767, min(32767, int(round(s * scale * 32767.0)))) for s in buf]

    # Stage 5: Write 16-bit mono PCM WAV
    parent = os.path.dirname(out_path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    with wave.open(out_path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(struct.pack(f"<{len(pcm)}h", *pcm))


if __name__ == "__main__":
    path = sys.argv[1] if len(sys.argv) > 1 else "assets/dial-tune.wav"
    generate_dial_tune(path)
