"""Soundtrack for the tama promo: upbeat but soft, happy and soothing.

112 BPM, IV-V-iii-vi in C major (Fmaj7 - G6 - Em7 - Am7). Warm pads that
breathe with the kick, marimba-style plucks, a round sub bass, soft
four-on-the-floor kick with finger snaps and shakers, all through a gentle
reverb. Scene cuts get airy swells; UI moments get in-key marimba notes.
Cue times come from cues.json, written by ../scripts-cues.mjs from the
video timeline. Everything is synthesised here.

Usage: python3 make_audio.py  ->  ../public/soundtrack.wav
"""
import json
import wave
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
CUES = json.loads((HERE / "cues.json").read_text())
SR = 44100
DURATION = CUES["duration"] + 0.6
BPM = 112
BEAT = 60 / BPM
BAR = BEAT * 4
DROP = CUES["drop"]      # beat comes in at the first cut
OUTRO = CUES["outro"]    # drums leave for the logo
rng = np.random.default_rng(11)

n = int(SR * DURATION)
t = np.arange(n) / SR


def hz(name: str) -> float:
    names = {"C": -9, "D": -7, "E": -5, "F": -4, "G": -2, "A": 0, "B": 2}
    semis = names[name[0]] + (1 if "#" in name else 0) - (1 if "b" in name[1:-1] else 0) + (int(name[-1]) - 4) * 12
    return 440.0 * 2 ** (semis / 12)


def fft_filter(x: np.ndarray, lo: float = 0, hi: float = SR / 2) -> np.ndarray:
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / SR)
    mask = np.ones_like(f)
    if lo > 0: mask *= 1 / (1 + (lo / np.maximum(f, 1)) ** 4)
    if hi < SR / 2: mask *= 1 / (1 + (f / hi) ** 4)
    return np.fft.irfft(X * mask, len(x))


def reverb(x: np.ndarray, seconds: float = 2.4, damp: float = 5000) -> np.ndarray:
    length = int(seconds * SR)
    ir = rng.standard_normal(length) * np.exp(-np.arange(length) / SR * (6.9 / seconds))
    ir = fft_filter(ir, 200, damp)
    ir /= np.sqrt(np.sum(ir ** 2))
    size = 1 << int(np.ceil(np.log2(len(x) + length)))
    y = np.fft.irfft(np.fft.rfft(x, size) * np.fft.rfft(ir, size), size)[: len(x)]
    return y


def place(buf, start, sig, gain=1.0):
    i = int(start * SR)
    if i >= len(buf) or i + len(sig) <= 0: return
    j = min(len(buf), i + len(sig))
    buf[max(i, 0):j] += sig[max(0, -i): j - i] * gain


def adsr(length, a, d, s, r):
    e = np.full(length, s, dtype=float)
    A, D, R = int(a * SR), int(d * SR), int(r * SR)
    if A: e[:A] = np.linspace(0, 1, A)
    if D: e[A:A + D] = np.linspace(1, s, min(D, max(length - A, 0)))[: len(e[A:A + D])]
    if R: e[-R:] *= np.linspace(1, 0, R)
    return e


CHORDS = [  # (bass root, chord tones)
    ("F2", ["F3", "A3", "C4", "E4"]),
    ("G2", ["G3", "B3", "D4", "E4"]),
    ("E2", ["E3", "G3", "B3", "D4"]),
    ("A2", ["A3", "C4", "E4", "G4"]),
]
PENTA = ["C5", "D5", "E5", "G5", "A5", "C6"]
bars = int(DURATION / BAR) + 2
chord_at = lambda sec: CHORDS[int(max(sec, 0) / BAR) % 4]

# Sidechain: everything melodic ducks gently on each kick, the "breathing" feel.
beat_phase = (t % BEAT) / BEAT
duck = 1 - 0.38 * np.exp(-beat_phase * 7)
duck = np.where(t < DROP, 1.0, np.where(t > OUTRO + BEAT, 1.0, duck))

# Warm pad: sine + soft triangle stacks, slow attack, one chord per bar.
pad = np.zeros(n)
for b in range(bars):
    start = b * BAR
    L = int(BAR * SR * 1.15)
    tt = np.arange(L) / SR
    sig = np.zeros(L)
    for k, nm in enumerate(chord_at(start + 0.01)[1]):
        f = hz(nm)
        for det in (-0.07, 0.07):
            ff = f * 2 ** (det / 12)
            tri = 2 * np.abs(2 * ((tt * ff + 0.25 * k) % 1) - 1) - 1
            sig += 0.6 * np.sin(2 * np.pi * ff * tt) + 0.25 * tri
    sig *= adsr(L, 0.5, 0.4, 0.85, 0.9) * (1 + 0.04 * np.sin(2 * np.pi * 0.25 * tt))
    place(pad, start, sig, 0.035)
pad = fft_filter(pad, 90, 2600)

# Keys: soft bell-ish chord stabs on the off-beats once the beat is in.
keys = np.zeros(n)
KL = int(0.5 * SR); kt = np.arange(KL) / SR
for k in range(int(DURATION / (BEAT / 2))):
    s = k * BEAT / 2
    if k % 2 == 0 or s < DROP or s > OUTRO: continue
    stab = np.zeros(KL)
    for nm in chord_at(s)[1][1:]:
        f = hz(nm) * 2
        stab += np.sin(2 * np.pi * f * kt) + 0.25 * np.sin(2 * np.pi * f * 3.01 * kt) * np.exp(-kt * 14)
    place(keys, s, stab * np.exp(-kt * 7), 0.016)

# Marimba plucks: a lilting pentatonic line on 8ths (sparser in the intro).
mar = np.zeros(n); mar_r = np.zeros(n)
ML = int(0.6 * SR); mt = np.arange(ML) / SR
def marimba(f, decay=9.0):
    return (np.sin(2 * np.pi * f * mt) + 0.35 * np.sin(2 * np.pi * f * 4 * mt) * np.exp(-mt * 30)) * np.exp(-mt * decay)
pattern = [0, 2, 4, 2, 3, 1, 4, 5, 2, 4, 3, 1, 0, 2, 1, 3]
for k in range(int(DURATION / (BEAT / 2))):
    s = k * BEAT / 2
    if s > OUTRO + BAR: break
    if s < DROP and k % 4: continue
    if s >= DROP and k % 8 == 7: continue  # leave a little air
    f = hz(PENTA[pattern[k % 16]])
    place(mar if k % 2 == 0 else mar_r, s, marimba(f), 0.06 if s >= DROP else 0.045)

# Round sub bass: root on the beat, octave on the "and".
bass = np.zeros(n)
BL = int(BEAT * 0.9 * SR); bt = np.arange(BL) / SR
for k in range(int(DURATION / (BEAT / 2))):
    s = k * BEAT / 2
    if s < DROP or s > OUTRO: continue
    f = hz(chord_at(s)[0]) * (2 if k % 2 else 1)
    note = np.sin(2 * np.pi * f * bt) + 0.15 * np.sin(4 * np.pi * f * bt)
    place(bass, s, note * adsr(BL, 0.005, 0.1, 0.7, 0.08), 0.11 if k % 2 == 0 else 0.06)

# Drums.
drums = np.zeros(n)
KK = int(0.35 * SR); kkt = np.arange(KK) / SR
kick = np.sin(2 * np.pi * (52 * kkt + (95 - 52) / 22 * (1 - np.exp(-22 * kkt)))) * np.exp(-kkt * 9)
kick += 0.15 * fft_filter(rng.standard_normal(KK), 1500, 6000) * np.exp(-kkt * 120)
SN = int(0.18 * SR); snt = np.arange(SN) / SR
snap = fft_filter(rng.standard_normal(SN), 1200, 5500) * np.exp(-snt * 40)
SH = int(0.06 * SR); sht = np.arange(SH) / SR
shaker = fft_filter(rng.standard_normal(SH), 5000, 12000) * np.sin(np.pi * sht / sht[-1]) ** 2
for k in range(int(DURATION / BEAT)):
    s = k * BEAT
    if s < DROP - 0.01 or s > OUTRO: continue
    place(drums, s, kick, 0.42)
    if k % 2 == 1: place(drums, s, snap, 0.13)
    for q in range(4):
        place(drums, s + q * BEAT / 4, shaker, 0.03 if q % 2 else 0.016)

# Transitions: airy swell into each cut, a soft "air" tail after.
sfx = np.zeros(n)
WL = int(1.0 * SR); wt = np.linspace(0, 1, WL)
for c in CUES["cuts"]:
    noise = fft_filter(rng.standard_normal(WL), 600, 4500)
    swell = noise * (wt ** 3) * np.exp(-((wt - 0.92) ** 2) / 0.01)
    place(sfx, c - 0.9, swell, 0.12)
    place(sfx, c, fft_filter(rng.standard_normal(WL), 2000, 9000) * np.exp(-wt * 6), 0.012)

# UI moments: in-key marimba notes, a little brighter.
for i, p in enumerate(CUES["pops"]):
    f = hz(["E5", "G5", "C6", "A5", "D6"][i % 5])
    place(sfx, p, marimba(f, 7), 0.1)

# Logo moments: soft bell chords at the start and end.
BLL = int(4 * SR); blt = np.arange(BLL) / SR
def bell(notes):
    return sum(np.sin(2 * np.pi * hz(nm) * 2 * blt) + 0.2 * np.sin(2 * np.pi * hz(nm) * 5.4 * blt) * np.exp(-blt * 4) for nm in notes) * np.exp(-blt * 0.9)
place(sfx, 0.15, bell(["C4", "E4", "G4"]), 0.035)
place(sfx, OUTRO + 0.1, bell(["F3", "A3", "C4", "E4"]), 0.045)

melodic = (pad + keys + mar + mar_r) * duck
wet = reverb(melodic + 0.6 * sfx, 2.6)
dry = melodic + bass * duck ** 0.5 + drums + sfx
left = dry + 0.35 * wet + 0.12 * (mar - mar_r)
right = dry + 0.35 * np.roll(wet, int(0.013 * SR)) - 0.12 * (mar - mar_r)
stereo = np.stack([left, right], axis=1)

fade = np.ones(n)
fade[: int(0.8 * SR)] = np.linspace(0, 1, int(0.8 * SR))
tail = int(2.6 * SR)
fade[-tail:] = np.linspace(1, 0, tail) ** 1.5
stereo *= fade[:, None]
stereo = np.tanh(stereo * 2.2) / np.tanh(2.2)  # gentle glue
stereo *= 0.84 / np.max(np.abs(stereo))

out = HERE.parent / "public" / "soundtrack.wav"
with wave.open(str(out), "wb") as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes((stereo * 32767).astype("<i2").tobytes())
print(f"wrote {out} ({DURATION:.1f}s, {BPM} BPM, drop at {DROP:.2f}s)")
