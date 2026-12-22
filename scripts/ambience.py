#!/usr/bin/env python3
"""Synthesizes the background loops in Resources/ambience. Needs numpy, ffmpeg and afconvert.

Everything is computed on a circle, so the end of a loop runs into its start. Each file also
repeats PAD seconds on both sides: players loop the middle, and encoder delay does no harm.
Usage: scripts/ambience.py [name ...]
"""
import json, os, re, subprocess, sys, tempfile, wave
from concurrent.futures import ProcessPoolExecutor
import numpy as np

SR, PAD, LOUDNESS = 44100, 0.25, -27
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../Resources/ambience")
NATURE, MUSIC = 48.0, 51.2  # Seconds. MUSIC is 16 bars at 75 bpm.
BEAT = 0.8


class Loop:
    def __init__(self, seconds, seed):
        self.n, self.seconds = int(round(seconds * SR)), seconds
        self.t = np.arange(self.n) / SR
        self.r = np.random.default_rng(seed)
        self.x = np.zeros((2, self.n))

    def noise(self, shape):
        """Stereo noise whose spectrum follows shape(frequencies), at RMS 1."""
        f = np.fft.rfftfreq(self.n, 1 / SR)
        s = self.r.normal(size=(2, f.size)) + 1j * self.r.normal(size=(2, f.size))
        y = np.fft.irfft(s * shape(np.maximum(f, 1)), self.n)
        return y / y.std()

    def drift(self, low, high, cycles=9):
        """Slow random movement between low and high."""
        y = sum(np.sin(2 * np.pi * (k * self.t / self.seconds + self.r.random())) / k ** .5 for k in range(1, cycles + 1))
        return low + (high - low) * (y - y.min()) / (y.max() - y.min())

    def add(self, sound, at, gain=1.0, pan=0.0):
        i = (int(at * SR) + np.arange(sound.shape[-1])) % self.n
        a = (pan + 1) * np.pi / 4
        self.x[0][i] += sound * gain * np.cos(a)
        self.x[1][i] += sound * gain * np.sin(a)

    def filter(self, shape):
        f = np.maximum(np.fft.rfftfreq(self.n, 1 / SR), 1)
        self.x = np.fft.irfft(np.fft.rfft(self.x) * shape(f), self.n)

    def reverb(self, seconds, mix, bright=3000):
        t = np.arange(min(self.n, int(seconds * 2 * SR))) / SR
        ir = self.r.normal(size=(2, t.size)) * np.exp(-6.9 * t / seconds) * np.minimum(1, t / .012)
        ir /= np.sqrt((ir ** 2).sum(1, keepdims=True))
        f = np.fft.rfftfreq(self.n, 1 / SR)
        wet = np.fft.irfft(np.fft.rfft(self.x) * np.fft.rfft(ir, self.n) * low(bright)(np.maximum(f, 1)), self.n)
        self.x = self.x * (1 - mix) + wet * mix

    def wobble(self, depth=.0009):
        """Tape wow and flutter."""
        d = depth * np.sin(2 * np.pi * round(.55 * self.seconds) * self.t / self.seconds)
        d += depth * .12 * np.sin(2 * np.pi * round(6.3 * self.seconds) * self.t / self.seconds)
        p = (np.arange(self.n) + d * SR) % self.n
        i = p.astype(int); f = p - i
        self.x = self.x[:, i] * (1 - f) + self.x[:, (i + 1) % self.n] * f


low = lambda c, k=2: lambda f: 1 / np.sqrt(1 + (f / c) ** (2 * k))
high = lambda c, k=2: lambda f: 1 / np.sqrt(1 + (c / f) ** (2 * k))
band = lambda a, b, tilt=0, k=2: lambda f: high(a, k)(f) * low(b, k)(f) * (f / 1000) ** tilt
hz = lambda note: 440 * 2 ** ((note - 69) / 12)
time = lambda s: np.arange(int(s * SR)) / SR


def fade(y, s=.004):
    n = int(s * SR)
    y[:n] *= np.linspace(0, 1, n); y[-n:] *= np.linspace(1, 0, n)
    return y


def drops(l, per_second, lo, hi, gain):
    for _ in range(int(per_second * l.seconds)):
        f, t = l.r.uniform(lo, hi), time(.03)
        y = np.sin(2 * np.pi * f * t * (1 + 4 * t)) * np.exp(-t * l.r.uniform(150, 500))
        l.add(fade(y, .0008), l.r.random() * l.seconds, gain * l.r.lognormal(0, .7), l.r.uniform(-.9, .9))


def rain():
    l = Loop(NATURE, 1)
    l.x += l.noise(band(500, 9000, -.45)) * .1 * l.drift(.8, 1.1)
    l.x += l.noise(band(120, 500, -.3)) * .025
    drops(l, 130, 900, 5200, .06)
    drops(l, 5, 500, 1500, .13)
    return l


def storm():
    l = Loop(NATURE, 2)
    l.x += l.noise(band(250, 5500, -.6)) * .12 * l.drift(.65, 1.2)
    drops(l, 90, 600, 3500, .05)
    for at, gain in ((3, .8), (16, .45), (27, 1), (39, .55)):
        s = 9.0; t = time(s)
        roll = sum(a * np.exp(-((t - c) / w) ** 2) for a, c, w in zip(
            l.r.uniform(.3, 1, 7), np.sort(l.r.uniform(.3, 5, 7)), l.r.uniform(.25, .9, 7)))
        f = np.maximum(np.fft.rfftfreq(t.size, 1 / SR), 1)
        body = np.fft.irfft(np.fft.rfft(l.r.normal(size=t.size)) * band(45, 130, -.5)(f), t.size)
        edge = np.fft.irfft(np.fft.rfft(l.r.normal(size=t.size)) * band(130, 600, -.8)(f), t.size)
        y = body / body.std() * roll + .35 * edge / edge.std() * roll * np.exp(-t / 1.5)
        l.add(fade(y * np.minimum(1, (s - t) / 2), .05), at, .17 * gain, l.r.uniform(-.5, .5))
    return l


def ocean():
    l = Loop(NATURE, 3)
    l.x += l.noise(band(50, 350, -.7)) * .045
    rumble, wash, hiss = l.noise(band(90, 900, -.7)), l.noise(band(400, 4000, -.6)), l.noise(band(2500, 9000, -.4))
    for at, size in ((2, 1), (10.5, .7), (18, .95), (27, .6), (34.5, 1), (42, .75)):
        for ch, lag in ((0, 0), (1, l.r.uniform(-.5, .5))):
            d = (l.t - at - lag + l.seconds / 2) % l.seconds - l.seconds / 2
            swell = lambda c, up, down: np.where(d < c, np.exp(-((d - c) / up) ** 2), np.exp(-((d - c) / down) ** 2))
            l.x[ch] += size * (.11 * rumble[ch] * swell(0, 2.0, 1.8) + .1 * wash[ch] * swell(.9, 1.3, 2.6) + .035 * hiss[ch] * swell(2, 1.2, 3.2))
    return l


def fire():
    l = Loop(NATURE, 4)
    l.x += l.noise(band(60, 420, -.6)) * .026 * l.drift(.6, 1.2, 60)
    l.x += l.noise(band(700, 5000, -.8)) * .012 * l.drift(.5, 1.3, 90)
    times = np.concatenate([l.r.random(480) * l.seconds] + [c + l.r.exponential(.12, 14) for c in l.r.random(26) * l.seconds])
    for at in times:
        t = time(.02)
        y = l.r.normal(size=t.size) * np.exp(-t * l.r.uniform(400, 2200))
        y += .8 * np.sin(2 * np.pi * l.r.uniform(700, 3200) * t) * np.exp(-t * 600)
        l.add(fade(y, .0004), at, min(.35, .055 * l.r.lognormal(0, .9)), l.r.uniform(-.6, .6))
    return l


def night():
    l = Loop(NATURE, 5)
    l.x += l.noise(band(150, 900, -.7)) * .007 * l.drift(.5, 1.3)
    l.x += l.noise(band(3000, 7000)) * .0022
    for f, every, pulses, gain, pan in ((4150, .75, 3, .028, -.6), (4480, .96, 4, .02, .55), (3850, 1.2, 3, .014, .1), (4900, .6, 2, .008, -.2)):
        level, start = l.drift(0, 1), l.r.random()
        for k in range(int(round(l.seconds / every))):
            at = start + k * every + l.r.uniform(-.01, .01)
            for p in range(pulses):
                t = time(.022)
                y = np.sin(2 * np.pi * f * t) * np.sin(np.pi * t / .022) ** 2
                l.add(y, at + p * .034, gain * (.25 + .75 * level[int(at * SR) % l.n]), pan)
    l.reverb(.7, .3, 6000)
    return l


def train():
    l = Loop(NATURE, 6)
    l.x += l.noise(band(40, 260, -.6)) * .04 * l.drift(.8, 1.1, 40)
    l.x += l.noise(band(300, 2200, -.9)) * .02 * l.drift(.6, 1.2)
    t = time(.16)
    for k in range(30):
        for lag, gain in ((0, 1), (.17, .8), (.62, .55), (.79, .45)):
            f = np.maximum(np.fft.rfftfreq(t.size, 1 / SR), 1)
            y = np.fft.irfft(np.fft.rfft(l.r.normal(size=t.size)) * band(120, 700, -.4)(f), t.size)
            y = y / y.std() * np.exp(-t * 45) + 1.2 * np.sin(2 * np.pi * 85 * t) * np.exp(-t * 30)
            l.add(fade(y, .003), k * 1.6 + lag + l.r.uniform(-.006, .006), .11 * gain * l.r.uniform(.8, 1.1), .25 if lag > .5 else -.25)
    l.reverb(.4, .2, 1500)
    return l


def crackle(l, gain, rate=14):
    for _ in range(int(rate * l.seconds)):
        t = time(.004)
        y = l.r.normal(size=t.size) * np.exp(-t * l.r.uniform(900, 3500))
        l.add(fade(y, .0002), l.r.random() * l.seconds, min(6 * gain, gain * l.r.lognormal(0, .8)), l.r.uniform(-.5, .5))


def vinyl():
    l = Loop(NATURE, 7)
    turn = .75 + .25 * np.sin(2 * np.pi * 27 * l.t / l.seconds)
    l.x += l.noise(band(500, 7000, -.4)) * .018 * turn
    l.x += l.noise(band(30, 120)) * .006
    crackle(l, .035, 26)
    for k in range(27):
        crackle_at = k * l.seconds / 27 + .3
        t = time(.012)
        l.add(fade(l.r.normal(size=t.size) * np.exp(-t * 500), .0005), crackle_at, .05, .2)
    return l


CHORDS = [(41, (57, 60, 64, 67)), (40, (55, 59, 62, 64)), (38, (53, 57, 60, 64)), (43, (53, 57, 59, 64)),
          (36, (55, 59, 62, 64)), (45, (55, 60, 64, 67)), (38, (53, 57, 60, 64)), (43, (53, 57, 60, 62))]
BAR = 4 * BEAT
SCALE = (72, 74, 76, 79, 81, 84)


def piano(note, s, hard=1.0):
    """Electric piano: two sine pairs, brighter at the start."""
    t = time(s); f = hz(note)
    y = np.sin(2 * np.pi * f * t + 1.3 * hard * np.exp(-t * 3.5) * np.sin(2 * np.pi * f * t))
    y += .18 * hard * np.exp(-t * 14) * np.sin(2 * np.pi * 7 * f * t)
    return fade(y * np.exp(-t * (1.1 + note / 90)) * np.minimum(1, (s - t) / .25), .004)


def tune(l, voice, gain, chance, seconds=2.4):
    """A sparse melody that repeats every four bars, with small changes."""
    base = [(s, l.r.integers(len(SCALE))) for s in range(32) if l.r.random() < chance]
    for part in range(4):
        for s, i in base:
            if l.r.random() < .2: continue
            if l.r.random() < .25: i = (i + l.r.integers(-1, 2)) % len(SCALE)
            swing = .06 if s % 2 else 0
            l.add(voice(SCALE[i], seconds), part * 4 * BAR + s * BEAT / 2 + swing, gain * l.r.uniform(.6, 1), l.r.uniform(-.4, .4))


def comp(l, gain, voice=piano, hits=((0, 3.0), (1.5, 1.6))):
    for bar in range(16):
        for at, s in hits:
            for k, note in enumerate(CHORDS[bar % 8][1]):
                l.add(voice(note, s), bar * BAR + at * BEAT + k * .014 + l.r.uniform(0, .01), gain * l.r.uniform(.8, 1), -.3 + .2 * k)


def beat():
    l = Loop(MUSIC, 8)
    comp(l, .085)
    tune(l, piano, .06, .2, 1.8)
    l.filter(low(1900))
    l.reverb(1.1, .2)
    duck = np.ones(l.n)
    t = time(.35)
    kick = fade(np.sin(2 * np.pi * (48 * t + 5.5 * (1 - np.exp(-t * 28)))) * np.exp(-t * 11), .003)
    f = np.maximum(np.fft.rfftfreq(time(.2).size, 1 / SR), 1)
    drums = Loop(MUSIC, 80)
    for bar in range(16):
        for at in (0, 2.5) if bar % 2 else (0, 1.75, 2.5):
            s = (bar * 4 + at) * BEAT
            drums.add(kick, s, .3)
            i = (int(s * SR) + np.arange(int(.3 * SR))) % l.n
            duck[i] = np.minimum(duck[i], np.linspace(.55, 1, i.size))
        for at in (1, 3):
            t2 = time(.2)
            y = np.fft.irfft(np.fft.rfft(drums.r.normal(size=t2.size)) * band(700, 4500)(f), t2.size)
            y = y / y.std() * np.exp(-t2 * 24) + .8 * np.sin(2 * np.pi * 185 * t2) * np.exp(-t2 * 30)
            drums.add(fade(y, .002), (bar * 4 + at) * BEAT + .012, .075, .05)
        for k in range(8):
            t3 = time(.05)
            y = np.diff(drums.r.normal(size=t3.size + 1)) * np.exp(-t3 * 90)
            drums.add(fade(y, .001), (bar * 4 + k / 2) * BEAT + (.07 if k % 2 else 0), .022 * (.6 if k % 2 else 1) * drums.r.uniform(.7, 1), .25)
        for at, s, up in ((0, 1.1, 0), (2.5, .9, 0), (3.5, .4, 7 if bar % 4 == 3 else 0)):
            t4 = time(s); note = hz(CHORDS[bar % 8][0] + up)
            y = np.tanh(1.4 * np.sin(2 * np.pi * note * t4)) * np.minimum(1, (s - t4) / .1)
            l.add(fade(y, .008), (bar * 4 + at) * BEAT, .1)
    drums.filter(low(6500))
    l.x = l.x * duck + drums.x
    l.wobble()
    crackle(l, .006, 9)
    l.x += l.noise(band(800, 6000, -.4)) * .0025
    l.x = np.tanh(l.x * 1.3)
    return l


def keys():
    l = Loop(MUSIC, 9)
    comp(l, .07, hits=((0, 4.2),))
    for bar in range(16): l.add(piano(CHORDS[bar % 8][0] + 12, 3.2, .4), bar * BAR, .06)
    tune(l, piano, .065, .26, 3)
    l.filter(low(2600))
    l.reverb(2.2, .35)
    l.wobble()
    crackle(l, .003, 6)
    return l


def pluck(note, s):
    """Karplus-Strong string, computed one period at a time."""
    n = int(SR / hz(note)); r = np.random.default_rng(note)
    p = np.convolve(r.uniform(-1, 1, n), np.ones(9) / 9, "same"); p -= p.mean()
    out = []
    for _ in range(int(s * SR / n) + 1):
        out.append(p); p = .996 * (.5 * p + .25 * np.roll(p, 1) + .25 * np.roll(p, -1))
    y = np.concatenate(out)[:int(s * SR)]
    return fade(y / np.abs(y).max() * np.minimum(1, (s - time(s)[:y.size]) / .3), .002)


def guitar():
    l = Loop(MUSIC, 10)
    for bar in range(16):
        root, notes = CHORDS[bar % 8]
        l.add(pluck(root + 12, 3), bar * BAR, .12)
        order = (0, 2, 1, 3, 2, 1, 3) if bar % 2 else (0, 1, 2, 3, 1, 2, 0)
        for k, i in enumerate(order):
            at = (k + 1) * BEAT / 2 + (.05 if k % 2 == 0 else 0) + l.r.uniform(-.008, .008)
            l.add(pluck(notes[i], 2.2), bar * BAR + at, .085 * l.r.uniform(.7, 1), -.25 + .15 * i)
    tune(l, pluck, .05, .1)
    l.filter(lambda f: high(90)(f) * low(2800)(f))
    l.reverb(1.6, .28)
    l.wobble(.0006)
    crackle(l, .003, 6)
    return l


def pad():
    l = Loop(MUSIC, 11)
    s = 2 * BAR + 4; t = time(s)
    env = np.sin(np.pi * np.minimum(1, t / 4) / 2) ** 2 * np.sin(np.pi * np.minimum(1, (s - t) / 4) / 2) ** 2
    for part in range(8):
        root, notes = CHORDS[(part * 2) % 8 if part < 4 else (part * 2 + 1) % 8]
        for k, note in enumerate((root + 12,) + notes + (notes[1] + 12,)):
            for cents in (-7, 0, 6):
                f = hz(note + cents / 100)
                y = sum(np.sin(2 * np.pi * f * h * t + l.r.random() * 6.3) / h ** 1.8 for h in range(1, 6))
                l.add(y * env, part * 2 * BAR, .022, -.6 + .24 * k)
    l.filter(low(1500))
    l.x *= l.drift(.8, 1.1)
    l.reverb(4, .5, 2500)
    l.x += l.noise(band(1500, 7000, -.5)) * .0015
    return l


NAMES = dict(rain=rain, storm=storm, ocean=ocean, fire=fire, night=night, train=train, vinyl=vinyl, beat=beat, keys=keys, guitar=guitar, pad=pad)


def loudness(path):
    log = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-af", "ebur128=peak=true", "-f", "null", "-"], capture_output=True, text=True).stderr
    return float(re.findall(r"I:\s+(-?[\d.]+) LUFS", log)[-1])


def save(path, x):
    with wave.open(path, "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((np.clip(x, -1, 1).T * 32767).astype("<i2").tobytes())


def build(name):
    l = NAMES[name]()
    x = l.x - l.x.mean(1, keepdims=True)
    x *= .5 / np.abs(x).max()
    pad_n = int(PAD * SR)
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, "a.wav")
        save(p, x)
        x *= 10 ** ((LOUDNESS - loudness(p)) / 20)
        peak = np.abs(x).max()
        x = np.where(np.abs(x) > .5, np.sign(x) * (.5 + .4 * np.tanh((np.abs(x) - .5) / .4)), x)
        save(p, np.concatenate([x[:, -pad_n:], x, x[:, :pad_n]], 1))
        out = os.path.join(OUT, name + ".m4a")
        subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "-b", "112000", "-q", "127", p, out], check=True)
    seam = np.abs(x[:, 0] - x[:, -1]).max()
    return name, l.seconds, round(float(peak), 2), round(float(seam), 3), round(loudness(out), 1), os.path.getsize(out) // 1024


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    with ProcessPoolExecutor(5) as pool:
        for row in pool.map(build, sys.argv[1:] or NAMES):
            print("%-7s %.1fs  peak %.2f  seam %.3f  %.1f LUFS  %d KB" % row)
    json.dump([{"id": n, "start": PAD, "seconds": MUSIC if n in ("beat", "keys", "guitar", "pad") else NATURE} for n in NAMES],
              open(os.path.join(OUT, "index.json"), "w"), indent=1)
