#!/usr/bin/env python3
"""Valentine's Day audio, synthesised like the other themes': two public-domain love pieces on a soft piano —
Beethoven's "Für Elise" (1810) and Pachelbel's Canon in D (the wedding favourite) — and the theme's effects: Cupid's
harp, his bow's twang, a kiss, an arrow thunking into something, a love letter's paper.

    python3 scripts/make_valentine_audio.py   ->  Sources/Resources/Sounds/valentine_*.m4a, harp.m4a, …
"""
import math, random
from make_music import RATE, freq, write
from make_rain_audio import play as piano

random.seed(14)


def fur_elise():
    tempo = 120  # sixteenths at a gentle pace: one beat = an eighth
    b = 60 / tempo / 2
    A = [("E5", 1), ("D#5", 1), ("E5", 1), ("D#5", 1), ("E5", 1), ("B4", 1), ("D5", 1), ("C5", 1), ("A4", 3),
         ("C4", 1), ("E4", 1), ("A4", 1), ("B4", 3), ("E4", 1), ("G#4", 1), ("B4", 1), ("C5", 3), ("E4", 1),
         ("E5", 1), ("D#5", 1), ("E5", 1), ("D#5", 1), ("E5", 1), ("B4", 1), ("D5", 1), ("C5", 1), ("A4", 3),
         ("C4", 1), ("E4", 1), ("A4", 1), ("B4", 3), ("E4", 1), ("C5", 1), ("B4", 1), ("A4", 4)]
    left = [(0, ["A2", "E3", "A3"]), (12, ["E2", "E3", "G#3"]), (18, ["A2", "E3", "A3"])]
    B = [("B4", 1), ("C5", 1), ("D5", 1), ("E5", 3), ("G4", 1), ("F5", 1), ("E5", 1), ("D5", 3), ("F4", 1), ("E5", 1), ("D5", 1),
         ("C5", 3), ("E4", 1), ("D5", 1), ("C5", 1), ("B4", 2), ("E4", 1), ("E5", 1), ("E4", 1), ("E5", 1), ("E5", 1), ("E6", 1),
         ("D#5", 1), ("E5", 1), ("D#5", 1), ("E5", 1), ("D#5", 2)]
    melody = A + B + A
    total = sum(n for _, n in melody) * b + 5
    buf = [0.0] * int(total * RATE)
    t = 0.4
    for note, n in melody:
        piano(buf, t, note, max(n * b * 1.6, 0.5) + 0.5, 0.32)
        t += n * b
    # a soft broken chord under each phrase
    t = 0.4
    for rnd in range(3):
        start = t + (0 if rnd != 1 else 0)
        for at, chord in left:
            for k, note in enumerate(chord):
                piano(buf, start + (9 + at) * b + k * b, note, 1.4, 0.12)
        t += sum(n for _, n in (A if rnd != 1 else B)) * b
    write("valentine_fur_elise", buf, peak=0.7)


def canon():
    tempo = 66
    beat = 60 / tempo
    bass = ["D3", "A2", "B2", "F#2", "G2", "D2", "G2", "A2"]
    chords = [["F#4", "A4", "D5"], ["E4", "A4", "C#5"], ["D4", "F#4", "B4"], ["C#4", "F#4", "A4"],
              ["B3", "D4", "G4"], ["A3", "D4", "F#4"], ["B3", "D4", "G4"], ["C#4", "E4", "A4"]]
    lines = [
        [("F#5", 2), ("E5", 2), ("D5", 2), ("C#5", 2), ("B4", 2), ("A4", 2), ("B4", 2), ("C#5", 2)],
        [("D5", 2), ("C#5", 2), ("B4", 2), ("A4", 2), ("G4", 2), ("F#4", 2), ("G4", 2), ("E4", 2)],
        [("D4", 1), ("F#4", 1), ("A4", 1), ("G4", 1), ("F#4", 1), ("D4", 1), ("F#4", 1), ("E4", 1), ("D4", 1), ("B3", 1), ("D4", 1), ("A4", 1),
         ("G4", 1), ("B4", 1), ("A4", 1), ("G4", 1)],
        [("F#4", 1), ("D4", 1), ("E4", 1), ("C#5", 1), ("D5", 1), ("F#5", 1), ("A5", 1), ("A4", 1), ("B4", 1), ("G4", 1), ("A4", 1), ("F#4", 1),
         ("D4", 1), ("D5", 1), ("D5", 1.5), ("C#5", .5)],
        [("D5", .5), ("C#5", .5), ("D5", .5), ("D4", .5), ("C#4", .5), ("A4", .5), ("E4", .5), ("F#4", .5), ("D4", .5), ("D5", .5), ("C#5", .5),
         ("B4", .5), ("C#5", .5), ("F#5", .5), ("A5", .5), ("B5", .5), ("G5", .5), ("F#5", .5), ("E5", .5), ("G5", .5), ("F#5", .5), ("E5", .5),
         ("D5", .5), ("C#5", .5), ("B4", .5), ("A4", .5), ("G4", .5), ("F#4", .5), ("E4", .5), ("G4", .5), ("F#4", .5), ("E4", .5)],
        [("F#5", 2), ("E5", 2), ("D5", 2), ("C#5", 2), ("B4", 2), ("A4", 2), ("B4", 2), ("C#5", 4)],
    ]
    rounds = len(lines)
    total = rounds * 16 * beat + 6
    buf = [0.0] * int(total * RATE)
    for r in range(rounds):
        t0 = 0.5 + r * 16 * beat
        for k, (low, chord) in enumerate(zip(bass, chords)):
            piano(buf, t0 + k * 2 * beat, low, 2 * beat + 0.8, 0.26)
            for j, note in enumerate(chord):
                piano(buf, t0 + k * 2 * beat + beat * 0.5 + j * beat * 0.33, note, 1.6, 0.07)
        t = t0
        for note, n in lines[r]:
            piano(buf, t, note, n * beat + 0.7, 0.3)
            t += n * beat
    write("valentine_canon", buf, peak=0.7)


def pluck(buf, start, f, length, gain):
    """Karplus-Strong: a plucked string."""
    period = max(int(RATE / f), 2)
    ring = [random.uniform(-1, 1) for _ in range(period)]
    n = min(int(length * RATE), len(buf) - start)
    for i in range(n):
        v = ring[i % period]
        nxt = (v + ring[(i + 1) % period]) * 0.4985
        ring[i % period] = nxt
        buf[start + i] += v * gain


def harp():
    buf = [0.0] * int(2.2 * RATE)
    for k, note in enumerate(["C4", "D4", "E4", "G4", "A4", "C5", "D5", "E5", "G5", "A5", "C6", "D6", "E6"]):
        pluck(buf, int(k * 0.06 * RATE), freq(note), 1.6, 0.35)
    write("harp", buf, peak=0.6)


def twang():
    buf = [0.0] * int(0.5 * RATE)
    ph = 0.0
    for i in range(len(buf)):
        u = i / RATE
        f = 140 * (1 + 0.6 * math.exp(-u * 25))
        ph += f / RATE
        buf[i] = (math.sin(2 * math.pi * ph) + 0.4 * math.sin(4 * math.pi * ph)) * math.exp(-u * 9) * min(1, u * 400)
    for i in range(int(0.04 * RATE)):  # the whoosh of the release
        buf[i] += random.uniform(-1, 1) * 0.4 * math.exp(-i / RATE * 60)
    write("twang", buf, peak=0.6)


def kiss():
    n = int(0.35 * RATE)
    buf = [0.0] * n
    lp = 0.0
    for i in range(n):
        u = i / RATE
        x = random.uniform(-1, 1)
        lp += (x - lp) * 0.3
        if u < 0.16:  # "mm" closed lips
            buf[i] += math.sin(2 * math.pi * 260 * u) * 0.35 * min(1, u * 60)
        if 0.16 <= u < 0.2:  # the smack
            buf[i] += x * math.exp(-(u - 0.16) * 120)
        if u >= 0.18:  # "wah"
            buf[i] += lp * 0.5 * math.exp(-(u - 0.18) * 14) + math.sin(2 * math.pi * 420 * u) * 0.2 * math.exp(-(u - 0.18) * 10)
    write("kiss", buf, peak=0.55)


def thunk():
    n = int(0.35 * RATE)
    buf = [0.0] * n
    for i in range(n):
        u = i / RATE
        buf[i] = math.sin(2 * math.pi * (110 - 60 * u) * u) * math.exp(-u * 18) + random.uniform(-1, 1) * 0.5 * math.exp(-u * 120)
    write("thunk", buf, peak=0.6)


def paper():
    n = int(0.45 * RATE)
    buf = [0.0] * n
    prev = 0.0
    for i in range(n):
        u = i / RATE
        x = random.uniform(-1, 1)
        hp = x - prev
        prev = x
        crinkle = 1 if random.random() < 0.08 else 0.25
        buf[i] = hp * crinkle * math.sin(math.pi * u / 0.45)
    write("paper", buf, peak=0.45)


def main():
    harp(); twang(); kiss(); thunk(); paper()
    fur_elise(); canon()


if __name__ == "__main__":
    main()
