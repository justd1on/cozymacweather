#!/usr/bin/env python3
"""Halloween audio, synthesised like the other themes': two public-domain spooky pieces — Grieg's "In the Hall of the
Mountain King" (1875) creeping on plucked strings and getting faster, and the opening of Bach's Toccata in D minor on
an organ — and the effects: a bat's squeak, a ghost's "boo", the witch's cackle, an owl, a cat, the cauldron bubbling,
a creak.

    python3 scripts/make_halloween_audio.py   ->  Sources/Resources/Sounds/halloween_*.m4a, bat_squeak.m4a, …
"""
import math, random
from make_music import RATE, freq, write
from make_valentine_audio import pluck

random.seed(31)


def mountain_king():
    phrase = [("B3", 1), ("C#4", 1), ("D4", 1), ("E4", 1), ("F#4", 1), ("D4", 1), ("F#4", 2),
              ("F4", 1), ("C#4", 1), ("F4", 2), ("E4", 1), ("C4", 1), ("E4", 2),
              ("B3", 1), ("C#4", 1), ("D4", 1), ("E4", 1), ("F#4", 1), ("D4", 1), ("F#4", 1), ("B4", 1),
              ("A4", 1), ("F#4", 1), ("D4", 1), ("F#4", 1), ("A4", 4)]
    bass = ["B2", "F#2"]
    reps, buf, t = 6, [], 0.4
    tempos = [100, 112, 126, 142, 162, 186]
    total = sum(sum(b for _, b in phrase) * 60 / tp / 2 for tp in tempos) + 4
    buf = [0.0] * int(total * RATE)
    for r in range(reps):
        e = 60 / tempos[r] / 2
        octave_up = r >= 3
        k = 0
        for note, b in phrase:
            n = note[:-1] + str(int(note[-1]) + (1 if octave_up else 0))
            pluck(buf, int(t * RATE), freq(n), min(b * e + 0.3, 1.2), 0.45 + 0.08 * r)
            if k % 2 == 0:
                pluck(buf, int(t * RATE), freq(bass[(k // 2) % 2]), 0.5, 0.35)
            t += b * e
            k += 1
    write("halloween_mountain_king", buf, peak=0.75)


def organ(buf, t, note, length, gain):
    f = freq(note)
    s, n = int(t * RATE), int(length * RATE)
    parts = [(1, 1), (2, 0.6), (3, 0.35), (4, 0.3), (6, 0.15), (8, 0.12), (0.5, 0.5)]
    for i in range(min(n, len(buf) - s)):
        u = i / RATE
        env = min(1, u * 30) * min(1, (length - u) * 8)
        trem = 1 + 0.03 * math.sin(2 * math.pi * 5.5 * u)
        v = sum(a * math.sin(2 * math.pi * f * h * u) for h, a in parts)
        buf[s + i] += v * env * gain * trem


def toccata():
    tempo = 72
    q = 60 / tempo
    lines = [("A5", .25), ("G5", .25), ("A5", 2), ("G5", .2), ("F5", .2), ("E5", .2), ("D5", .2), ("C#5", .6), ("D5", 2.2),
             ("A4", .25), ("G4", .25), ("A4", 2), ("E4", .45), ("F4", .45), ("C#4", .45), ("D4", 2.4),
             ("A3", .25), ("G3", .25), ("A3", 2), ("G3", .2), ("F3", .2), ("E3", .2), ("D3", .2), ("C#3", .6), ("D3", 3)]
    total = sum(b for _, b in lines) * q + 9
    buf = [0.0] * int(total * RATE)
    t = 0.3
    for note, b in lines:
        organ(buf, t, note, b * q + 0.15, 0.08)
        t += b * q
    organ(buf, t, "D2", 4.5, 0.09)  # the low pedal, and the famous rolled chord over it
    for k, note in enumerate(["C#3", "E3", "G3", "A#3", "C#4", "E4", "G4", "A#4"]):
        organ(buf, t + 0.12 * k, note, 4.5 - 0.12 * k, 0.05)
    t += 4.6
    for k, note in enumerate(["D3", "F3", "A3", "D4", "F4", "A4"]):
        organ(buf, t + 0.1 * k, note, 3.5, 0.05)
    write("halloween_toccata", buf, peak=0.7)


def bat_squeak():
    buf = [0.0] * int(0.35 * RATE)
    for k in range(3):
        s = int(k * 0.1 * RATE)
        ph = 0.0
        for i in range(int(0.045 * RATE)):
            u = i / (0.045 * RATE)
            ph += (7200 - 2600 * u) / RATE
            buf[s + i] += math.sin(2 * math.pi * ph) * math.sin(math.pi * u)
    write("bat_squeak", buf, peak=0.45)


def boo():
    n = int(1.5 * RATE)
    buf = [0.0] * n
    ph = 0.0
    for i in range(n):
        u = i / RATE
        f = 340 - 120 * u / 1.5 + 14 * math.sin(2 * math.pi * 5 * u)
        ph += f / RATE
        env = min(1, u * 4) * min(1, (1.5 - u) * 2.5)
        buf[i] = (math.sin(2 * math.pi * ph) + 0.25 * math.sin(4 * math.pi * ph)) * env + random.uniform(-1, 1) * 0.05 * env
    write("boo", buf, peak=0.55)


def cackle():
    n = int(1.2 * RATE)
    buf = [0.0] * n
    for k in range(7):  # he-he-he-heh, falling
        s = int(k * 0.15 * RATE)
        f0 = 620 - k * 35
        ph = 0.0
        for i in range(int(0.11 * RATE)):
            u = i / RATE
            ph += f0 * (1 + 0.1 * math.sin(2 * math.pi * 30 * u)) / RATE
            x = ph % 1
            pulse = math.exp(-x * 5)
            formant = math.sin(2 * math.pi * 1500 * u) * 0.5 + math.sin(2 * math.pi * 2600 * u) * 0.3
            buf[s + i] += pulse * (0.4 + formant) * math.sin(math.pi * u / 0.11)
    write("cackle", buf, peak=0.5)


def hoot():
    buf = [0.0] * int(1.3 * RATE)
    for start, length, f in [(0.0, 0.35, 390), (0.5, 0.6, 360)]:
        s = int(start * RATE)
        for i in range(int(length * RATE)):
            u = i / RATE
            env = math.sin(math.pi * u / length) ** 1.5
            buf[s + i] += math.sin(2 * math.pi * f * u * (1 - 0.05 * u)) * env + random.uniform(-1, 1) * 0.04 * env
    write("hoot", buf, peak=0.5)


def meow():
    n = int(0.7 * RATE)
    buf = [0.0] * n
    ph = 0.0
    for i in range(n):
        u = i / RATE
        f = 480 + 380 * math.sin(math.pi * min(u / 0.45, 1)) - 120 * max(0, u - 0.45)
        ph += f / RATE
        x = ph % 1
        env = min(1, u * 20) * min(1, (0.7 - u) * 6)
        buf[i] = (math.exp(-x * 4) * (0.5 + math.sin(2 * math.pi * (900 + 600 * u) * u) * 0.5)) * env
    write("meow", buf, peak=0.5)


def bubble():
    buf = [0.0] * int(1.2 * RATE)
    for _ in range(9):
        s = int(random.uniform(0, 0.95) * RATE)
        f0 = random.uniform(180, 420)
        ph = 0.0
        d = 0.09
        for i in range(int(d * RATE)):
            u = i / (d * RATE)
            ph += f0 * (1 + 1.2 * u) / RATE
            buf[s + i] += math.sin(2 * math.pi * ph) * math.sin(math.pi * u) * 0.6
    write("bubble", buf, peak=0.55)


def creak():
    n = int(1.0 * RATE)
    buf = [0.0] * n
    t = 0.0
    while t < 0.95:  # a stick-slip: irregular little clicks, slowing then quickening
        s = int(t * RATE)
        f = random.uniform(500, 900)
        for i in range(int(0.012 * RATE)):
            if s + i >= n:
                break
            u = i / RATE
            buf[s + i] += math.sin(2 * math.pi * f * u) * math.exp(-u * 300)
        t += 0.006 + 0.012 * (0.5 + 0.5 * math.sin(t * 7)) + random.uniform(0, 0.004)
    write("creak", buf, peak=0.5)


def main():
    bat_squeak(); boo(); cackle(); hoot(); meow(); bubble(); creak()
    mountain_king(); toccata()


if __name__ == "__main__":
    main()
