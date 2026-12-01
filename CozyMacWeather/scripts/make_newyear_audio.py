#!/usr/bin/env python3
"""New Year's Eve audio, synthesised like the Christmas music (scripts/make_music.py): two public-domain tunes, on
the same music box and as a party band (Auld Lang Syne, The Blue Danube), and the party's sound effects — a rocket going up,
its burst, crackle, a champagne cork, a balloon popping and a party horn.

    python3 scripts/make_newyear_audio.py   ->  Sources/Resources/Sounds/newyear_*.m4a, firework_*.m4a, …
"""
import math, random
import make_music as mm
from make_music import RATE, freq, music_box, bass, write

TUNES = {
    # Auld Lang Syne (G major, 4/4): verse and chorus.
    "auld_lang_syne": (96, [
        ("D4", 1), ("G4", 1.5), ("G4", .5), ("G4", 1), ("B4", 1), ("A4", 1.5), ("G4", .5), ("A4", 1), ("B4", 1),
        ("G4", 1.5), ("G4", .5), ("B4", 1), ("D5", 1), ("E5", 3), ("E5", 1),
        ("D5", 1.5), ("B4", .5), ("B4", 1), ("G4", 1), ("A4", 1.5), ("G4", .5), ("A4", 1), ("B4", 1),
        ("G4", 1.5), ("E4", .5), ("E4", 1), ("D4", 1), ("G4", 3), ("E5", 1),
        ("D5", 1.5), ("B4", .5), ("B4", 1), ("G4", 1), ("A4", 1.5), ("G4", .5), ("A4", 1), ("E5", 1),
        ("D5", 1.5), ("B4", .5), ("B4", 1), ("D5", 1), ("E5", 3), ("G5", 1),
        ("D5", 1.5), ("B4", .5), ("B4", 1), ("G4", 1), ("A4", 1.5), ("G4", .5), ("A4", 1), ("B4", 1),
        ("G4", 1.5), ("E4", .5), ("E4", 1), ("D4", 1), ("G4", 4)],
        [("R", 1)] + [("G2", 4), ("D3", 4), ("G2", 4), ("C3", 4), ("G2", 4), ("D3", 4), ("E2", 2), ("D3", 2), ("G2", 4)] * 2),
    # The Blue Danube (D major, 3/4): the famous waltz theme.
    "blue_danube": (150, [
        ("D4", 1), ("D4", 1), ("F#4", 1), ("A4", 3), ("R", 1), ("A5", 1), ("A5", 1), ("R", 1), ("F#5", 1), ("F#5", 1),
        ("D4", 1), ("D4", 1), ("F#4", 1), ("A4", 3), ("R", 1), ("A5", 1), ("A5", 1), ("R", 1), ("G5", 1), ("G5", 1),
        ("C#4", 1), ("C#4", 1), ("E4", 1), ("B4", 3), ("R", 1), ("B5", 1), ("B5", 1), ("R", 1), ("G5", 1), ("G5", 1),
        ("C#4", 1), ("C#4", 1), ("E4", 1), ("B4", 3), ("R", 1), ("B5", 1), ("B5", 1), ("R", 1), ("F#5", 1), ("F#5", 1),
        ("D4", 1), ("D4", 1), ("F#4", 1), ("A4", 1), ("D5", 2), ("R", 1), ("D6", 1), ("D6", 1), ("R", 1), ("A5", 1), ("A5", 1),
        ("D4", 1), ("D4", 1), ("F#4", 1), ("A4", 1), ("D5", 2), ("R", 1), ("D6", 1), ("D6", 1), ("R", 1), ("B5", 1), ("B5", 1),
        ("E5", 1), ("E5", 1), ("G5", 1), ("B5", 3), ("A5", 1), ("F#5", 1), ("D5", 1), ("E5", 2), ("A4", 1), ("D5", 3)],
        [("D3", 3), ("D3", 3), ("D3", 3), ("D3", 3), ("D3", 3), ("D3", 3), ("A2", 3), ("A2", 3),
         ("A2", 3), ("A2", 3), ("A2", 3), ("A2", 3), ("A2", 3), ("A2", 3), ("D3", 3), ("D3", 3),
         ("D3", 3), ("D3", 3), ("D3", 3), ("D3", 3), ("D3", 3), ("D3", 3), ("G2", 3), ("G2", 3),
         ("E3", 3), ("A2", 3), ("D3", 3)]),
}


def tune(name, tempo, melody, bassline):
    beat = 60 / tempo
    total = sum(b for _, b in melody) * beat + 2.5
    buf = [0.0] * int(total * RATE)
    t = 0.4
    for note, beats in melody:
        if note != "R":
            music_box(buf, int(t * RATE), freq(note), min(beats * beat + 1.2, 3), 0.55)
        t += beats * beat
    t = 0.4
    for note, beats in bassline:
        if note != "R":
            bass(buf, int(t * RATE), freq(note), beats * beat + 0.3, 0.30)
        t += beats * beat
    write(f"newyear_{name}", buf)


def lead(buf, start, f, length, gain):
    """A bright party lead: a buzzy saw-and-square mix with a little vibrato, a quick attack and a short fall."""
    n = min(int(length * RATE), len(buf) - start)
    phase = 0.0
    for i in range(n):
        t = i / RATE
        env = min(1, t * 60) * (0.75 + 0.25 * math.exp(-t * 6)) * min(1, (length - t) * 14)
        phase += f * (1 + 0.006 * math.sin(2 * math.pi * 5.5 * t)) / RATE
        x = phase % 1
        saw, square = 2 * x - 1, (1 if x < 0.5 else -1)
        buf[start + i] += (0.55 * saw + 0.25 * square + 0.4 * math.sin(2 * math.pi * phase)) * env * gain * 0.6


def kick(buf, start, gain):
    n = min(int(0.28 * RATE), len(buf) - start)
    phase = 0.0
    for i in range(n):
        t = i / RATE
        phase += (48 + 90 * math.exp(-t * 30)) / RATE
        buf[start + i] += math.sin(2 * math.pi * phase) * math.exp(-t * 11) * gain


def snare(buf, start, gain, rng):
    n = min(int(0.2 * RATE), len(buf) - start)
    for i in range(n):
        t = i / RATE
        buf[start + i] += (rng.uniform(-1, 1) * 0.8 + math.sin(2 * math.pi * 190 * t) * 0.4) * math.exp(-t * 22) * gain


def hat(buf, start, gain, rng):
    n = min(int(0.05 * RATE), len(buf) - start)
    prev = 0.0
    for i in range(n):
        t = i / RATE
        w = rng.uniform(-1, 1); v = w - prev; prev = w  # crude high-pass: a hiss
        buf[start + i] += v * math.exp(-t * 90) * gain


def party(name, tempo, melody, bassline, meter=4):
    """The tune as a party band: lead, bass on the beat, and a drum kit (kick, snare, hi-hat; in 3/4 an oom-pah-pah)."""
    beat = 60 / tempo
    total = sum(b for _, b in melody) * beat + 2.5
    buf = [0.0] * int(total * RATE)
    rng = random.Random(41)
    t = 0.4
    for note, beats in melody:
        if note != "R":
            lead(buf, int(t * RATE), freq(note), max(beats * beat * 0.92, 0.08), 0.5)
            music_box(buf, int(t * RATE), freq(note) * 2, min(beats * beat + 0.6, 1.5), 0.12) # sparkle an octave up
        t += beats * beat
    t = 0.4
    for note, beats in bassline:
        if note != "R":
            for k in range(int(beats)):
                bass(buf, int((t + k * beat) * RATE), freq(note), beat * 0.9, 0.34)
        t += beats * beat
    k, t = 0, 0.4
    while t < total - 2.2:
        pos = k % meter
        if meter == 3:
            if pos == 0: kick(buf, int(t * RATE), 0.7)
            else: snare(buf, int(t * RATE), 0.18, rng)
        else:
            if pos in (0, 2): kick(buf, int(t * RATE), 0.75)
            if pos in (1, 3): snare(buf, int(t * RATE), 0.32, rng)
        hat(buf, int(t * RATE), 0.22, rng); hat(buf, int((t + beat / 2) * RATE), 0.14, rng)
        t += beat; k += 1
    write(f"newyear_{name}", buf)


class Noise:
    """White noise through one-pole low/high-pass filters."""
    def __init__(self, seed):
        self.rng = random.Random(seed)
        self.lp = 0.0
        self.hp_in = 0.0
        self.hp = 0.0

    def white(self):
        return self.rng.uniform(-1, 1)

    def low(self, cutoff):
        a = 1 - math.exp(-2 * math.pi * cutoff / RATE)
        self.lp += (self.white() - self.lp) * a
        return self.lp

    def high(self, x, cutoff):
        a = math.exp(-2 * math.pi * cutoff / RATE)
        self.hp = a * (self.hp + x - self.hp_in)
        self.hp_in = x
        return self.hp


def launch():
    """A rocket going up: a rising whistle over a hiss."""
    n = int(1.1 * RATE)
    buf, noise, phase = [0.0] * n, Noise(1), 0.0
    for i in range(n):
        t = i / RATE
        env = min(1, t * 12) * math.exp(-max(t - 0.7, 0) * 9)
        f = 900 + 1500 * (t / 1.1) ** 0.8
        phase += 2 * math.pi * f / RATE
        buf[i] = (0.35 * math.sin(phase) + 0.5 * noise.high(noise.white(), 3000)) * env
    write("firework_launch", buf, 0.5)


def boom(name, seed, size):
    """A burst: a deep thump, a roar of noise dying away, and the echo off the buildings."""
    n = int(2.2 * RATE)
    buf, noise = [0.0] * n, Noise(seed)
    for i in range(n):
        t = i / RATE
        thump = math.sin(2 * math.pi * (55 + 40 * math.exp(-t * 20)) * t) * math.exp(-t * 6)
        roar = noise.low(900 * size) * math.exp(-t * 3.2) * min(1, t * 300)
        buf[i] = thump * 0.9 + roar * 2.2
    for i in range(n - 1, int(0.25 * RATE), -1):  # one soft echo a quarter of a second later
        buf[i] += buf[i - int(0.25 * RATE)] * 0.25
    write(name, buf, 0.9)


def crackle():
    """The sparks crackling as they fall: lots of tiny snaps, thinning out."""
    n = int(1.6 * RATE)
    buf, rng = [0.0] * n, random.Random(5)
    for k in range(260):
        t = rng.random() ** 1.6 * 1.5
        start, amp = int(t * RATE), rng.uniform(0.3, 1) * (1 - t / 1.6)
        for i in range(min(int(0.004 * RATE), n - start)):
            buf[start + i] += rng.uniform(-1, 1) * amp * math.exp(-i / (0.0008 * RATE))
    write("firework_crackle", buf, 0.6)


def cork():
    """Pop! — then the fizz of the foam."""
    n = int(1.8 * RATE)
    buf, noise = [0.0] * n, Noise(9)
    for i in range(n):
        t = i / RATE
        pop = math.sin(2 * math.pi * (520 - 3000 * t) * t) * math.exp(-t * 60) if t < 0.06 else 0
        fizz = noise.high(noise.white(), 4000) * math.exp(-max(t - 0.05, 0) * 1.8) * min(1, max(t - 0.04, 0) * 30) * 0.35
        buf[i] = pop * 1.2 + fizz
    write("cork_pop", buf, 0.8)


def balloon():
    """A sharp bang with a short rubbery ring."""
    n = int(0.5 * RATE)
    buf, noise = [0.0] * n, Noise(13)
    for i in range(n):
        t = i / RATE
        buf[i] = noise.white() * math.exp(-t * 45) + math.sin(2 * math.pi * 180 * t) * math.exp(-t * 25) * 0.6
    write("balloon_pop", buf, 0.85)


def horn():
    """A party horn: a buzzy reed note that wobbles."""
    n = int(0.9 * RATE)
    buf, phase = [0.0] * n, 0.0
    for i in range(n):
        t = i / RATE
        f = 340 * (1 + 0.03 * math.sin(2 * math.pi * 9 * t)) * (0.97 + 0.03 * min(t * 8, 1))
        phase += f / RATE
        saw = 2 * (phase % 1) - 1
        env = min(1, t * 30) * min(1, (0.9 - t) * 10)
        buf[i] = (saw * 0.6 + math.sin(2 * math.pi * phase) * 0.4) * env
    write("party_horn", buf, 0.55)


def clink():
    """Two glasses touching: a bright ring of a few glassy partials, twice (a little apart)."""
    n = int(1.4 * RATE)
    buf = [0.0] * n
    for start, base in ((0.0, 2630), (0.07, 2890)):
        s0 = int(start * RATE)
        for i in range(n - s0):
            t = i / RATE
            env = math.exp(-t * 5) * min(1, t * 3000)
            buf[s0 + i] += sum(math.sin(2 * math.pi * base * r * t) * a * math.exp(-t * d)
                               for r, a, d in ((1, 1, 0), (1.59, 0.5, 2), (2.44, 0.3, 4))) * env
    write("glass_clink", buf, 0.6)


def firecracker():
    """A firecracker: one sharp crack with a short echo."""
    n = int(0.7 * RATE)
    buf, noise = [0.0] * n, Noise(21)
    for i in range(n):
        t = i / RATE
        buf[i] = noise.white() * math.exp(-t * 38) * 1.4 + math.sin(2 * math.pi * 90 * t) * math.exp(-t * 18) * 0.8
    for i in range(n - 1, int(0.12 * RATE), -1):
        buf[i] += buf[i - int(0.12 * RATE)] * 0.22
    write("firecracker", buf, 0.95)


def whistle():
    """A whistling rocket: a long screaming glide up, with a raspy edge."""
    n = int(1.8 * RATE)
    buf, noise, phase = [0.0] * n, Noise(23), 0.0
    for i in range(n):
        t = i / RATE
        f = 1400 + 1700 * (t / 1.8) + 60 * math.sin(2 * math.pi * 11 * t)
        phase += 2 * math.pi * f / RATE
        env = min(1, t * 10) * min(1, (1.8 - t) * 6)
        buf[i] = (math.sin(phase) * 0.7 + noise.high(noise.white(), 5000) * 0.25) * env
    write("whistle", buf, 0.5)


def fountain():
    """A fountain: a hissing, crackling spray for a few seconds."""
    n = int(3.2 * RATE)
    buf, noise, rng = [0.0] * n, Noise(27), random.Random(29)
    for i in range(n):
        t = i / RATE
        env = min(1, t * 6) * min(1, (3.2 - t) * 3)
        buf[i] = noise.high(noise.white(), 2500) * 0.6 * env
    for _ in range(120):
        s = int(rng.uniform(0.1, 3.0) * RATE)
        for i in range(min(int(0.003 * RATE), n - s)):
            buf[s + i] += rng.uniform(-1, 1) * 0.6 * math.exp(-i / (0.0006 * RATE))
    write("fountain", buf, 0.5)


def main():
    mm.OUT.mkdir(parents=True, exist_ok=True)
    for name, (tempo, melody, bassline) in TUNES.items():
        tune(name, tempo, melody, bassline)
        print("tune", name)
    # the party band versions (what plays first at the party)
    tempo, melody, bassline = TUNES["auld_lang_syne"]
    party("auld_lang_syne_party", 128, melody, bassline)
    tempo, melody, bassline = TUNES["blue_danube"]
    party("blue_danube_party", 168, melody, bassline, meter=3)
    print("party tunes")
    launch()
    boom("firework_boom", 2, 1.0)
    boom("firework_boom_big", 4, 0.6)
    crackle()
    cork()
    balloon()
    horn()
    clink()
    firecracker()
    whistle()
    fountain()
    print("effects done")


if __name__ == "__main__":
    main()
